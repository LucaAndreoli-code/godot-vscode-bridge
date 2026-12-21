# Godot VSCode Bridge – manuale

Il [README](../README.md) basta per installare e usare il bridge. Qui ci sono i dettagli: come funziona, cosa fa `install.sh`, l'installazione a mano e i problemi comuni.

## Come funziona

Gli altri file (script `.gd`, immagini, audio…) non sono supportati: i comandi non compaiono.

Sono due pezzi che lavorano insieme:

| Pezzo | Dove | Cosa fa |
|---|---|---|
| Plugin Godot "Godot VSCode Bridge" | `plugin.cfg` e `plugin.gd` nella radice di questo repo; in ogni progetto finisce in `addons/godot-vscode-bridge/` | Dentro l'editor di Godot ascolta su `127.0.0.1:6010` e apre i file che gli vengono chiesti |
| Estensione VSCode "Godot Open Scene" | `vscode/` | Aggiunge il comando che manda a Godot il percorso `res://...` del file corrente. Si installa una volta sola e funziona in ogni cartella che contiene `project.godot` |

Il "protocollo" è minimo: VSCode si connette, invia una riga come `res://scenes/main.tscn\n`, Godot risponde `OK\n` oppure `ERR <motivo>\n` e chiude la connessione. Il server accetta connessioni solo dal computer stesso (`127.0.0.1`), non dalla rete.

Il repo è pensato per essere aggiunto ai progetti Godot come **git submodule**: la radice del repo *è* l'addon, quindi viene montata direttamente in `addons/godot-vscode-bridge/`. La cartella `vscode/` contiene un file `.gdignore`, così Godot la ignora in ogni progetto.

## Cosa fa `install.sh`

Ogni passo viene saltato se è già fatto, quindi lo script si può rilanciare senza problemi.

1. Se il progetto non è un repo git, esegue `git init` (senza fare commit).
2. Aggiunge il submodule in `addons/godot-vscode-bridge/`. Se è registrato ma vuoto, per esempio dopo un clone, lo inizializza.
3. Attiva il plugin in `project.godot` senza toccare gli altri plugin.
4. Crea il profilo VSCode `Godot` se non esiste. La CLI di VSCode non può crearlo da sola, quindi apre il progetto in VSCode con `--profile Godot` e aspetta che il profilo compaia.
5. Scarica `godot-open-scene.vsix` dall'ultima [GitHub Release](https://github.com/LucaAndreoli-code/godot-vscode-bridge/releases/latest) e lo installa nel profilo, solo se quella versione non è già installata. Se il download fallisce e sono installati `node` e `npm`, compila l'estensione dai sorgenti.
6. Installa nel profilo le estensioni elencate in [`vscode/profile/extensions.txt`](../vscode/profile/extensions.txt).
7. Unisce [`vscode/profile/settings.json`](../vscode/profile/settings.json) alle impostazioni del profilo. Aggiunge solo le chiavi che mancano e non sovrascrive niente; il backup va in `settings.json.bak`. Se il file del profilo contiene commenti non lo modifica e indica cosa aggiungere a mano.
8. Negli Editor Settings di Godot (il file `editor_settings-*.tres` più recente) imposta VSCode come editor esterno, ma solo se `exec_path` è vuoto. Usa le flag `--profile Godot {project} --goto {file}:{line}:{col}` e lascia un backup `.bak`. Con Godot aperto il passo viene saltato, perché Godot riscrive quel file quando si chiude.

Node.js non serve: gli script JS dell'installazione girano con il Node incluso in VSCode (`ELECTRON_RUN_AS_NODE`). Lo script funziona su macOS e Linux; su Windows si può usare Git Bash, oppure l'installazione a mano.

Variabili per casi particolari:

| Variabile | Effetto |
|---|---|
| `GVB_VSIX_URL` | URL o mirror da cui scaricare il `.vsix` |
| `GVB_VSCODE_USER_DIR` | Cartella `User` di VSCode, se non è quella standard |
| `GVB_GODOT_CONFIG_DIR` | Cartella che contiene `editor_settings-*.tres` |

## Il profilo VSCode salvato nel repo

[`vscode/profile/`](../vscode/profile/) contiene la configurazione di riferimento:

- `settings.json`: autosave, file `.uid` e `.import` nascosti, opzioni di Claude Code;
- `extensions.txt`: godot-tools, Claude Code, Markdown Mermaid.

