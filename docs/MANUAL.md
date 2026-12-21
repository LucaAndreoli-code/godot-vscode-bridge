# Godot VSCode Bridge – manual

The [README](../README.md) is enough to install and use the bridge. This page has the details: how it works, what `install.sh` does, manual installation and common problems.

> The plugin and the extension print their messages in Italian. They are quoted here exactly as they appear, with an English translation alongside.

## How it works

Other files (`.gd` scripts, images, audio…) are not supported: the commands do not appear for them.

There are two pieces that work together:

| Piece | Where | What it does |
|---|---|---|
| Godot plugin "Godot VSCode Bridge" | `plugin.cfg` and `plugin.gd` in the root of this repo; in each project it ends up in `addons/godot-vscode-bridge/` | Inside the Godot editor, listens on `127.0.0.1:6010` and opens the files it is asked to open |
| VSCode extension "Godot Open Scene" | `vscode/` | Adds the command that sends the current file's `res://...` path to Godot. It is installed once and works in every folder that contains `project.godot` |

The "protocol" is minimal: VSCode connects, sends a line such as `res://scenes/main.tscn\n`, Godot replies `OK\n` or `ERR <reason>\n` and closes the connection. The server only accepts connections from the same computer (`127.0.0.1`), not from the network.

The repo is meant to be added to Godot projects as a **git submodule**: the repo root *is* the addon, so it is mounted directly at `addons/godot-vscode-bridge/`. The `vscode/` folder contains a `.gdignore` file, so Godot ignores it in every project.

## What `install.sh` does

Each step is skipped if it has already been done, so the script can be rerun safely.

