import * as fs from 'fs';
import * as net from 'net';
import * as path from 'path';
import * as vscode from 'vscode';

const COMMAND_ID = 'godotOpenScene.openInEditor';
const TOGGLE_COMMAND_ID = 'godotOpenScene.toggleOpenOnClick';
const CONFIG_SECTION = 'godotOpenScene';
const HOST = '127.0.0.1';
const DEFAULT_PORT = 6010;
const TIMEOUT_MS = 2000;
/** Durata dei messaggi nella barra di stato. */
const STATUS_OK_MS = 3000;
const STATUS_WARNING_MS = 5000;
/**
 * Estensioni che il plugin Godot sa aprire. Va tenuto allineato con i "when"
 * di package.json e con SCENE_EXTENSIONS/RESOURCE_EXTENSIONS in plugin.gd.
 */
const SUPPORTED_EXTENSIONS = ['.tscn', '.scn', '.tres', '.res', '.gdshader', '.gdshaderinc'];

/** Errore dedicato, così si distingue il timeout dagli errori di rete di Node. */
class TimeoutError extends Error {}

/**
 * URI (come stringa) della scheda attiva vista all'ultimo evento. Serve a reagire
 * solo quando la scheda attiva cambia davvero: VSCode emette più eventi per una
 * stessa apertura (anteprima, focus, ecc.) e senza questo controllo Godot
 * riceverebbe richieste doppie.
 */
let lastActiveTabKey: string | undefined;

export function activate(context: vscode.ExtensionContext): void {
	// La scheda già attiva all'avvio (per esempio ripristinata da VSCode alla
	// riapertura della cartella) non deve aprire niente in Godot.
	lastActiveTabKey = activeTabUri()?.toString();

	context.subscriptions.push(
		vscode.commands.registerCommand(COMMAND_ID, (uri?: unknown) => openInGodot(uri, false)),
		vscode.commands.registerCommand(TOGGLE_COMMAND_ID, toggleOpenOnClick),
		// VSCode non dà alle estensioni gli eventi di clic dell'Explorer: però un clic
		// su un file lo apre in una scheda (di anteprima), e il cambio di scheda attiva
		// si può osservare. onDidChangeTabGroups copre il passaggio tra editor affiancati.
		vscode.window.tabGroups.onDidChangeTabs(onActiveTabMaybeChanged),
		vscode.window.tabGroups.onDidChangeTabGroups(onActiveTabMaybeChanged),
	);
}

export function deactivate(): void {
	// Niente da rilasciare: ogni richiesta apre e chiude la propria connessione,
	// e i listener sono in context.subscriptions.
}

// --- Apertura al clic ----------------------------------------------------------

function onActiveTabMaybeChanged(): void {
	const uri = activeTabUri();
	const key = uri?.toString();
	if (key === lastActiveTabKey) {
		return;
	}
	lastActiveTabKey = key;
	if (uri && shouldOpenOnClick(uri)) {
		void openInGodot(uri, true);
	}
}

/**
 * URI del file nella scheda attiva. TabInputCustom copre i file aperti con un
 * editor non testuale; gli editor diff, le impostazioni, i terminali ecc. hanno
 * altri tipi di input e vengono ignorati.
 */
function activeTabUri(): vscode.Uri | undefined {
	const input = vscode.window.tabGroups.activeTabGroup?.activeTab?.input;
	if (input instanceof vscode.TabInputText || input instanceof vscode.TabInputCustom) {
		return input.uri;
	}
	return undefined;
}

function shouldOpenOnClick(uri: vscode.Uri): boolean {
	const config = vscode.workspace.getConfiguration(CONFIG_SECTION);
	if (!config.get<boolean>('openOnClick', true) || uri.scheme !== 'file') {
		return false;
	}
	// Tollera sia ".tres" sia "tres" e maiuscole/minuscole nell'impostazione.
	const extensions = config
		.get<string[]>('openOnClickExtensions', SUPPORTED_EXTENSIONS)
		.map((ext) => (ext.startsWith('.') ? ext : '.' + ext).toLowerCase());
	return extensions.includes(path.extname(uri.fsPath).toLowerCase());
}

async function toggleOpenOnClick(): Promise<void> {
	const config = vscode.workspace.getConfiguration(CONFIG_SECTION);
	const enabled = !config.get<boolean>('openOnClick', true);
	// Con una cartella aperta la scelta vale per quel progetto (.vscode/settings.json),
	// altrimenti finisce nelle impostazioni utente.
	const target = vscode.workspace.workspaceFolders?.length
		? vscode.ConfigurationTarget.Workspace
		: vscode.ConfigurationTarget.Global;
	await config.update('openOnClick', enabled, target);
	vscode.window.setStatusBarMessage(
		enabled ? '$(check) Godot: apertura al clic attivata' : '$(circle-slash) Godot: apertura al clic disattivata',
		STATUS_OK_MS,
	);
}

// --- Apertura in Godot ---------------------------------------------------------

/**
 * Manda il file a Godot. Con quiet = true (apertura al clic) gli errori finiscono
 * solo nella barra di stato: con Godot chiuso un popup a ogni clic sarebbe insopportabile.
 */