Dopo aver cambiato il profilo in VSCode, salva la nuova configurazione nel repo e fai commit:

```bash
vscode/profile/export.sh Godot
```

## Pubblicare una nuova versione dell'estensione

1. Incrementa `version` in `vscode/package.json`.
2. Fai commit e crea un tag, per esempio `git tag v1.3.0 && git push --tags`.
3. La GitHub Action `.github/workflows/release.yml` compila il `.vsix` e lo pubblica nella Release. Da quel momento `install.sh` usa la nuova versione.

---

## Installazione a mano

### Aggiungere il plugin a un progetto Godot

Dalla cartella del progetto (deve essere un repo git):

```bash
git submodule add https://github.com/LucaAndreoli-code/godot-vscode-bridge.git addons/godot-vscode-bridge
```

Poi attiva il plugin (vedi "Attivare il plugin") e fai commit di `.gitmodules` e `addons/godot-vscode-bridge`.

**Aggiornare il plugin in un progetto** all'ultima versione del repo:

```bash
git submodule update --remote addons/godot-vscode-bridge
```

Poi fai commit del nuovo riferimento e, in Godot, disattiva e riattiva il plugin.

**Clonare un progetto che usa il submodule** (per esempio su un altro computer):

```bash
git clone --recurse-submodules <url-del-progetto>
# oppure, se l'hai già clonato senza:
git submodule update --init
```

Senza questo passaggio la cartella `addons/godot-vscode-bridge/` resta vuota e Godot segnala il plugin mancante.

**Progetto senza git:** copia a mano `plugin.cfg`, `plugin.gd` e `plugin.gd.uid` in `addons/godot-vscode-bridge/`.

---

### Attivare il plugin nel progetto Godot

1. Apri il progetto in Godot.
2. Menu **Project > Project Settings…** (in italiano: *Progetto > Impostazioni del progetto…*).
3. Scheda **Plugins**.
4. Nella riga **Godot VSCode Bridge** spunta la casella **Enable** (*Abilita*).
5. Nel pannello **Output** in basso deve comparire:
   ```
   [Godot VSCode Bridge] In ascolto su 127.0.0.1:6010
   ```

Il plugin resta attivo anche nelle sessioni successive: la scelta viene salvata in `project.godot`.

