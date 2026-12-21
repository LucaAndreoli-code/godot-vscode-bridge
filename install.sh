#!/usr/bin/env bash
# Installa Godot VSCode Bridge nel progetto Godot della cartella corrente:
#   - submodule addons/godot-vscode-bridge (con git init se il progetto non è un repo)
#   - plugin attivato in project.godot
#   - profilo VSCode (default "Godot"): creato se manca, con le impostazioni e le
#     estensioni salvate in vscode/profile/ e l'estensione "Godot Open Scene"
#     scaricata dalla GitHub Release
#   - VSCode come editor esterno di Godot (Editor Settings), se non è già impostato
#
# Uso (dalla cartella del progetto, o da una sua sottocartella):
#   curl -fsSL https://raw.githubusercontent.com/LucaAndreoli-code/godot-vscode-bridge/main/install.sh | bash
#   curl -fsSL .../install.sh | bash -s -- --skip-vscode --profile Godot
#
# Opzioni (anche come variabili d'ambiente):
#   --profile NOME        / GVB_PROFILE=NOME          profilo VSCode (default: Godot; "default" = profilo predefinito)
#   --skip-vscode         / GVB_SKIP_VSCODE=1         solo il plugin Godot: niente VSCode né editor esterno
#   --skip-profile        / GVB_SKIP_PROFILE=1        niente impostazioni ed estensioni del profilo (solo il bridge)
#   --skip-godot-editor   / GVB_SKIP_GODOT_EDITOR=1   non toccare gli Editor Settings di Godot
#   --ref BRANCH          / GVB_REF=BRANCH            branch del submodule (default: main)
# Per casi particolari:
#   GVB_REPO_URL          URL del repo del submodule (default: GitHub; utile per fork e test)
#   GVB_VSIX_URL          URL del .vsix (default: ultima GitHub Release)
#   GVB_VSCODE_USER_DIR   cartella User di VSCode (default: quella standard del sistema)
#   GVB_GODOT_CONFIG_DIR  cartella degli editor_settings-*.tres di Godot
#
# Ogni passo è ripetibile: se è già fatto viene saltato.
# Serve solo git (+ curl e il comando "code" per la parte VSCode): node non è necessario,
# gli script JS girano con il Node incorporato in VSCode.
# Compatibile con il bash 3.2 di macOS (niente array associativi, mapfile, ecc.).

set -euo pipefail

REPO_URL="${GVB_REPO_URL:-https://github.com/LucaAndreoli-code/godot-vscode-bridge.git}"
VSIX_URL_DEFAULT="https://github.com/LucaAndreoli-code/godot-vscode-bridge/releases/latest/download/godot-open-scene.vsix"
ADDON_DIR="addons/godot-vscode-bridge"
PLUGIN_RES="res://$ADDON_DIR/plugin.cfg"

GVB_TMP=""
SUMMARY=""
JS_RUNNER=""      # "node" oppure l'eseguibile Electron di VSCode
JS_ELECTRON=0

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

tmpdir() { if [ -z "$GVB_TMP" ]; then GVB_TMP="$(mktemp -d)"; fi; }

usage() {
	cat <<'EOF_USAGE'
Uso: install.sh [--profile NOME] [--skip-vscode] [--skip-profile] [--skip-godot-editor] [--ref BRANCH]
  --profile NOME        profilo VSCode da usare/creare (default: Godot; "default" = profilo predefinito)
  --skip-vscode         installa solo il plugin Godot, salta tutto ciò che riguarda VSCode
  --skip-profile        installa solo l'estensione del bridge, senza impostazioni ed estensioni del profilo
  --skip-godot-editor   non impostare VSCode come editor esterno negli Editor Settings di Godot
  --ref BRANCH          branch del submodule (default: main)
Le stesse opzioni come variabili d'ambiente: GVB_PROFILE, GVB_SKIP_VSCODE=1, GVB_SKIP_PROFILE=1,
GVB_SKIP_GODOT_EDITOR=1, GVB_REF.
EOF_USAGE
}

