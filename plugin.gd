@tool
extends EditorPlugin

## Server TCP locale che riceve un percorso "res://..." terminato da "\n"
## e apre il file nell'editor: le scene come scheda di scena, risorse e shader
## nell'Inspector o nel loro editor dedicato. Risponde "OK\n" oppure "ERR <motivo>\n".

const LOG_PREFIX := "[Godot VSCode Bridge]"
## Estensioni aperte come scena (scheda in alto nell'editor).
const SCENE_EXTENSIONS: Array[String] = ["tscn", "scn"]
## Estensioni aperte con edit_resource: Godot sceglie da solo l'editor giusto
## (shader editor per gli shader, editor di Theme/SpriteFrames, altrimenti l'Inspector).
const RESOURCE_EXTENSIONS: Array[String] = ["tres", "res", "gdshader", "gdshaderinc"]
const SETTING_PORT := "godot_vscode_bridge/port"
const DEFAULT_PORT := 6010
const LISTEN_ADDRESS := "127.0.0.1"
## Un percorso di scena non ha motivo di superare questa lunghezza:
## oltre, il client è considerato malfunzionante.
const MAX_MESSAGE_BYTES := 4096
## Tempo massimo concesso a un client per inviare il messaggio completo.
const CLIENT_TIMEOUT_MSEC := 5000
const NEWLINE_BYTE := 10


## Stato di una connessione in corso: i dati possono arrivare in più pezzi,
## quindi li accumuliamo finché non compare il "\n".
class Client:
	var peer: StreamPeerTCP
	var buffer := PackedByteArray()
	var started_msec := 0

	func _init(p_peer: StreamPeerTCP) -> void:
		peer = p_peer
		started_msec = Time.get_ticks_msec()


var _server: TCPServer
var _clients: Array[Client] = []
## Porta letta dalle impostazioni all'ultimo avvio (anche se l'avvio è fallito):
## serve a capire se l'utente l'ha cambiata.
var _configured_port := -1


func _enter_tree() -> void:
	_register_setting()
	EditorInterface.get_editor_settings().settings_changed.connect(_on_settings_changed)
	_start_server()


func _exit_tree() -> void:
	var settings := EditorInterface.get_editor_settings()
	if settings.settings_changed.is_connected(_on_settings_changed):
		settings.settings_changed.disconnect(_on_settings_changed)
	_stop_server()


func _process(_delta: float) -> void:
	if _server == null:
		return

	# Accetta tutte le connessioni in attesa senza bloccare: la gestione vera
	# e propria avviene un po' alla volta, frame dopo frame.
	# Nota: TCPServer tiene in coda al massimo 8 connessioni non ancora accettate;
	# oltre (raffiche di decine di richieste nello stesso istante) il sistema
	# operativo può rifiutarle. Per l'uso da VSCode, una richiesta per clic, basta.
	while _server.is_connection_available():
		var peer := _server.take_connection()
		if peer != null:
			_clients.append(Client.new(peer))

	# Al contrario, così rimuovere un elemento non sposta quelli ancora da visitare.
	for i in range(_clients.size() - 1, -1, -1):
		if _update_client(_clients[i]):
			_clients.remove_at(i)


# --- Impostazioni -------------------------------------------------------------

## La porta è una Editor Setting (Editor > Impostazioni dell'editor >
## Godot VSCode Bridge) perché riguarda il computer, non il progetto.
func _register_setting() -> void:
	var settings := EditorInterface.get_editor_settings()
	if not settings.has_setting(SETTING_PORT):
		settings.set_setting(SETTING_PORT, DEFAULT_PORT)
	# Abilita il pulsante "ripristina valore predefinito" nell'inspector.
	settings.set_initial_value(SETTING_PORT, DEFAULT_PORT, false)
	settings.add_property_info({
		"name": SETTING_PORT,
		"type": TYPE_INT,
		"hint": PROPERTY_HINT_RANGE,
		"hint_string": "1,65535",
	})


func _read_port() -> int:
	return int(EditorInterface.get_editor_settings().get_setting(SETTING_PORT))


func _on_settings_changed() -> void:
	# settings_changed scatta per qualsiasi impostazione: riavviamo solo se
	# è cambiata proprio la porta.
	if _read_port() != _configured_port:
		_stop_server()
		_start_server()


# --- Server -------------------------------------------------------------------

func _start_server() -> void:
	_configured_port = _read_port()
	_server = TCPServer.new()
	var err := _server.listen(_configured_port, LISTEN_ADDRESS)
	if err != OK:
		_server = null
		push_warning(
			"%s Impossibile mettersi in ascolto su %s:%d (%s). La porta è probabilmente già occupata da un'altra istanza di Godot o da un altro programma. Scegli un'altra porta in Editor > Impostazioni dell'editor > Godot VSCode Bridge > Port e usa lo stesso valore nell'impostazione \"godotOpenScene.port\" di VSCode."
			% [LOG_PREFIX, LISTEN_ADDRESS, _configured_port, error_string(err)]
		)
		return
	print("%s In ascolto su %s:%d" % [LOG_PREFIX, LISTEN_ADDRESS, _configured_port])