**Cambiare la porta (facoltativo):** *Editor > Editor Settings…* (*Impostazioni dell'editor*), cerca `godot_vscode_bridge` e modifica **Port**. Il server si riavvia da solo sulla nuova porta. Ricordati di usare lo stesso numero in VSCode (vedi sotto).

---

### Compilare l'estensione, creare il `.vsix` e installarlo

Il modo più semplice è scaricare `godot-open-scene.vsix` già pronto dall'[ultima Release](https://github.com/LucaAndreoli-code/godot-vscode-bridge/releases/latest) e installarlo come spiegato più sotto. Per compilarlo da te, ti serve [Node.js](https://nodejs.org/) (versione 20 o successiva). Per controllare se c'è già, apri un terminale e scrivi `node -v`.

Va fatto **una volta sola**, non per ogni progetto. Tutti i comandi vanno lanciati dalla cartella `vscode/` di questo repo:

```bash
cd godot-vscode-bridge/vscode

# 1. Scarica gli strumenti di sviluppo (TypeScript, vsce, ...) in node_modules/.
#    Basta farlo la prima volta, o dopo aver modificato package.json.
npm install

# 2. Compila il TypeScript (src/) in JavaScript (out/).
#    Se non stampa errori, è andato tutto bene.
npm run compile

# 3. Crea il pacchetto installabile godot-open-scene-0.3.1.vsix.
#    vsce è già incluso tra le dipendenze di sviluppo: non va installato a parte.
npm run package
```

Ora installa il `.vsix` in VSCode, in uno di questi due modi:

- **Dall'interfaccia:** apri la vista Estensioni (`Cmd+Shift+X` su macOS, `Ctrl+Shift+X` su Windows/Linux), clicca su **…** in alto a destra nel pannello, scegli **Install from VSIX…** e seleziona il file `godot-open-scene-0.3.1.vsix`.
- **Dal terminale:**
  ```bash
  code --install-extension godot-open-scene-0.3.1.vsix
  ```
  Su macOS, se il comando `code` non esiste: in VSCode apri la palette dei comandi (`Cmd+Shift+P`) ed esegui *Shell Command: Install 'code' command in PATH*.

Se VSCode lo chiede, ricarica la finestra.

> **Usi i profili di VSCode?** `code --install-extension` installa nel profilo *predefinito*. Se la cartella del progetto usa un altro profilo (il nome compare in basso a sinistra, sull'icona dell'ingranaggio), aggiungi `--profile "<nome profilo>"`, ad esempio `code --install-extension godot-open-scene-0.3.1.vsix --profile Godot`. In alternativa installa con *Install from VSIX…* dalla finestra del progetto: così finisce nel profilo che stai usando.

**Cambiare la porta in VSCode (facoltativo):** *Settings* (`Cmd+,` / `Ctrl+,`), cerca `godotOpenScene.port` e imposta lo stesso valore usato in Godot.

**Aggiornare l'estensione dopo una modifica al codice:** incrementa `version` in `package.json`, rilancia `npm run package` e installa di nuovo il nuovo `.vsix`.

---

## Provarla

1. Apri il progetto in Godot e controlla che il plugin sia attivo (vedi "Attivare il plugin").
2. Apri in VSCode la cartella del progetto (quella con `project.godot`) e apri un file supportato, per esempio un `.tscn` o un `.tres`.
3. Usa uno di questi modi:
   - l'icona ↗ nella barra del titolo dell'editor, in alto a destra;
   - tasto destro nel testo del file > **Open in Godot Editor**;
   - tasto destro sul file nella vista Explorer > **Open in Godot Editor**;
   - la scorciatoia **`Ctrl+Alt+G`** (su macOS è proprio `Control`, non `Cmd`);
   - la palette dei comandi (`Cmd/Ctrl+Shift+P`) > **Godot: Open in Godot Editor**.
4. In Godot si apre il file come descritto nella tabella iniziale. In VSCode compare per qualche secondo, nella barra di stato in basso, `Aperto in Godot: res://...`.

Comandi, pulsante e scorciatoia compaiono solo per i tipi di file supportati.

### Apertura al clic
Con un **clic su una scena, una risorsa o uno shader nell'Explorer**, il file si apre come sempre in una scheda di VSCode e **in più si apre anche in Godot**. Non servono scorciatoie né tasto destro.

VSCode non lascia alle estensioni intercettare i clic dell'Explorer: l'estensione si accorge invece di quando la **scheda attiva cambia** e manda a Godot il file della nuova scheda. Da qui derivano alcuni comportamenti da conoscere:
- Se clicchi un file che è **già la scheda attiva**, non succede nulla, perché la scheda non cambia. In quel caso usa `Ctrl+Alt+G` o l'icona ↗.
- Il file si apre in Godot anche quando la sua scheda diventa attiva in un altro modo: cambiando scheda a mano, chiudendo la scheda davanti, con `Cmd+P` / `Ctrl+P` o con *Go to Definition*.
- La scheda che è già attiva quando VSCode si apre non viene mandata a Godot.
- Se Godot è chiuso, oppure rifiuta il file, compare solo un avviso in basso nella barra di stato, senza popup. I comandi manuali invece mostrano l'errore in un popup, come prima.

**Disattivarla o riattivarla:** palette dei comandi > **Godot: Toggle Open on Click**, che salva la scelta nel `.vscode/settings.json` del progetto. In alternativa puoi impostare a mano `godotOpenScene.openOnClick`.

**Limitarla ad alcuni tipi:** l'impostazione `godotOpenScene.openOnClickExtensions` (predefinito: tutti i tipi supportati). Per esempio, per non aprire gli shader al clic:
```json
"godotOpenScene.openOnClickExtensions": [".tscn", ".scn", ".tres", ".res"]
```

### File `.uid` e `.import` nascosti
Non fa parte dell'estensione: è un'impostazione di VSCode. Per nasconderli in **tutti** i progetti, mettila nelle impostazioni utente del profilo che usi per Godot (palette dei comandi > *Preferences: Open User Settings (JSON)*):

```json
"files.exclude": {
    "**/*.uid": true,
    "**/*.import": true
}
```

Per un solo progetto, puoi mettere la stessa cosa nel suo `.vscode/settings.json`. I file restano su disco e in git: Godot ne ha bisogno, non vanno cancellati.

### Provare il plugin senza l'estensione

Da un terminale (macOS/Linux), con Godot aperto:

```bash
printf 'res://scenes/main.tscn\n' | nc 127.0.0.1 6010
```

Sostituisci il percorso con un file che esiste davvero nel progetto. Deve rispondere `OK`, oppure `ERR ...` con il motivo.

---

## Problemi comuni

### "impossibile connettersi a Godot sulla porta 6010"
Nessun programma è in ascolto su quella porta. Le cause possibili sono:
- Godot non è aperto, oppure è aperto il Project Manager (la finestra con l'elenco dei progetti) e non l'editor del progetto;
- il plugin **Godot VSCode Bridge** non è abilitato (vedi "Attivare il plugin");
- la porta in VSCode (`godotOpenScene.port`) è diversa da quella di Godot (`godot_vscode_bridge/port`);
- all'avvio il plugin non è riuscito a mettersi in ascolto: guarda nell'Output di Godot (paragrafo successivo).

### Porta occupata
Nell'Output di Godot compare un avviso giallo come questo:
```
[Godot VSCode Bridge] Impossibile mettersi in ascolto su 127.0.0.1:6010 (...). La porta è probabilmente già occupata ...
```
Di solito succede perché:
- hai **due progetti Godot aperti** con il plugin attivo, e il secondo trova la porta già presa dal primo;
- un altro programma usa la porta 6010. Su macOS/Linux puoi scoprire quale con `lsof -nP -iTCP:6010 -sTCP:LISTEN`, su Windows con `netstat -ano | findstr :6010`.

Soluzione: scegli un'altra porta, per esempio 6011, sia in Godot (*Editor Settings > Godot VSCode Bridge > Port*) sia in VSCode (`godotOpenScene.port`).

Attenzione: se due editor Godot sono in ascolto su porte diverse, VSCode parla con quello che usa la porta configurata in VSCode. Se quell'editor ha aperto un altro progetto, risponderà `ERR il file non esiste nel progetto aperto`.

### "Godot non ha aperto il file: ..."
Il plugin ha ricevuto la richiesta ma l'ha rifiutata, e il messaggio spiega il motivo. Il caso più comune è *il file non esiste nel progetto aperto*: il file appartiene a un progetto diverso da quello aperto in Godot, oppure è appena stato creato e non è ancora stato salvato su disco. Con *impossibile caricare la risorsa* il file `.tres`/`.gdshader` esiste ma Godot non riesce a leggerlo (sintassi rotta, dipendenze mancanti): guarda gli errori nell'Output di Godot.

### "nessuna risposta da Godot entro 2 secondi"
Godot è in ascolto ma non risponde in tempo. Di solito l'editor è occupato (importazione di risorse, una finestra di dialogo aperta, uno script `@tool` bloccato). Aspetta che finisca e riprova.

### Il file si apre ma la finestra di Godot non viene in primo piano
Il plugin chiede di portare la finestra in primo piano, ma è il sistema operativo a decidere, e spesso lo impedisce per evitare che un'app "rubi" il focus mentre stai scrivendo in un'altra:
- **macOS:** le versioni recenti ignorano quasi sempre la richiesta. Il file viene comunque aperto: passa a Godot con `Cmd+Tab`. Un trucco utile è tenere Godot su un secondo monitor, oppure affiancato a VSCode.
- **Windows:** al posto di portarla davanti, spesso fa lampeggiare l'icona di Godot nella barra delle applicazioni. Basta cliccarla.
- **Linux:** dipende dal window manager. Alcuni la portano in primo piano, altri mostrano solo una notifica.

### Non vedo né l'icona né la voce nel menu col tasto destro
Quasi sempre l'estensione è installata in un profilo di VSCode diverso da quello che usa la finestra. Vedi la nota sui profili in "Compilare l'estensione". Per controllare: nella vista Estensioni cerca `Godot Open Scene`. Se non compare tra le installate, non è nel profilo attivo.

### La scorciatoia `Ctrl+Alt+G` non fa nulla
- Il cursore deve essere nel testo di un file supportato: la scorciatoia è disattivata negli altri file e quando il focus è su un altro pannello.
- Un'altra estensione potrebbe usare la stessa combinazione. Apri *Keyboard Shortcuts* (`Cmd+K Cmd+S` / `Ctrl+K Ctrl+S`), cerca `Open in Godot Editor` e assegna un'altra combinazione.
