#!/usr/bin/env bash
set -euo pipefail
umask 077

export PATH="/opt/homebrew/bin:/usr/local/bin:/usr/bin:/bin:$PATH"

SNIPPETY="/usr/local/bin/snippety"
BACKUP_DIR="${XDG_STATE_HOME:-$HOME/.local/state}/dotfiles/snippety/backups"
BACKUP_FILE="$BACKUP_DIR/$(date +%F).json"

mkdir -p "$BACKUP_DIR"
chmod 700 "$BACKUP_DIR"

# Skip if today's backup already exists.
if [[ -s "$BACKUP_FILE" && "${1:-}" != "--force" ]]; then
	exit 0
fi

# Export to a temporary file in the same filesystem.
tmpfile="$(mktemp "$BACKUP_DIR/.snippety.XXXXXX")"
trap 'rm -f "$tmpfile"' EXIT

# Use stdout to avoid App Sandbox restrictions.
"$SNIPPETY" export > "$tmpfile"

# Validate the exported JSON.
python3 -m json.tool "$tmpfile" > /dev/null

# Replace the backup atomically.
mv -f "$tmpfile" "$BACKUP_FILE"

printf '[SUCCESS] Snippety backup: %s\n' "$BACKUP_FILE"

