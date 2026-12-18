#!/usr/bin/env bash
# Installa Godot VSCode Bridge nel progetto Godot della cartella corrente:
#   - submodule addons/godot-vscode-bridge (con git init se il progetto non è un repo)
#   - plugin attivato in project.godot
#   - estensione VSCode "Godot Open Scene" nel profilo indicato
#   - .uid e .import nascosti nell'explorer di quel profilo
#
# Uso (dalla cartella del progetto, o da una sua sottocartella):
#   curl -fsSL https://raw.githubusercontent.com/LucaAndreoli-code/godot-vscode-bridge/main/install.sh | bash
#   curl -fsSL .../install.sh | bash -s -- --skip-vscode --profile Godot
#
# Opzioni (anche come variabili d'ambiente):
#   --profile NOME   / GVB_PROFILE=NOME     profilo VSCode (default: Godot)
#   --skip-vscode    / GVB_SKIP_VSCODE=1    salta estensione e impostazioni VSCode
#   --ref BRANCH     / GVB_REF=BRANCH       branch del submodule (default: main)
#
# Ogni passo è ripetibile: se è già fatto viene saltato.
# Compatibile con il bash 3.2 di macOS (niente array associativi, mapfile, ecc.).

set -euo pipefail

REPO_URL="https://github.com/LucaAndreoli-code/godot-vscode-bridge.git"
ADDON_DIR="addons/godot-vscode-bridge"
PLUGIN_RES="res://$ADDON_DIR/plugin.cfg"

GVB_TMP=""
SUMMARY=""

# --- output ----------------------------------------------------------------

if [ -t 1 ]; then
	C_BOLD=$'\033[1m'; C_GREEN=$'\033[32m'; C_YELLOW=$'\033[33m'; C_RED=$'\033[31m'; C_DIM=$'\033[2m'; C_RESET=$'\033[0m'
else
	C_BOLD=""; C_GREEN=""; C_YELLOW=""; C_RED=""; C_DIM=""; C_RESET=""
fi

step() { printf '\n%s==> %s%s\n' "$C_BOLD" "$1" "$C_RESET"; }
info() { printf '    %s\n' "$1"; }
ok()   { printf '    %s✓ %s%s\n' "$C_GREEN" "$1" "$C_RESET"; SUMMARY="${SUMMARY}  ✓ $1"$'\n'; }
skip() { printf '    %s• %s%s\n' "$C_DIM" "$1" "$C_RESET"; SUMMARY="${SUMMARY}  • $1"$'\n'; }
warn() { printf '    %s! %s%s\n' "$C_YELLOW" "$1" "$C_RESET"; SUMMARY="${SUMMARY}  ! $1"$'\n'; }
die()  { printf '\n%sErrore: %s%s\n' "$C_RED" "$1" "$C_RESET" >&2; exit 1; }

need() { command -v "$1" >/dev/null 2>&1 || die "manca il comando '$1'. $2"; }

cleanup() { if [ -n "$GVB_TMP" ]; then rm -rf "$GVB_TMP"; fi; }

usage() {
	cat <<'EOF_USAGE'
Uso: install.sh [--profile NOME] [--skip-vscode] [--ref BRANCH]
  --profile NOME   profilo VSCode in cui installare l'estensione (default: Godot)
  --skip-vscode    installa solo il plugin Godot, salta estensione e impostazioni VSCode
  --ref BRANCH     branch del submodule (default: main)
Le stesse opzioni come variabili d'ambiente: GVB_PROFILE, GVB_SKIP_VSCODE=1, GVB_REF.
EOF_USAGE
}

# --- passi -----------------------------------------------------------------

# Risale dalla cartella corrente fino a trovare project.godot.
find_project_root() {
	local dir="$PWD"
	while [ "$dir" != "/" ]; do
		if [ -f "$dir/project.godot" ]; then printf '%s' "$dir"; return 0; fi
		dir="$(dirname "$dir")"
	done
	return 1
}

ensure_git_repo() {
	step "Repository git"
	if git -C "$ROOT" rev-parse --is-inside-work-tree >/dev/null 2>&1; then
		skip "repo git già presente ($(git -C "$ROOT" rev-parse --show-toplevel))"
	else
		git -C "$ROOT" init -q -b main
		ok "creato repo git (branch main) in $ROOT"
	fi
}

ensure_submodule() {
	step "Submodule $ADDON_DIR"
	local top prefix sub_path
	top="$(git -C "$ROOT" rev-parse --show-toplevel)"
	# Il progetto può stare in una sottocartella del repo: in .gitmodules il percorso
	# è relativo alla radice del repo, non a quella del progetto.
	prefix="$(git -C "$ROOT" rev-parse --show-prefix)"
	sub_path="${prefix}${ADDON_DIR}"

	local registered=""
	if [ -f "$top/.gitmodules" ]; then
		registered="$(git -C "$top" config -f .gitmodules --get-regexp '\.path$' 2>/dev/null | awk '{print $2}' || true)"
	fi

	# Niente "| grep -q" diretto: con pipefail il SIGPIPE del comando a monte darebbe un falso negativo.
	if printf '%s\n' "$registered" | grep -xF "$sub_path" >/dev/null; then
		if [ -f "$ROOT/$ADDON_DIR/plugin.cfg" ]; then
			skip "submodule già presente"
		else
			# Registrato ma vuoto: tipico dopo un "git clone" senza --recurse-submodules.
			git -C "$top" submodule update --init -- "$sub_path"
			ok "submodule inizializzato"
		fi
	elif [ -e "$ROOT/$ADDON_DIR" ]; then
		warn "$ADDON_DIR esiste ma non è un submodule: la lascio com'è"
	else
		git -C "$ROOT" submodule add -q -b "$REF" "$REPO_URL" "$ADDON_DIR"
		ok "submodule aggiunto ($REPO_URL, branch $REF)"
	fi
}

