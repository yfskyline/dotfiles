#!/usr/bin/env bash
set -euo pipefail
umask 077

fail() { printf 'Error: %s\n' "$*" >&2; exit 1; }
[[ $(uname -s) == Darwin ]] || fail 'macOS only.'
[[ $(id -u) != 0 ]] || fail 'Run as the logged-in user, not root.'
export PATH="/opt/homebrew/bin:/usr/local/bin:$PATH"

SCRIPT_DIR="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd -P)"
WORKFLOW="$SCRIPT_DIR/../snippety/document.wflow"
APP_HOME="$HOME/Library/Containers/pl.wojciechkulik.Snippety/Data"
HELPER_DIR="$APP_HOME/.snippety-helper"
APP=/Applications/SnippetyHelper.app
STUB='/System/Library/CoreServices/Automator Application Stub.app'
LABEL=app.snippety.helper
DOMAIN="gui/$(id -u)"
PLIST="$HOME/Library/LaunchAgents/$LABEL.plist"
REGISTER_LOGIN=0
SKIP_LOGIN_PROMPT=0
INSTALLER=''

while [[ $# -gt 0 ]]; do
	case "$1" in
		--register-login) REGISTER_LOGIN=1 ;;
		--skip-login-prompt) SKIP_LOGIN_PROMPT=1 ;;
		--installer)
			[[ $# -ge 2 ]] || fail '--installer requires a file path.'
			INSTALLER="$2"; shift ;;
		-h|--help)
			printf 'Usage: %s [--installer FILE] [--register-login | --skip-login-prompt]\n' "$0"; exit 0 ;;
		*) fail "Unknown argument: $1" ;;
	esac
	shift
done

[[ "$REGISTER_LOGIN" != 1 || "$SKIP_LOGIN_PROMPT" != 1 ]] || fail 'Choose either --register-login or --skip-login-prompt.'

[[ -d "$APP_HOME" ]] || fail 'Launch the App Store version of Snippety first.'
[[ -f "$WORKFLOW" ]] || fail "Missing workflow: $WORKFLOW"
for cmd in python3 fswatch gtimeout; do
	command -v "$cmd" >/dev/null || fail "Missing dependency: $cmd"
done
/usr/bin/plutil -lint "$WORKFLOW"
workdir=$(mktemp -d)
appstage=''
cleanup() {
	rm -rf -- "$workdir"
	if [[ -n "$appstage" ]]; then
		rm -rf -- "$appstage"
	fi
}
trap cleanup EXIT

validate_helper() {
	local script
	for script in snippety-helper.sh processor.sh runner.sh; do
		[[ -f "$HELPER_DIR/bin/$script" && -x "$HELPER_DIR/bin/$script" ]] || fail "Missing executable: $HELPER_DIR/bin/$script"
		/bin/bash -n "$HELPER_DIR/bin/$script"
	done
	[[ -f "$HELPER_DIR/data/input" ]] || fail 'Missing IPC input file.'
	grep -Fq 'fswatch -o --latency 0.1 --no-defer ' "$HELPER_DIR/bin/snippety-helper.sh" || fail 'Existing fswatch patch differs; inspect manually.'
	grep -Fq 'let numberOfIterations=TIMEOUT*20' "$HELPER_DIR/bin/runner.sh" || fail 'Existing runner iteration patch differs; inspect manually.'
	grep -Fq 'sleep 0.05' "$HELPER_DIR/bin/runner.sh" || fail 'Existing runner sleep patch differs; inspect manually.'
}

# Never overwrite a working Helper or truncate its live IPC files.
if [[ -e "$HELPER_DIR" || -L "$HELPER_DIR" ]]; then
	validate_helper
	printf 'Keeping existing Helper: %s\n' "$HELPER_DIR"
else
	if [[ -n "$INSTALLER" ]]; then
		cp -- "$INSTALLER" "$workdir/upstream.sh"
	else
		curl -fsSL https://snippety.app/SnippetyHelper-Installer.sh -o "$workdir/upstream.sh"
	fi
	# Reuse only the three upstream generator functions, not the installer entry
	# point, updater, uninstaller, or broad process-kill logic.
	python3 - "$workdir/upstream.sh" "$workdir/generate.sh" <<'PY'
