#!/usr/bin/env bash
set -euo pipefail
umask 077

export PATH="/opt/homebrew/bin:/usr/local/bin:/usr/bin:/bin:$PATH"

CLI_SOURCE="/Applications/Snippety.app/Contents/Tools/snippety"
CLI_LINK="/usr/local/bin/snippety"
BACKUP_SCRIPT="$HOME/dotfiles/mac/snippety/backup.sh"

LABEL="com.skyline.snippety.backup"
DOMAIN="gui/$(id -u)"
STATE_DIR="${XDG_STATE_HOME:-$HOME/.local/state}/dotfiles/snippety"
PLIST="$HOME/Library/LaunchAgents/$LABEL.plist"

# Validate dependencies.
[[ -x "$CLI_SOURCE" ]] || {
	echo "Snippety CLI not found: $CLI_SOURCE" >&2
	exit 1
}

[[ -x "$BACKUP_SCRIPT" ]] || {
	echo "Backup script not found: $BACKUP_SCRIPT" >&2
	exit 1
}

command -v python3 > /dev/null

# Install CLI symlink without overwriting existing files.
if [[ -L "$CLI_LINK" && "$(readlink "$CLI_LINK")" == "$CLI_SOURCE" ]]; then
	echo "Snippety CLI already configured."
elif [[ -e "$CLI_LINK" || -L "$CLI_LINK" ]]; then
	echo "Unexpected existing file: $CLI_LINK" >&2
	exit 1
else
	sudo mkdir -p /usr/local/bin
	sudo ln -s "$CLI_SOURCE" "$CLI_LINK"
fi

# Prepare directories.
mkdir -p "$HOME/Library/LaunchAgents" "$STATE_DIR"
chmod 700 "$STATE_DIR"

tmpfile="$(mktemp "$HOME/Library/LaunchAgents/.snippety-backup.XXXXXX")"
trap 'rm -f "$tmpfile"' EXIT

# Generate LaunchAgent configuration.
python3 - "$tmpfile" "$LABEL" "$BACKUP_SCRIPT" "$STATE_DIR" <<'PY'
import plistlib
import sys

path, label, script, state = sys.argv[1:]

config = {
    "Label": label,
    "ProgramArguments": ["/bin/bash", script],
    "RunAtLoad": True,
    "StartInterval": 3600,
    "StandardOutPath": state + "/backup.log",
    "StandardErrorPath": state + "/backup-error.log",
}

with open(path, "wb") as f:
    plistlib.dump(config, f)
PY

/usr/bin/plutil -lint "$tmpfile"

# Update the LaunchAgent only when necessary.
if [[ -f "$PLIST" ]] && cmp -s "$tmpfile" "$PLIST"; then
	echo "LaunchAgent configuration unchanged."
else
	if launchctl print "$DOMAIN/$LABEL" > /dev/null 2>&1; then
		launchctl bootout "$DOMAIN/$LABEL"
	fi
	mv -f "$tmpfile" "$PLIST"
fi

# Register if not already loaded.
if ! launchctl print "$DOMAIN/$LABEL" > /dev/null 2>&1; then
	launchctl bootstrap "$DOMAIN" "$PLIST"
fi

echo "[SUCCESS] Snippety backup configured."