# --- utilità ---------------------------------------------------------------

is_default_profile() { [ "$(printf '%s' "$PROFILE" | tr '[:upper:]' '[:lower:]')" = "default" ]; }

# "code" con --profile, tranne per il profilo predefinito.
code_p() {
	if is_default_profile; then code "$@"; else code "$@" --profile "$PROFILE"; fi
}

godot_running() { pgrep -i godot >/dev/null 2>&1; }

# Trova l'eseguibile Electron di VSCode partendo dal comando "code":
#   macOS: <App>.app/Contents/Resources/app/bin/code -> <App>.app/Contents/MacOS/<eseguibile>
#   Linux: /usr/share/code/bin/code                  -> /usr/share/code/code
find_vscode_electron() {
	local p dir name f
	p="$(command -v code)" || return 1
	name="$(basename "$p")"
	# Risolve i symlink a mano: "readlink -f" non c'è sui macOS più vecchi.
	while [ -h "$p" ]; do
		dir="$(dirname "$p")"
		p="$(readlink "$p")"
		case "$p" in /*) ;; *) p="$dir/$p" ;; esac
	done
	dir="$(cd -P "$(dirname "$p")" && pwd)" || return 1
	if [ -d "$dir/../../../MacOS" ]; then
		for f in "$dir/../../../MacOS"/*; do
			if [ -f "$f" ] && [ -x "$f" ]; then printf '%s' "$f"; return 0; fi
		done
	fi
	for f in "$dir/../$name" "$dir/../$(basename "$p")"; do
		if [ -f "$f" ] && [ -x "$f" ]; then printf '%s' "$f"; return 0; fi
	done
	return 1
}

# Sceglie come eseguire gli script JS: node se c'è, altrimenti il Node dentro VSCode.
setup_js_runner() {
	if command -v node >/dev/null 2>&1; then
		JS_RUNNER="node"; JS_ELECTRON=0; return 0
	fi
	local electron
	if electron="$(find_vscode_electron)" && ELECTRON_RUN_AS_NODE=1 "$electron" -e 'process.exit(0)' >/dev/null 2>&1; then
		JS_RUNNER="$electron"; JS_ELECTRON=1; return 0
	fi
	return 1
}

# Esegue uno script JS. I parametri si passano come variabili d'ambiente GVB_*.
run_js() {
	if [ "$JS_ELECTRON" = "1" ]; then
		ELECTRON_RUN_AS_NODE=1 "$JS_RUNNER" -e "$1"
	else
		"$JS_RUNNER" -e "$1"
	fi
}

vscode_user_dir() {
	if [ -n "${GVB_VSCODE_USER_DIR:-}" ]; then printf '%s' "$GVB_VSCODE_USER_DIR"; return; fi
	case "$(uname -s)" in
		Darwin) printf '%s' "$HOME/Library/Application Support/Code/User" ;;
		*)      printf '%s' "${XDG_CONFIG_HOME:-$HOME/.config}/Code/User" ;;
	esac
}

godot_config_dir() {
	if [ -n "${GVB_GODOT_CONFIG_DIR:-}" ]; then printf '%s' "$GVB_GODOT_CONFIG_DIR"; return; fi
	case "$(uname -s)" in
		Darwin) printf '%s' "$HOME/Library/Application Support/Godot" ;;
		*)      printf '%s' "${XDG_CONFIG_HOME:-$HOME/.config}/godot" ;;
	esac
}

# Funzione JS condivisa: cartella del profilo (User/ per il default, User/profiles/<id> per gli altri;
# il nome -> id sta in globalStorage/storage.json). null se il profilo non esiste.
JS_PROFILE_DIR='
const fs = require("fs"), path = require("path");
function profileDir() {
	const userDir = process.env.GVB_USER_DIR, name = process.env.GVB_PROFILE;
	if (!name || name.toLowerCase() === "default") return userDir;
	let profiles = [];
	try {
		profiles = JSON.parse(fs.readFileSync(path.join(userDir, "globalStorage", "storage.json"), "utf8")).userDataProfiles || [];
	} catch (e) {}
	const p = profiles.find(x => x.name === name);
	return p ? path.join(userDir, "profiles", p.location) : null;
}
'

profile_exists() {
	local r
	r="$(GVB_USER_DIR="$(vscode_user_dir)" GVB_PROFILE="$PROFILE" run_js "$JS_PROFILE_DIR"'
		console.log(profileDir() ? "yes" : "no");')"
	[ "$r" = "yes" ]
}

# --- passi: progetto Godot ---------------------------------------------------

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
# senza togliere gli altri. awk invece di JS: così funziona anche con --skip-vscode.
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

# --- passi: VSCode -----------------------------------------------------------

# Crea il profilo se non esiste. La CLI di VSCode non sa crearlo da sola
# (--install-extension risponde "Profile not found"): aprendo il progetto con
# --profile, VSCode lo crea. Poi si aspetta che compaia in storage.json.
ensure_profile() {
	step "Profilo VSCode \"$PROFILE\""
	if is_default_profile; then
		skip "uso il profilo predefinito"
		return
	fi
	if profile_exists; then
		skip "profilo già presente"
		return
	fi
	info "apro il progetto in VSCode con il profilo \"$PROFILE\" per crearlo…"
	code --profile "$PROFILE" "$ROOT" </dev/null >/dev/null 2>&1 || true
	local i=0
	while [ $i -lt 30 ]; do
		if profile_exists; then
			ok "profilo \"$PROFILE\" creato (il progetto è aperto in VSCode)"
			return
		fi
		sleep 1
		i=$((i + 1))
	done
	warn "il profilo \"$PROFILE\" non è comparso: uso il profilo predefinito"
	PROFILE="default"
}

# Id e versione dell'estensione nel submodule, come "publisher.name@version".
bridge_extension_id() {
	GVB_FILE="$1" run_js '
		const p = require(process.env.GVB_FILE);
		console.log(p.publisher + "." + p.name + "@" + p.version);'
}

install_extension() {
	step "Estensione \"Godot Open Scene\""
	local src="$ROOT/$ADDON_DIR/vscode" id_ver vsix installed
	if [ ! -f "$src/package.json" ]; then
		warn "manca $ADDON_DIR/vscode/package.json: estensione non installata"
		return
	fi
	id_ver="$(bridge_extension_id "$src/package.json")"

	installed="$(code_p --list-extensions --show-versions </dev/null 2>/dev/null || true)"
	if printf '%s\n' "$installed" | grep -ixF "$id_ver" >/dev/null; then
		skip "estensione $id_ver già installata"
		return
	fi

	tmpdir
	vsix="$GVB_TMP/godot-open-scene.vsix"
	info "scarico il .vsix dalla GitHub Release…"
	if ! curl -fsSL -o "$vsix" "$VSIX_URL"; then
		rm -f "$vsix"
		if command -v node >/dev/null 2>&1 && command -v npm >/dev/null 2>&1; then
			info "download non riuscito: compilo l'estensione dai sorgenti…"
			vsix="$(build_extension "$src")"
		else
			warn "download del .vsix non riuscito ($VSIX_URL) e node/npm assenti: estensione non installata"
			return
		fi
	fi
	code_p --install-extension "$vsix" --force </dev/null >/dev/null 2>&1 \
		|| die "installazione dell'estensione nel profilo \"$PROFILE\" fallita"
	ok "estensione installata ($id_ver)"
}

# Compila il .vsix in una cartella temporanea (node_modules e out non finiscono nel progetto)
# e ne stampa il percorso.
build_extension() {
	local src="$1" out
	tmpdir
	cp -R "$src" "$GVB_TMP/vscode"
	rm -rf "$GVB_TMP/vscode/node_modules" "$GVB_TMP/vscode/out" "$GVB_TMP"/vscode/*.vsix
	(
		cd "$GVB_TMP/vscode"
		npm ci --no-audit --no-fund --no-update-notifier --loglevel=error </dev/null
		npm run --silent compile </dev/null
		npm run --silent package </dev/null
	) >&2 || die "compilazione dell'estensione fallita"
	out="$(ls "$GVB_TMP"/vscode/*.vsix 2>/dev/null | head -n 1)"
	[ -n "$out" ] || die "pacchetto .vsix non generato"
	printf '%s' "$out"
}

# Installa le estensioni elencate in vscode/profile/extensions.txt che mancano.
install_profile_extensions() {
	step "Estensioni del profilo"
	local list="$ROOT/$ADDON_DIR/vscode/profile/extensions.txt" installed id added=0
	if [ ! -f "$list" ]; then
		warn "manca $ADDON_DIR/vscode/profile/extensions.txt"
		return
	fi
	installed="$(code_p --list-extensions </dev/null 2>/dev/null || true)"
	while IFS= read -r id || [ -n "$id" ]; do
		id="$(printf '%s' "$id" | sed -e 's/#.*//' -e 's/[[:space:]]//g')"
		[ -n "$id" ] || continue
		if printf '%s\n' "$installed" | grep -ixF "$id" >/dev/null; then
			continue
		fi
		if code_p --install-extension "$id" </dev/null >/dev/null 2>&1; then
			ok "estensione $id installata"
			added=$((added + 1))
		else
			warn "installazione di $id non riuscita"
		fi
	done < "$list"
	if [ $added -eq 0 ]; then skip "estensioni del profilo già installate"; fi
}