# Aggiunge il plugin a [editor_plugins] enabled=PackedStringArray(...) in project.godot,
# senza togliere gli altri. awk invece di node: così funziona anche con --skip-vscode.
enable_plugin() {
	step "Plugin in project.godot"
	local file="$ROOT/project.godot" tmp
	if grep -qF "\"$PLUGIN_RES\"" "$file"; then
		skip "plugin già attivo in project.godot"
		return
	fi
	tmp="$(mktemp)"
	awk -v p="$PLUGIN_RES" '
		BEGIN { insec = 0; done = 0 }
		/^\[/ {
			# Uscendo da [editor_plugins] senza aver trovato "enabled=": la aggiungo in fondo alla sezione.
			if (insec && !done) { print "enabled=PackedStringArray(\"" p "\")"; print ""; done = 1 }
			insec = ($0 == "[editor_plugins]")
		}
		insec && !done && /^enabled=PackedStringArray\(/ {
			if ($0 ~ /PackedStringArray\(\)/) sub(/\(\)/, "(\"" p "\")")
			else sub(/\)[ \t]*$/, ", \"" p "\")")
			done = 1
		}
		{ print }
		END {
			if (!done) {
				if (insec) print "enabled=PackedStringArray(\"" p "\")"
				else { print ""; print "[editor_plugins]"; print ""; print "enabled=PackedStringArray(\"" p "\")" }
			}
		}
	' "$file" > "$tmp"
	# cat invece di mv: conserva permessi e inode del file originale.
	cat "$tmp" > "$file"
	rm -f "$tmp"
	ok "plugin attivato in project.godot"
}

install_extension() {
	step "Estensione VSCode (profilo \"$PROFILE\")"
	local src="$ROOT/$ADDON_DIR/vscode" id version vsix
	if [ ! -f "$src/package.json" ]; then
		warn "manca $ADDON_DIR/vscode/package.json: estensione non installata"
		return
	fi
	id="$(node -p 'const p=require(process.argv[1]); p.publisher + "." + p.name' "$src/package.json")"
	version="$(node -p 'require(process.argv[1]).version' "$src/package.json")"

	local installed
	installed="$(code --list-extensions --show-versions --profile "$PROFILE" </dev/null 2>/dev/null || true)"
	if printf '%s\n' "$installed" | grep -ixF "$id@$version" >/dev/null; then
		skip "estensione $id@$version già installata"
		return
	fi

	# Build in una cartella temporanea: node_modules e out non finiscono nel progetto.
	GVB_TMP="$(mktemp -d)"
	cp -R "$src" "$GVB_TMP/vscode"
	rm -rf "$GVB_TMP/vscode/node_modules" "$GVB_TMP/vscode/out" "$GVB_TMP"/vscode/*.vsix
	info "compilo l'estensione ($id@$version)…"
	(
		cd "$GVB_TMP/vscode"
		npm ci --no-audit --no-fund --no-update-notifier --loglevel=error </dev/null
		npm run --silent compile </dev/null
		npm run --silent package </dev/null >/dev/null
	) || die "compilazione dell'estensione fallita"
	vsix="$(ls "$GVB_TMP"/vscode/*.vsix 2>/dev/null | head -n 1)"
	[ -n "$vsix" ] || die "pacchetto .vsix non generato"
	code --install-extension "$vsix" --profile "$PROFILE" --force </dev/null >/dev/null 2>&1 \
		|| die "installazione dell'estensione nel profilo \"$PROFILE\" fallita"
	ok "estensione $id@$version installata nel profilo \"$PROFILE\""
}

# Aggiunge **/*.uid e **/*.import a files.exclude nel settings.json del profilo.
hide_generated_files() {
	step "Nascondere .uid e .import in VSCode"
	local user_dir result
	case "$(uname -s)" in
		Darwin) user_dir="$HOME/Library/Application Support/Code/User" ;;
		*)      user_dir="${XDG_CONFIG_HOME:-$HOME/.config}/Code/User" ;;
	esac

	# Lo script node stampa una sola parola di esito; i dettagli vanno su stderr.
	result="$(GVB_USER_DIR="$user_dir" GVB_PROFILE="$PROFILE" node -e '
		const fs = require("fs"), path = require("path");
		const userDir = process.env.GVB_USER_DIR, name = process.env.GVB_PROFILE;
		let dir = userDir;
		// I profili non di default vivono in User/profiles/<id>; il nome -> id sta in storage.json.
		if (name && name.toLowerCase() !== "default") {
			let profiles = [];
			try {
				profiles = JSON.parse(fs.readFileSync(path.join(userDir, "globalStorage", "storage.json"), "utf8")).userDataProfiles || [];
			} catch (e) {}
			const p = profiles.find(x => x.name === name);
			if (!p) { console.log("noprofile"); process.exit(0); }
			dir = path.join(userDir, "profiles", p.location);
		}
		const file = path.join(dir, "settings.json");
		let text = "{}";
		if (fs.existsSync(file)) text = fs.readFileSync(file, "utf8");
		let obj;
		try { obj = JSON.parse(text.trim() === "" ? "{}" : text); }
		catch (e) { console.error(file); console.log("unparsable"); process.exit(0); }
		const ex = obj["files.exclude"] = obj["files.exclude"] || {};
		if (ex["**/*.uid"] === true && ex["**/*.import"] === true) { console.log("present"); process.exit(0); }
		ex["**/*.uid"] = true;
		ex["**/*.import"] = true;
		// Mantiene l indentazione che il file usa già (VSCode di solito usa tab o 4 spazi).
		const m = text.match(/^([ \t]+)"/m);
		if (fs.existsSync(file)) fs.copyFileSync(file, file + ".bak");
		fs.mkdirSync(dir, { recursive: true });
		fs.writeFileSync(file, JSON.stringify(obj, null, m ? m[1] : "\t") + "\n");
		console.log("updated");
	')"

	case "$result" in
		present)    skip "files.exclude contiene già .uid e .import" ;;
		updated)    ok "files.exclude aggiornato (backup in settings.json.bak)" ;;
		noprofile)  warn "profilo \"$PROFILE\" non trovato: aggiungi a mano files.exclude (vedi sotto)"; print_manual_exclude ;;
		unparsable) warn "settings.json del profilo non è JSON puro (commenti?): aggiungi a mano files.exclude"; print_manual_exclude ;;
		*)          warn "esito inatteso ($result): aggiungi a mano files.exclude"; print_manual_exclude ;;
	esac
}

