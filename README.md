# Godot VSCode Bridge

Apre in **Godot, nell'editor già aperto,** la scena, la risorsa o lo shader che stai guardando in VSCode. Non parte una nuova istanza di Godot.

| File | In Godot |
|---|---|
| `.tscn`, `.scn` | apre la scena, o passa alla sua scheda se è già aperta |
| `.tres`, `.res` | apre la risorsa nell'Inspector o nel suo editor dedicato |
| `.gdshader`, `.gdshaderinc` | apre lo shader editor |

## Installazione

Dalla cartella di un progetto Godot, **con Godot chiuso**:

```bash
curl -fsSL https://raw.githubusercontent.com/LucaAndreoli-code/godot-vscode-bridge/main/install.sh | bash
```

Il comando fa tutto il necessario:

- aggiunge il plugin al progetto, come submodule in `addons/godot-vscode-bridge/`, e lo attiva;
- crea il profilo VSCode `Godot` con le impostazioni e le estensioni salvate in [`vscode/profile/`](vscode/profile/);
- installa l'estensione VSCode del bridge;
- imposta VSCode come editor esterno di Godot.

Quello che è già configurato viene saltato, quindi lo script si può rilanciare quando vuoi.

**Requisiti:** Godot 4.2 o successivo, `git`, `curl` e VSCode con il comando `code` nel PATH. Se `code` manca: in VSCode, palette dei comandi > *Shell Command: Install 'code' command in PATH*. Node.js non serve.

Alla fine fai commit di `.gitmodules`, `addons/godot-vscode-bridge` e `project.godot`.

**Su un altro PC o dopo un clone del progetto:** dalla cartella del progetto rilancia lo stesso comando. Inizializza il submodule e ricrea profilo, estensioni e impostazioni.

## Uso

Apri il progetto in Godot e in VSCode, poi su una scena, una risorsa o uno shader:

- **un clic nell'Explorer** apre il file anche in Godot (*Godot: Toggle Open on Click* per disattivarlo);
- **`Ctrl+Alt+G`** (anche su macOS), l'icona ↗ in alto a destra o il tasto destro > **Open in Godot Editor**.

Se non succede nulla, controlla che nell'Output di Godot ci sia `[Godot VSCode Bridge] In ascolto su 127.0.0.1:6010`.

## Opzioni

Si passano con `bash -s -- <opzioni>`, per esempio `curl -fsSL …/install.sh | bash -s -- --skip-vscode`.

| Opzione | Effetto |
|---|---|
| `--profile NOME` | profilo VSCode da usare o creare (default `Godot`; `default` = profilo predefinito) |
| `--skip-vscode` | solo il plugin Godot |
| `--skip-profile` | solo l'estensione del bridge, senza le impostazioni e le estensioni del profilo |
| `--skip-godot-editor` | non modificare gli Editor Settings di Godot |
| `--ref BRANCH` | branch del submodule (default `main`) |

## Aggiornare

```bash
git submodule update --remote addons/godot-vscode-bridge
```

Poi rilancia il comando di installazione, che aggiorna anche l'estensione VSCode.

## Altro

Installazione a mano, porta TCP, protocollo, profilo VSCode, pubblicazione delle release e problemi comuni: vedi [docs/MANUALE.md](docs/MANUALE.md).