# Unisce vscode/profile/settings.json nel settings.json del profilo: aggiunge solo le
# chiavi mancanti (gli oggetti, come files.exclude, chiave per chiave), non sovrascrive nulla.
apply_profile_settings() {
	step "Impostazioni del profilo"
	local src="$ROOT/$ADDON_DIR/vscode/profile/settings.json" result
	if [ ! -f "$src" ]; then
		warn "manca $ADDON_DIR/vscode/profile/settings.json"
		return
	fi

	# Lo script JS stampa una parola di esito (più un numero); i dettagli vanno su stderr.
	result="$(GVB_USER_DIR="$(vscode_user_dir)" GVB_PROFILE="$PROFILE" GVB_SRC="$src" run_js "$JS_PROFILE_DIR"'
		const dir = profileDir();
		if (!dir) { console.log("noprofile"); process.exit(0); }
		const src = JSON.parse(fs.readFileSync(process.env.GVB_SRC, "utf8"));
		const file = path.join(dir, "settings.json");
		let text = "{}";
		if (fs.existsSync(file)) text = fs.readFileSync(file, "utf8");
		let obj;
		try { obj = JSON.parse(text.trim() === "" ? "{}" : text); }
		catch (e) { console.error(file); console.log("unparsable"); process.exit(0); }
		const isObj = v => v !== null && typeof v === "object" && !Array.isArray(v);
		let added = 0;
		for (const k of Object.keys(src)) {
			if (!(k in obj)) { obj[k] = src[k]; added++; }
			else if (isObj(obj[k]) && isObj(src[k])) {
				for (const sk of Object.keys(src[k])) {
					if (!(sk in obj[k])) { obj[k][sk] = src[k][sk]; added++; }
				}
			}
		}
		if (added === 0) { console.log("present"); process.exit(0); }
		// Mantiene l indentazione che il file usa già (VSCode di solito usa tab o 4 spazi).
		const m = text.match(/^([ \t]+)"/m);
		const existed = fs.existsSync(file);
		if (existed) fs.copyFileSync(file, file + ".bak");
		fs.mkdirSync(dir, { recursive: true });
		fs.writeFileSync(file, JSON.stringify(obj, null, m ? m[1] : "\t") + "\n");
		console.log((existed ? "updated " : "created ") + added);
	')"

	case "$result" in
		present)    skip "impostazioni già presenti" ;;
		updated*)   ok "aggiunte ${result#updated } impostazioni (backup in settings.json.bak)" ;;
		created*)   ok "aggiunte ${result#created } impostazioni (settings.json creato)" ;;
		noprofile)  warn "profilo \"$PROFILE\" non trovato: impostazioni non applicate"; print_manual_settings ;;
		unparsable) warn "settings.json del profilo non è JSON puro (commenti?): aggiungi a mano le impostazioni"; print_manual_settings ;;
		*)          warn "esito inatteso ($result): aggiungi a mano le impostazioni"; print_manual_settings ;;
	esac
}