import re
import sys
from pathlib import Path

source = Path(sys.argv[1]).read_text()
functions = []
for name in ('create_helper_script', 'create_processor_script', 'create_runner_script'):
    matches = re.findall(r'^' + name + r'\s*\(\)\s*\{[^\n]*\n.*?^\}', source, re.M | re.S)
    if len(matches) != 1:
        sys.exit(f'Unexpected upstream function: {name}')
    functions.append(matches[0])
body = '\n\n'.join(functions)
for old, new in (
    ('fswatch -o ', 'fswatch -o --latency 0.1 --no-defer '),
    ('let numberOfIterations=TIMEOUT*5', 'let numberOfIterations=TIMEOUT*20'),
    ('sleep 0.20', 'sleep 0.05'),
):
    if body.count(new) == 1:
        continue
    if body.count(old) != 1:
        sys.exit(f'Unexpected upstream code: {old}')
    body = body.replace(old, new, 1)
header = '''#!/bin/bash
set -e
COMMAND_TIMEOUT=60
HELPER_DIR="$1"
BIN_DIR="$HELPER_DIR/bin"
INPUT_FILE="$HELPER_DIR/data/input"
OUTPUT_FILE="$HELPER_DIR/data/output"
'''
footer = '\ncreate_helper_script\ncreate_processor_script\ncreate_runner_script\n'
Path(sys.argv[2]).write_text(header + body + footer)
PY
	/bin/bash -n "$workdir/generate.sh"
	printf 'Installing Helper: %s\n' "$HELPER_DIR"
	mkdir -m 700 "$HELPER_DIR"
	mkdir -m 700 "$HELPER_DIR/bin" "$HELPER_DIR/data"
	: > "$HELPER_DIR/data/input"
	# The upstream generators embed the final absolute paths in the scripts.
	/bin/bash "$workdir/generate.sh" "$HELPER_DIR"
	for script in snippety-helper.sh processor.sh runner.sh; do
		chmod 700 "$HELPER_DIR/bin/$script"
	done
	validate_helper
fi

if [[ -e "$APP" || -L "$APP" ]]; then
	/usr/bin/codesign --verify --strict "$APP"
	python3 - "$APP" "$WORKFLOW" <<'PY'
import plistlib
import sys
from pathlib import Path

app = Path(sys.argv[1]) / 'Contents'
with (app / 'Info.plist').open('rb') as f:
    if plistlib.load(f).get('CFBundleIdentifier') != 'com.apple.automator.SnippetyHelper':
        sys.exit('Existing application has an unexpected bundle ID; not overwriting.')
with (app / 'document.wflow').open('rb') as installed, open(sys.argv[2], 'rb') as expected:
    if plistlib.load(installed) != plistlib.load(expected):
        sys.exit('Existing workflow differs; review manually. Not overwriting.')
PY
	printf 'Keeping existing app: %s\n' "$APP"
else
	[[ -d "$STUB" ]] || fail 'Automator Application Stub not found. See README for GUI fallback.'
	[[ -w /Applications ]] || fail '/Applications is not writable. Create the app manually; do not use sudo.'
	appstage=$(mktemp -d /Applications/.snippety-build.XXXXXX)
	build="$appstage/SnippetyHelper.app"
	# cp -RX worked on macOS 26; ditto failed on system metadata.
	/bin/cp -RX "$STUB" "$build"
	cp "$WORKFLOW" "$build/Contents/document.wflow"
	python3 - "$build/Contents/Info.plist" <<'PY'
import plistlib
import sys
from pathlib import Path