1. If the project is not a git repo, runs `git init` (without committing).
2. Adds the submodule in `addons/godot-vscode-bridge/`. If it is registered but empty, for example after a clone, initializes it.
3. Enables the plugin in `project.godot` without touching the other plugins.
4. Creates the `Godot` VSCode profile if it does not exist. The VSCode CLI cannot create it by itself, so the script opens the project in VSCode with `--profile Godot` and waits for the profile to appear.
5. Downloads `godot-open-scene.vsix` from the latest [GitHub Release](https://github.com/LucaAndreoli-code/godot-vscode-bridge/releases/latest) and installs it in the profile, only if that version is not already installed. If the download fails and `node` and `npm` are installed, builds the extension from source.
6. Installs in the profile the extensions listed in [`vscode/profile/extensions.txt`](../vscode/profile/extensions.txt).
7. Merges [`vscode/profile/settings.json`](../vscode/profile/settings.json) into the profile's settings. It only adds missing keys and never overwrites anything; the backup goes to `settings.json.bak`. If the profile's file contains comments, it leaves it untouched and tells you what to add by hand.
8. In Godot's Editor Settings (the most recent `editor_settings-*.tres` file), sets VSCode as the external editor, but only if `exec_path` is empty. It uses the flags `--profile Godot {project} --goto {file}:{line}:{col}` and leaves a `.bak` backup. If Godot is open the step is skipped, because Godot rewrites that file when it closes.

Node.js is not needed: the installation's JS scripts run with the Node bundled in VSCode (`ELECTRON_RUN_AS_NODE`). The script works on macOS and Linux; on Windows you can use Git Bash, or install manually.

Variables for special cases:

| Variable | Effect |
|---|---|
| `GVB_VSIX_URL` | URL or mirror to download the `.vsix` from |
| `GVB_VSCODE_USER_DIR` | VSCode `User` folder, if it is not the standard one |
| `GVB_GODOT_CONFIG_DIR` | Folder that contains `editor_settings-*.tres` |

## The VSCode profile saved in the repo

[`vscode/profile/`](../vscode/profile/) contains the reference configuration:

- `settings.json`: autosave, hidden `.uid` and `.import` files, Claude Code options;
- `extensions.txt`: godot-tools, Claude Code, Markdown Mermaid.

After changing the profile in VSCode, save the new configuration to the repo and commit it:

```bash
vscode/profile/export.sh Godot
```

## Publishing a new version of the extension

1. Bump `version` in `vscode/package.json`.
2. Commit and create a tag, for example `git tag v1.3.0 && git push --tags`.
3. The GitHub Action `.github/workflows/release.yml` builds the `.vsix` and publishes it in the Release. From then on `install.sh` uses the new version.

---

## Manual installation

### Adding the plugin to a Godot project

From the project folder (it must be a git repo):

```bash
git submodule add https://github.com/LucaAndreoli-code/godot-vscode-bridge.git addons/godot-vscode-bridge
```

Then enable the plugin (see "Enabling the plugin") and commit `.gitmodules` and `addons/godot-vscode-bridge`.

**Updating the plugin in a project** to the latest version of the repo:

```bash
git submodule update --remote addons/godot-vscode-bridge
```

Then commit the new reference and, in Godot, disable and re-enable the plugin.

**Cloning a project that uses the submodule** (for example on another computer):

```bash
git clone --recurse-submodules <project-url>
# or, if you already cloned it without:
git submodule update --init
```

Without this step the `addons/godot-vscode-bridge/` folder stays empty and Godot reports the plugin as missing.

**Project without git:** copy `plugin.cfg`, `plugin.gd` and `plugin.gd.uid` by hand into `addons/godot-vscode-bridge/`.

---

### Enabling the plugin in the Godot project

1. Open the project in Godot.
2. Menu **Project > Project Settings…**.
3. **Plugins** tab.
4. In the **Godot VSCode Bridge** row, tick the **Enable** checkbox.
5. The **Output** panel at the bottom should show (*listening on*):
   ```
   [Godot VSCode Bridge] In ascolto su 127.0.0.1:6010
   ```

The plugin stays enabled in later sessions too: the choice is saved in `project.godot`.

**Changing the port (optional):** *Editor > Editor Settings…*, search for `godot_vscode_bridge` and change **Port**. The server restarts by itself on the new port. Remember to use the same number in VSCode (see below).

---

### Building the extension, creating the `.vsix` and installing it

The easiest way is to download the ready-made `godot-open-scene.vsix` from the [latest Release](https://github.com/LucaAndreoli-code/godot-vscode-bridge/releases/latest) and install it as explained below. To build it yourself you need [Node.js](https://nodejs.org/) (version 20 or later). To check whether it is already installed, open a terminal and type `node -v`.

This needs to be done **only once**, not for each project. All commands are run from this repo's `vscode/` folder:

```bash
cd godot-vscode-bridge/vscode

# 1. Download the development tools (TypeScript, vsce, ...) into node_modules/.
#    Only needed the first time, or after changing package.json.
npm install

# 2. Compile the TypeScript (src/) into JavaScript (out/).
#    If it prints no errors, everything went fine.
npm run compile

# 3. Create the installable package godot-open-scene-0.3.1.vsix.
#    vsce is already included in the dev dependencies: no separate install needed.
npm run package
```

Now install the `.vsix` in VSCode, in one of these two ways:

- **From the UI:** open the Extensions view (`Cmd+Shift+X` on macOS, `Ctrl+Shift+X` on Windows/Linux), click **…** at the top right of the panel, choose **Install from VSIX…** and select the `godot-open-scene-0.3.1.vsix` file.
- **From the terminal:**
  ```bash
  code --install-extension godot-open-scene-0.3.1.vsix
  ```
  On macOS, if the `code` command does not exist: in VSCode open the Command Palette (`Cmd+Shift+P`) and run *Shell Command: Install 'code' command in PATH*.

If VSCode asks, reload the window.

> **Do you use VSCode profiles?** `code --install-extension` installs into the *default* profile. If the project folder uses another profile (its name appears at the bottom left, on the gear icon), add `--profile "<profile name>"`, for example `code --install-extension godot-open-scene-0.3.1.vsix --profile Godot`. Alternatively, install with *Install from VSIX…* from the project window: that way it ends up in the profile you are using.

**Changing the port in VSCode (optional):** *Settings* (`Cmd+,` / `Ctrl+,`), search for `godotOpenScene.port` and set the same value used in Godot.

**Updating the extension after a code change:** bump `version` in `package.json`, rerun `npm run package` and install the new `.vsix` again.

---

## Trying it out

1. Open the project in Godot and check that the plugin is enabled (see "Enabling the plugin").
2. In VSCode, open the project folder (the one with `project.godot`) and open a supported file, for example a `.tscn` or a `.tres`.
3. Use one of these:
   - the ↗ icon in the editor title bar, at the top right;
   - right-click in the file's text > **Open in Godot Editor**;
   - right-click on the file in the Explorer view > **Open in Godot Editor**;
   - the **`Ctrl+Alt+G`** shortcut (on macOS it really is `Control`, not `Cmd`);
   - the Command Palette (`Cmd/Ctrl+Shift+P`) > **Godot: Open in Godot Editor**.
4. Godot opens the file as described in the table in the [README](../README.md). In VSCode, the status bar at the bottom shows `Aperto in Godot: res://...` ("opened in Godot") for a few seconds.

Commands, button and shortcut only appear for supported file types.

### Open on click
With a **click on a scene, resource or shader in the Explorer**, the file opens in a VSCode tab as usual and **also opens in Godot**. No shortcuts or right-clicks needed.

VSCode does not let extensions intercept Explorer clicks: instead, the extension notices when the **active tab changes** and sends the new tab's file to Godot. This leads to a few behaviors worth knowing:
- If you click a file that is **already the active tab**, nothing happens, because the tab does not change. In that case use `Ctrl+Alt+G` or the ↗ icon.
- The file also opens in Godot when its tab becomes active some other way: switching tabs by hand, closing the tab in front of it, with `Cmd+P` / `Ctrl+P` or with *Go to Definition*.
- The tab that is already active when VSCode starts is not sent to Godot.
- If Godot is closed, or rejects the file, only a warning appears in the status bar at the bottom, with no popup. The manual commands, on the other hand, still show the error in a popup.

**Turning it off or on:** Command Palette > **Godot: Toggle Open on Click**, which saves the choice in the project's `.vscode/settings.json`. Alternatively you can set `godotOpenScene.openOnClick` by hand.

**Limiting it to some types:** the `godotOpenScene.openOnClickExtensions` setting (default: all supported types). For example, to not open shaders on click:
```json
"godotOpenScene.openOnClickExtensions": [".tscn", ".scn", ".tres", ".res"]
```

### Hidden `.uid` and `.import` files
This is not part of the extension: it is a VSCode setting. To hide them in **all** projects, put it in the user settings of the profile you use for Godot (Command Palette > *Preferences: Open User Settings (JSON)*):

```json
"files.exclude": {
    "**/*.uid": true,
    "**/*.import": true
}
```

For a single project, you can put the same thing in its `.vscode/settings.json`. The files stay on disk and in git: Godot needs them, do not delete them.

### Testing the plugin without the extension

From a terminal (macOS/Linux), with Godot open:

```bash
printf 'res://scenes/main.tscn\n' | nc 127.0.0.1 6010
```

Replace the path with a file that actually exists in the project. It should reply `OK`, or `ERR ...` with the reason.

---

## Common problems

### "impossibile connettersi a Godot sulla porta 6010" (cannot connect to Godot on port 6010)
No program is listening on that port. Possible causes:
- Godot is not open, or the Project Manager (the window with the list of projects) is open instead of the project editor;
- the **Godot VSCode Bridge** plugin is not enabled (see "Enabling the plugin");
- the port in VSCode (`godotOpenScene.port`) differs from Godot's (`godot_vscode_bridge/port`);
- on startup the plugin failed to start listening: check Godot's Output (next section).

### Port in use
Godot's Output shows a yellow warning like this one (*cannot listen on 127.0.0.1:6010 … the port is probably already in use*):
```
[Godot VSCode Bridge] Impossibile mettersi in ascolto su 127.0.0.1:6010 (...). La porta è probabilmente già occupata ...
```
This usually happens because:
- you have **two Godot projects open** with the plugin enabled, and the second finds the port already taken by the first;
- another program is using port 6010. On macOS/Linux you can find out which with `lsof -nP -iTCP:6010 -sTCP:LISTEN`, on Windows with `netstat -ano | findstr :6010`.

Solution: choose another port, for example 6011, both in Godot (*Editor Settings > Godot VSCode Bridge > Port*) and in VSCode (`godotOpenScene.port`).

Note: if two Godot editors are listening on different ports, VSCode talks to the one using the port configured in VSCode. If that editor has a different project open, it will reply `ERR il file non esiste nel progetto aperto` (the file does not exist in the open project).

### "Godot non ha aperto il file: ..." (Godot did not open the file)
The plugin received the request but rejected it, and the message explains why. The most common case is *il file non esiste nel progetto aperto* (the file does not exist in the open project): the file belongs to a different project from the one open in Godot, or it has just been created and not yet saved to disk. With *impossibile caricare la risorsa* (cannot load the resource) the `.tres`/`.gdshader` file exists but Godot cannot read it (broken syntax, missing dependencies): check the errors in Godot's Output.

### "nessuna risposta da Godot entro 2 secondi" (no response from Godot within 2 seconds)
Godot is listening but does not reply in time. Usually the editor is busy (importing resources, a dialog is open, a stuck `@tool` script). Wait for it to finish and try again.

### The file opens but the Godot window does not come to the front
The plugin asks for the window to be brought to the front, but the operating system decides, and it often prevents it to stop an app from "stealing" focus while you are typing in another:
- **macOS:** recent versions almost always ignore the request. The file is opened anyway: switch to Godot with `Cmd+Tab`. A useful trick is to keep Godot on a second monitor, or side by side with VSCode.
- **Windows:** instead of bringing it to the front, it often makes Godot's icon flash in the taskbar. Just click it.
- **Linux:** it depends on the window manager. Some bring it to the front, others only show a notification.

### I see neither the icon nor the right-click menu item
Almost always the extension is installed in a different VSCode profile from the one the window is using. See the note on profiles in "Building the extension". To check: in the Extensions view search for `Godot Open Scene`. If it does not appear among the installed ones, it is not in the active profile.

### The `Ctrl+Alt+G` shortcut does nothing
- The cursor must be in the text of a supported file: the shortcut is disabled in other files and when focus is on another panel.
- Another extension might use the same combination. Open *Keyboard Shortcuts* (`Cmd+K Cmd+S` / `Ctrl+K Ctrl+S`), search for `Open in Godot Editor` and assign another combination.