print_manual_settings() {
	info "In VSCode, profilo \"$PROFILE\": Preferences: Open User Settings (JSON), poi copia le chiavi di"
	info "  $ADDON_DIR/vscode/profile/settings.json"
}

# --- passi: Godot Editor Settings -------------------------------------------

# Imposta VSCode come editor esterno nell'editor_settings-*.tres più recente,
# solo se exec_path è vuoto (una scelta già fatta dall'utente non si tocca).
configure_godot_editor() {
	step "VSCode come editor esterno di Godot"
	local dir file current code_path flags tmp
	dir="$(godot_config_dir)"
	file="$(ls "$dir"/editor_settings-*.tres 2>/dev/null | sort -V | tail -n 1 || true)"
	if [ -z "$file" ]; then
		warn "nessun editor_settings-*.tres in $dir (Godot mai avviato?)"
		print_manual_godot_editor
		return
	fi

	current="$(sed -n 's/^text_editor\/external\/exec_path = "\(.*\)"$/\1/p' "$file" | head -n 1)"
	if [ -n "$current" ]; then
		skip "editor esterno già impostato ($current) in $(basename "$file")"
		return
	fi
	if godot_running; then
		warn "Godot è aperto: alla chiusura riscriverebbe gli Editor Settings. Chiudilo e rilancia lo script"
		return
	fi

	code_path="$(command -v code)"
	flags="{project} --goto {file}:{line}:{col}"
	# Un nome di profilo con spazi andrebbe quotato dentro la stringa .tres: in quel caso lo omettiamo.
	if ! is_default_profile && [ "${PROFILE#* }" = "$PROFILE" ]; then
		flags="--profile $PROFILE $flags"
	fi

	tmp="$(mktemp)"
	awk -v path="$code_path" -v flags="$flags" '
		BEGIN { u = 0; p = 0; f = 0 }
		/^text_editor\/external\/use_external_editor = / { print "text_editor/external/use_external_editor = true"; u = 1; next }
		/^text_editor\/external\/exec_path = /           { print "text_editor/external/exec_path = \"" path "\""; p = 1; next }
		/^text_editor\/external\/exec_flags = /          { print "text_editor/external/exec_flags = \"" flags "\""; f = 1; next }
		{ print }
		END {
			# Chiavi assenti: [resource] è l ultima sezione del file, quindi basta aggiungerle in fondo.
			if (!u) print "text_editor/external/use_external_editor = true"
			if (!p) print "text_editor/external/exec_path = \"" path "\""
			if (!f) print "text_editor/external/exec_flags = \"" flags "\""
		}
	' "$file" > "$tmp"
	cp "$file" "$file.bak"
	cat "$tmp" > "$file"
	rm -f "$tmp"
	ok "editor esterno impostato in $(basename "$file") (backup .bak): $code_path $flags"
}