path = Path(sys.argv[1])
config = plistlib.loads(path.read_bytes())
config.update({
    'CFBundleIdentifier': 'com.apple.automator.SnippetyHelper',
    'CFBundleName': 'SnippetyHelper',
    'CFBundleExecutable': 'Automator Application Stub',
    'CFBundlePackageType': 'APPL',
    'AMIsApplet': True,
    'AMStayOpen': False,
    'LSUIElement': True,
    'NSAppleEventsUsageDescription':
        'This workflow needs to control other applications to run.',
})
path.write_bytes(plistlib.dumps(config))
PY
	/usr/bin/plutil -lint "$build/Contents/Info.plist"
	/usr/bin/plutil -lint "$build/Contents/document.wflow"
	/usr/bin/codesign --force --sign - "$build"
	/usr/bin/codesign --verify --strict --verbose=2 "$build"
	[[ ! -e "$APP" && ! -L "$APP" ]] || fail 'Destination appeared during installation.'
	mv "$build" "$APP"
	printf 'Installed app: %s\n' "$APP"
fi

# Disable only the previous external Helper LaunchAgent. Do not touch the
# built-in Snippety login item or remove rollback files.
if [[ -e "$PLIST" && -e "$PLIST.disabled" ]]; then
	fail "Both legacy plist and its backup exist: $PLIST; review manually."
fi
if launchctl print "$DOMAIN/$LABEL" >/dev/null 2>&1; then
	launchctl bootout "$DOMAIN/$LABEL"
fi
if [[ -f "$PLIST" ]]; then
	mv "$PLIST" "$PLIST.disabled"
	printf 'Disabled legacy LaunchAgent: %s.disabled\n' "$PLIST"
fi

printf '\nSetup complete. Existing Helper processes were not restarted.\n'
printf 'Check running processes before starting a second Helper.\n'
printf 'First launch: open %s (allow app data and Chrome access when prompted).\n' "$APP"

# Default: ask the user to verify the GUI without requesting Apple Events access.
# Explicit --register-login uses System Events and checks the registered path.
if [[ "$REGISTER_LOGIN" == 1 ]]; then
	if result=$(/usr/bin/osascript - "$APP" <<'APPLESCRIPT'
on run argv
	set appPath to item 1 of argv
	tell application "System Events"
		if appPath is in (path of every login item) then
			return "Already registered"
		end if
		make login item at end with properties {path:appPath, hidden:false}
		if appPath is not in (path of every login item) then
			error "Login item not confirmed; check System Settings."
		end if
		return "Registered successfully"
	end tell
end run
APPLESCRIPT
	); then
		printf 'Login Items: %s: %s\n' "$result" "$APP"
	else
		printf 'Login item registration failed. Add %s manually in System Settings > General > Login Items & Extensions.\n' "$APP" >&2
		exit 1
	fi
elif [[ "$SKIP_LOGIN_PROMPT" != 1 ]]; then
	printf '\n[Action required] Login Items\nApplication: %s\n\n' "$APP"
	printf 'Check System Settings > General > Login Items & Extensions > Open at Login.\n'
	printf 'If the application is not listed, click + and add it.\n'
	if [[ -t 0 && -t 1 ]]; then
		if read -r -p 'Open Login Items settings to check registration? [Y/n] ' reply; then
			case "$reply" in
				''|[yY]|[yY][eE][sS])
					if ! /usr/bin/open 'x-apple.systempreferences:com.apple.LoginItems-Settings.extension'; then
						printf 'Could not open Login Items settings. Open them manually.\n' >&2
					fi
					printf 'Confirm the application is listed under Open at Login.\n'
					;;
				*) printf 'Login item check skipped; verify it manually.\n' ;;
			esac
		fi
	else
		printf 'Non-interactive session: please verify the login item manually.\n'
	fi
fi

# Optional: hide the Automator progress icon.
if [[ "$SKIP_LOGIN_PROMPT" != 1 ]]; then
	printf '\n[Optional] Menu Bar\n'
	printf 'System Settings > Menu Bar > ScriptMonitor > OFF\n'

	if [[ -t 0 && -t 1 ]]; then
		if read -r -p 'Open Menu Bar settings? [y/N] ' reply; then
			case "$reply" in
				[yY]|[yY][eE][sS])
					if ! /usr/bin/open 'x-apple.systempreferences:com.apple.ControlCenter-Settings.extension'; then
						printf 'Could not open Menu Bar settings. Open them manually.\n' >&2
					fi
					;;
			esac
		fi
	fi
fi