func _stop_server() -> void:
	for client in _clients:
		client.peer.disconnect_from_host()
	_clients.clear()
	if _server != null:
		_server.stop()
		_server = null


## Fa avanzare una connessione. Restituisce true quando è terminata
## (risposta inviata o client sparito) e va rimossa dalla lista.
func _update_client(client: Client) -> bool:
	var peer := client.peer
	peer.poll()

	match peer.get_status():
		StreamPeerTCP.STATUS_NONE, StreamPeerTCP.STATUS_ERROR:
			# Il client ha chiuso o la connessione è caduta prima del "\n".
			return true
		StreamPeerTCP.STATUS_CONNECTED:
			pass
		_:
			# STATUS_CONNECTING: non dovrebbe capitare lato server, ma non blocchiamo.
			return _check_timeout(client)

	var available := peer.get_available_bytes()
	if available > 0:
		# get_partial_data non aspetta: restituisce [errore, byte letti].
		var result := peer.get_partial_data(available)
		if result[0] != OK:
			peer.disconnect_from_host()
			return true
		# Copia, append e riassegnazione: i Packed*Array sono tipi a valore
		# (copy-on-write), modificarli "attraverso" un altro oggetto è ambiguo.
		var buffer := client.buffer
		buffer.append_array(result[1])
		client.buffer = buffer

	var newline_index := client.buffer.find(NEWLINE_BYTE)
	if newline_index == -1:
		if client.buffer.size() > MAX_MESSAGE_BYTES:
			_reply(peer, "ERR messaggio troppo lungo")
			return true
		return _check_timeout(client)

	# strip_edges toglie anche un eventuale "\r" (client Windows).
	var path := client.buffer.slice(0, newline_index).get_string_from_utf8().strip_edges()
	_reply(peer, _handle_request(path))
	return true


func _check_timeout(client: Client) -> bool:
	if Time.get_ticks_msec() - client.started_msec <= CLIENT_TIMEOUT_MSEC:
		return false
	if client.peer.get_status() == StreamPeerTCP.STATUS_CONNECTED:
		_reply(client.peer, "ERR timeout: nessun messaggio completo ricevuto")
	else:
		client.peer.disconnect_from_host()
	return true


func _reply(peer: StreamPeerTCP, message: String) -> void:
	peer.put_data((message + "\n").to_utf8_buffer())
	# Chiudere il socket non scarta i dati appena scritti: il sistema operativo
	# li consegna comunque prima di chiudere la connessione.
	peer.disconnect_from_host()


# --- Logica della richiesta ---------------------------------------------------

## Valida il percorso e apre il file. Restituisce la riga di risposta (senza "\n").
func _handle_request(path: String) -> String:
	if path.is_empty():
		return "ERR percorso vuoto"
	if not path.begins_with("res://"):
		return "ERR il percorso deve iniziare con res:// (ricevuto: %s)" % path
	var extension := path.get_extension().to_lower()
	var is_scene := extension in SCENE_EXTENSIONS
	if not is_scene and not extension in RESOURCE_EXTENSIONS:
		return "ERR tipo di file non supportato: %s (supportati: %s)" % [
			path, ", ".join(SCENE_EXTENSIONS + RESOURCE_EXTENSIONS)
		]
	# Rifiuta i percorsi che provano a uscire dalla cartella del progetto.
	if ".." in path.trim_prefix("res://").split("/"):
		return "ERR il percorso non può contenere '..': %s" % path
	if not (ResourceLoader.exists(path) or FileAccess.file_exists(path)):
		return "ERR il file non esiste nel progetto aperto: %s" % path

	if is_scene:
		EditorInterface.open_scene_from_path(path)
	else:
		# load() passa dalla cache delle risorse: si ottiene la stessa istanza
		# già usata dall'editor, quindi le modifiche non vanno "perse" in una copia.
		var resource := load(path)
		if resource == null:
			return "ERR impossibile caricare la risorsa (file danneggiato?): %s" % path
		EditorInterface.edit_resource(resource)
		# Evidenzia il file anche nel pannello FileSystem.
		EditorInterface.select_file(path)

	# Su alcuni sistemi (soprattutto macOS e Windows) il sistema operativo può
	# ignorare la richiesta: in quel caso il file è comunque aperto.
	DisplayServer.window_move_to_foreground()
	print("%s Aperto %s" % [LOG_PREFIX, path])
	return "OK"