print_manual_godot_editor() {
	info "In Godot: Editor > Editor Settings > Text Editor > External:"
	info "  Use External Editor = on, Exec Path = $(command -v code || echo code),"
	info "  Exec Flags = {project} --goto {file}:{line}:{col}"
}

# --- main ------------------------------------------------------------------

main() {
	PROFILE="${GVB_PROFILE:-Godot}"
	SKIP_VSCODE="${GVB_SKIP_VSCODE:-0}"
	SKIP_PROFILE="${GVB_SKIP_PROFILE:-0}"
	SKIP_GODOT_EDITOR="${GVB_SKIP_GODOT_EDITOR:-0}"
	REF="${GVB_REF:-main}"
	VSIX_URL="${GVB_VSIX_URL:-$VSIX_URL_DEFAULT}"

	while [ $# -gt 0 ]; do
		case "$1" in
			--profile)           [ $# -ge 2 ] || die "--profile richiede un nome"; PROFILE="$2"; shift 2 ;;
			--profile=*)         PROFILE="${1#*=}"; shift ;;
			--skip-vscode)       SKIP_VSCODE=1; shift ;;
			--skip-profile)      SKIP_PROFILE=1; shift ;;
			--skip-godot-editor) SKIP_GODOT_EDITOR=1; shift ;;
			--ref)               [ $# -ge 2 ] || die "--ref richiede un branch"; REF="$2"; shift 2 ;;
			--ref=*)             REF="${1#*=}"; shift ;;
			-h|--help)           usage; exit 0 ;;
			*)                   die "opzione sconosciuta: $1 (usa --help)" ;;
		esac
	done
	[ -n "$PROFILE" ] || die "--profile non può essere vuoto"

	trap cleanup EXIT

	printf '%sGodot VSCode Bridge – installazione%s\n' "$C_BOLD" "$C_RESET"

	need git "Installa git e riprova."
	if [ "$SKIP_VSCODE" != "1" ]; then
		need code "Apri VSCode e lancia 'Shell Command: Install code command in PATH' (oppure usa --skip-vscode)."
		need curl "Installa curl e riprova (oppure usa --skip-vscode)."
		setup_js_runner || die "non trovo né node né il Node incorporato in VSCode. Installa Node.js (oppure usa --skip-vscode)."
	fi

	ROOT="$(find_project_root)" || die "nessun project.godot in $PWD o nelle cartelle superiori. Lancia lo script dalla cartella del progetto Godot."
	info "Progetto: $ROOT"

	ensure_git_repo
	ensure_submodule
	enable_plugin
	if [ "$SKIP_VSCODE" = "1" ]; then
		step "VSCode"
		skip "VSCode ed editor esterno saltati (--skip-vscode)"
	else
		ensure_profile
		install_extension
		if [ "$SKIP_PROFILE" = "1" ]; then
			step "Profilo"
			skip "impostazioni ed estensioni del profilo saltate (--skip-profile)"
		else
			install_profile_extensions
			apply_profile_settings
		fi
		if [ "$SKIP_GODOT_EDITOR" = "1" ]; then
			step "Editor esterno di Godot"
			skip "Editor Settings di Godot non toccati (--skip-godot-editor)"
		else
			configure_godot_editor
		fi
	fi

	step "Riepilogo"
	printf '%s' "$SUMMARY"

	printf '\n%sProssimi passi%s\n' "$C_BOLD" "$C_RESET"
	if godot_running; then
		info "Godot è aperto: chiudi e riapri il progetto, altrimenti potrebbe riscrivere project.godot senza il plugin."
	fi
	info "Apri il progetto in Godot: nell'Output deve comparire \"[Godot VSCode Bridge] In ascolto su 127.0.0.1:6010\"."
	if [ "$SKIP_VSCODE" != "1" ]; then
		if is_default_profile; then
			info "Apri il progetto in VSCode (code \"$ROOT\"); se era già aperto: \"Developer: Reload Window\"."
		else
			info "Apri il progetto in VSCode (code --profile \"$PROFILE\" \"$ROOT\"); se era già aperto: \"Developer: Reload Window\"."
		fi
	fi
	info "Da committare nel progetto: .gitmodules, $ADDON_DIR, project.godot"
}

main "$@"