print_manual_exclude() {
	info "In VSCode, profilo \"$PROFILE\": Preferences: Open User Settings (JSON), poi aggiungi:"
	info '  "files.exclude": { "**/*.uid": true, "**/*.import": true }'
}

# --- main ------------------------------------------------------------------

main() {
	PROFILE="${GVB_PROFILE:-Godot}"
	SKIP_VSCODE="${GVB_SKIP_VSCODE:-0}"
	REF="${GVB_REF:-main}"

	while [ $# -gt 0 ]; do
		case "$1" in
			--profile)     [ $# -ge 2 ] || die "--profile richiede un nome"; PROFILE="$2"; shift 2 ;;
			--profile=*)   PROFILE="${1#*=}"; shift ;;
			--skip-vscode) SKIP_VSCODE=1; shift ;;
			--ref)         [ $# -ge 2 ] || die "--ref richiede un branch"; REF="$2"; shift 2 ;;
			--ref=*)       REF="${1#*=}"; shift ;;
			-h|--help)     usage; exit 0 ;;
			*)             die "opzione sconosciuta: $1 (usa --help)" ;;
		esac
	done

	trap cleanup EXIT

	printf '%sGodot VSCode Bridge – installazione%s\n' "$C_BOLD" "$C_RESET"

	need git "Installa git e riprova."
	if [ "$SKIP_VSCODE" != "1" ]; then
		need node "Serve per compilare l'estensione (oppure usa --skip-vscode)."
		need npm  "Serve per compilare l'estensione (oppure usa --skip-vscode)."
		need code "Apri VSCode e lancia 'Shell Command: Install code command in PATH' (oppure usa --skip-vscode)."
	fi

	ROOT="$(find_project_root)" || die "nessun project.godot in $PWD o nelle cartelle superiori. Lancia lo script dalla cartella del progetto Godot."
	info "Progetto: $ROOT"

	ensure_git_repo
	ensure_submodule
	enable_plugin
	if [ "$SKIP_VSCODE" = "1" ]; then
		step "VSCode"
		skip "estensione e impostazioni VSCode saltate (--skip-vscode)"
	else
		install_extension
		hide_generated_files
	fi

	step "Riepilogo"
	printf '%s' "$SUMMARY"

	printf '\n%sProssimi passi%s\n' "$C_BOLD" "$C_RESET"
	if pgrep -i godot >/dev/null 2>&1; then
		info "Godot è aperto: chiudi e riapri il progetto, altrimenti potrebbe riscrivere project.godot senza il plugin."
	fi
	info "In Godot controlla Progetto > Impostazioni > Plugin: \"Godot VSCode Bridge\" deve essere attivo."
	if [ "$SKIP_VSCODE" != "1" ]; then
		info "In VSCode (profilo \"$PROFILE\") esegui \"Developer: Reload Window\" se era già aperto."
	fi
	info "Da committare nel progetto: .gitmodules, $ADDON_DIR, project.godot"
}

main "$@"
