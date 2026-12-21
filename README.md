# Godot VSCode Bridge

Opens the scene, resource or shader you are looking at in VSCode **in Godot, in the editor that is already open.** No new Godot instance is started.

| File | In Godot |
|---|---|
| `.tscn`, `.scn` | opens the scene, or switches to its tab if it is already open |
| `.tres`, `.res` | opens the resource in the Inspector or in its dedicated editor |
| `.gdshader`, `.gdshaderinc` | opens the shader editor |

## Installation

From a Godot project folder, **with Godot closed**:

```bash
curl -fsSL https://raw.githubusercontent.com/LucaAndreoli-code/godot-vscode-bridge/main/install.sh | bash
```

The command does everything that is needed:

- adds the plugin to the project, as a submodule in `addons/godot-vscode-bridge/`, and enables it;
- creates the `Godot` VSCode profile with the settings and extensions saved in [`vscode/profile/`](vscode/profile/);
- installs the bridge's VSCode extension;
- sets VSCode as Godot's external editor.

Anything already configured is skipped, so you can rerun the script whenever you like.

**Requirements:** Godot 4.2 or later, `git`, `curl` and VSCode with the `code` command in your PATH. If `code` is missing: in VSCode, Command Palette > *Shell Command: Install 'code' command in PATH*. Node.js is not needed.

When it finishes, commit `.gitmodules`, `addons/godot-vscode-bridge` and `project.godot`.

**On another computer or after cloning the project:** rerun the same command from the project folder. It initializes the submodule and recreates the profile, extensions and settings.

## Usage

Open the project in Godot and in VSCode, then on a scene, resource or shader:

- **a click in the Explorer** also opens the file in Godot (*Godot: Toggle Open on Click* to turn this off);
- **`Ctrl+Alt+G`** (on macOS too), the ↗ icon at the top right, or right-click > **Open in Godot Editor**.

If nothing happens, check that Godot's Output panel shows `[Godot VSCode Bridge] In ascolto su 127.0.0.1:6010` ("listening on").

## Options

Pass them with `bash -s -- <options>`, for example `curl -fsSL …/install.sh | bash -s -- --skip-vscode`.

| Option | Effect |
|---|---|
| `--profile NAME` | VSCode profile to use or create (default `Godot`; `default` = the default profile) |
| `--skip-vscode` | Godot plugin only |
| `--skip-profile` | bridge extension only, without the profile's settings and extensions |
| `--skip-godot-editor` | do not modify Godot's Editor Settings |
| `--ref BRANCH` | submodule branch (default `main`) |

## Updating

```bash
git submodule update --remote addons/godot-vscode-bridge
```

Then rerun the installation command, which also updates the VSCode extension.

## More

Manual installation, TCP port, protocol, VSCode profile, publishing releases and common problems: see [docs/MANUAL.md](docs/MANUAL.md).