async function openInGodot(arg: unknown, quiet: boolean): Promise<void> {
	const report = quiet ? showQuietWarning : showError;

	// Da menu contestuale e pulsante del titolo arriva l'URI del file;
	// da scorciatoia e palette dei comandi no, quindi si usa l'editor attivo.
	const uri = arg instanceof vscode.Uri ? arg : vscode.window.activeTextEditor?.document.uri;
	if (!uri) {
		report('nessun file selezionato.');
		return;
	}
	if (uri.scheme !== 'file') {
		report('il file deve trovarsi sul disco locale.');
		return;
	}

	const filePath = uri.fsPath;
	// Al clic il filtro lo fa già shouldOpenOnClick (che segue l'impostazione):
	// questo controllo vale solo per i comandi.
	if (!quiet && !SUPPORTED_EXTENSIONS.includes(path.extname(filePath).toLowerCase())) {
		report(`"${path.basename(filePath)}" non è un tipo di file supportato (${SUPPORTED_EXTENSIONS.join(', ')}).`);
		return;
	}

	const projectRoot = findProjectRoot(path.dirname(filePath));
	if (!projectRoot) {
		// Al clic un file fuori da un progetto Godot si ignora in silenzio.
		if (!quiet) {
			report(`nessun project.godot trovato nelle cartelle che contengono "${path.basename(filePath)}".`);
		}
		return;
	}

	const resPath = toResPath(projectRoot, filePath);
	const port = vscode.workspace.getConfiguration(CONFIG_SECTION).get<number>('port', DEFAULT_PORT);

	let reply: string;
	try {
		reply = await sendRequest(resPath, port);
	} catch (err) {
		report(describeConnectionError(err, port));
		return;
	}

	if (reply === 'OK') {
		vscode.window.setStatusBarMessage(`$(check) Aperto in Godot: ${resPath}`, STATUS_OK_MS);
	} else if (reply.startsWith('ERR')) {
		const reason = reply.slice(3).trim() || 'motivo non specificato';
		report(`Godot non ha aperto il file: ${reason}`);
	} else if (reply === '') {
		report('Godot ha chiuso la connessione senza rispondere. Il programma in ascolto su quella porta potrebbe non essere il plugin "Godot VSCode Bridge".');
	} else {
		report(`risposta inattesa sulla porta ${port}: "${reply}". Il programma in ascolto potrebbe non essere il plugin "Godot VSCode Bridge".`);
	}
}

/** Risale le cartelle a partire da startDir finché non trova un project.godot. */
function findProjectRoot(startDir: string): string | undefined {
	let dir = startDir;
	for (;;) {
		if (fs.existsSync(path.join(dir, 'project.godot'))) {
			return dir;
		}
		const parent = path.dirname(dir);
		if (parent === dir) {
			// Arrivati alla radice del disco ("/" oppure "C:\").
			return undefined;
		}
		dir = parent;
	}
}

/** Converte un percorso assoluto in res://, sempre con "/" anche su Windows. */
function toResPath(projectRoot: string, filePath: string): string {
	const relative = path.relative(projectRoot, filePath);
	return 'res://' + relative.split(path.sep).join('/');
}

/**
 * Invia il percorso seguito da "\n" e risolve con la prima riga ricevuta
 * (senza "\n"). Il timeout copre connessione e attesa della risposta.
 */
function sendRequest(resPath: string, port: number): Promise<string> {
	return new Promise((resolve, reject) => {
		const socket = net.createConnection({ host: HOST, port });
		const chunks: Buffer[] = [];
		let settled = false;

		// Garantisce che la Promise si chiuda una sola volta e che il socket
		// venga sempre distrutto, qualunque evento arrivi per primo.
		const finish = (action: () => void): void => {
			if (settled) {
				return;
			}
			settled = true;
			clearTimeout(timer);
			socket.destroy();
			action();
		};

		// I byte di un carattere UTF-8 possono essere divisi tra due chunk:
		// per questo si decodifica sempre il buffer completo, mai il singolo chunk.
		const receivedText = (): string => Buffer.concat(chunks).toString('utf8');

		const timer = setTimeout(() => finish(() => reject(new TimeoutError())), TIMEOUT_MS);

		socket.on('connect', () => {
			socket.write(resPath + '\n', 'utf8');
		});
		socket.on('data', (chunk: Buffer) => {
			chunks.push(chunk);
			const text = receivedText();
			const newlineIndex = text.indexOf('\n');
			if (newlineIndex !== -1) {
				finish(() => resolve(text.slice(0, newlineIndex).trim()));
			}
		});
		// Il server ha chiuso senza mandare "\n": si usa quello che è arrivato.
		socket.on('end', () => finish(() => resolve(receivedText().trim())));
		socket.on('error', (err) => finish(() => reject(err)));
	});
}

function describeConnectionError(err: unknown, port: number): string {
	if (err instanceof TimeoutError) {
		return `nessuna risposta da Godot entro ${TIMEOUT_MS / 1000} secondi (porta ${port}). L'editor potrebbe essere bloccato da un'operazione lunga, oppure sulla porta c'è un altro programma.`;
	}
	const code = (err as NodeJS.ErrnoException | undefined)?.code;
	switch (code) {
		case 'ECONNREFUSED':
			// Godot chiuso e plugin disattivato producono lo stesso errore:
			// dal lato client non si possono distinguere.
			return `impossibile connettersi a Godot sulla porta ${port}. L'editor di Godot non è aperto, oppure il plugin "Godot VSCode Bridge" non è attivo (Project > Project Settings > Plugins).`;
		case 'ECONNRESET':
			return `la connessione con Godot si è interrotta (porta ${port}). Riprova; se succede di nuovo, controlla l'Output di Godot.`;
		default: {
			const message = err instanceof Error ? err.message : String(err);
			return `errore di connessione a Godot sulla porta ${port}: ${message}`;
		}
	}
}

function showError(message: string): void {
	void vscode.window.showErrorMessage(`Godot Open Scene: ${message}`);
}

function showQuietWarning(message: string): void {
	vscode.window.setStatusBarMessage(`$(warning) Godot: ${message}`, STATUS_WARNING_MS);
}
