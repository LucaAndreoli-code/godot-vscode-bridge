#!/usr/bin/env bash
# Salva in questa cartella la configurazione attuale di un profilo VSCode:
#   settings.json   <- settings.json del profilo
#   extensions.txt  <- estensioni installate nel profilo (escluse quelle local.*, come il bridge)
# Poi basta fare commit: install.sh applicherà la nuova configurazione.
#
# Uso: vscode/profile/export.sh [NOME_PROFILO]   (default: Godot)
set -euo pipefail

PROFILE="${1:-Godot}"
HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"

command -v code >/dev/null 2>&1 || { echo "Errore: manca il comando 'code'." >&2; exit 1; }
command -v node >/dev/null 2>&1 || { echo "Errore: manca il comando 'node'." >&2; exit 1; }

case "$(uname -s)" in
	Darwin) USER_DIR="$HOME/Library/Application Support/Code/User" ;;
	*)      USER_DIR="${XDG_CONFIG_HOME:-$HOME/.config}/Code/User" ;;
esac

# settings.json: deve essere JSON puro (install.sh non legge i commenti).
GVB_USER_DIR="$USER_DIR" GVB_PROFILE="$PROFILE" GVB_OUT="$HERE/settings.json" node -e '
	const fs = require("fs"), path = require("path");
	const userDir = process.env.GVB_USER_DIR, name = process.env.GVB_PROFILE;
	let dir = userDir;
	if (name.toLowerCase() !== "default") {
		const profiles = JSON.parse(fs.readFileSync(path.join(userDir, "globalStorage", "storage.json"), "utf8")).userDataProfiles || [];
		const p = profiles.find(x => x.name === name);
		if (!p) { console.error("Errore: profilo \"" + name + "\" non trovato."); process.exit(1); }
		dir = path.join(userDir, "profiles", p.location);
	}
	const file = path.join(dir, "settings.json");
	const obj = fs.existsSync(file) ? JSON.parse(fs.readFileSync(file, "utf8")) : {};
	fs.writeFileSync(process.env.GVB_OUT, JSON.stringify(obj, null, 4) + "\n");
	console.log("settings.json: " + Object.keys(obj).length + " chiavi");
'

if [ "$(printf '%s' "$PROFILE" | tr '[:upper:]' '[:lower:]')" = "default" ]; then
	exts="$(code --list-extensions)"
else
	exts="$(code --list-extensions --profile "$PROFILE")"
fi
{
	echo "# Estensioni del profilo VSCode (una per riga, dal Marketplace)."
	echo "# L'estensione del bridge (local.godot-open-scene) arriva dalla GitHub Release, non da qui."
	printf '%s\n' "$exts" | grep -v '^local\.' | grep -v '^$' || true
} > "$HERE/extensions.txt"
echo "extensions.txt: $(grep -vc '^#' "$HERE/extensions.txt") estensioni"
