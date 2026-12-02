#!/bin/bash

# @raycast.schemaVersion 1
# @raycast.title Copy PKM Style Guide
# @raycast.mode compact
# @raycast.packageName PKM
# @raycast.description Copy PKM style rules as an MD file

set -euo pipefail
umask 077

export PATH="/opt/homebrew/bin:/usr/local/bin:/usr/bin:/bin:/usr/sbin:/sbin"

repo="$HOME/dotfiles/private-dotfiles"

cd "$repo"

if ! command -v clippy >/dev/null 2>&1; then
	echo "clippy is not installed"
	exit 1
fi

if [[ -n "$(git status --porcelain -- pkm/STYLE_GUIDE.md pkm/style/)" ]]; then
	echo "PKM style rules have uncommitted changes"
	exit 1
fi

revision="$(git rev-parse HEAD)"

rules=(
	pkm/STYLE_GUIDE.md
	pkm/style/editing.md
	pkm/style/formatting.md
	pkm/style/notation.md
	pkm/style/structure.md
	pkm/style/terminology.md
	pkm/style/todo.md
	pkm/style/writing.md
)

dir="$(mktemp -d "${TMPDIR:-/tmp}/pkm-style.XXXXXXXX")"
file="$dir/PKM_STYLE_GUIDE.md"

trap 'rm -f "$file"; rmdir "$dir"' EXIT

{
	printf '# PKM Style Guide\n\n'
	printf 'Revision: %s\n\n' "${revision:0:7}"

	for rule in "${rules[@]}"; do
		printf '\n---\n# File: %s\n\n' "${rule#pkm/}"
		git show "${revision}:${rule}"
	done
} > "$file"

clippy "$file"

trap - EXIT

echo "Copied PKM Style Guide (${revision:0:7})"
