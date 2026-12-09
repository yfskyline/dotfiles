#!/bin/bash

# @raycast.schemaVersion 1
# @raycast.title Copy PKM Style Guide
# @raycast.mode silent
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

status="$(git status --porcelain --untracked-files=all -- pkm/STYLE_GUIDE.md pkm/style/)"
if [[ -n "$status" ]]; then
	echo "PKM style rules have uncommitted changes"
	exit 1
fi

revision="$(git rev-parse HEAD)"

# Export the committed guide first, then all committed Markdown rules in path order.
rules=(pkm/STYLE_GUIDE.md)
rule_paths="$(git -c core.quotepath=false ls-tree -r --name-only "$revision" -- pkm/style/ | LC_ALL=C sort)"
while IFS= read -r rule; do
	case "$rule" in
		*.md) rules+=("$rule") ;;
	esac
done <<< "$rule_paths"

# Check relative inline Markdown links to rules before copying the export.
for rule in "${rules[@]}"; do
	references="$(git show "${revision}:${rule}" | awk -v base="${rule%/*}" '
		function normalize(path,   parts, stack, count, n, i, result) {
			count = split(path, parts, "/")
			n = 0
			for (i = 1; i <= count; i++) {
				if (parts[i] == "" || parts[i] == ".") continue
				if (parts[i] == "..") {
					if (n > 0) n--
				} else {
					stack[++n] = parts[i]
				}
			}
			result = ""
			for (i = 1; i <= n; i++) result = result (i == 1 ? "" : "/") stack[i]
			return result
		}
		{
			line = $0
			while (match(line, /\]\([^()[:space:]]+\.md(#[^()[:space:]]*)?\)/)) {
				target = substr(line, RSTART + 2, RLENGTH - 3)
				line = substr(line, RSTART + RLENGTH)
				if (target ~ /^(\/|[[:alpha:]][[:alnum:]+.-]*:)/) continue
				sub(/#.*/, "", target)
				path = normalize(base "/" target)
				if (path == "pkm/STYLE_GUIDE.md" || path ~ /^pkm\/style\//) print path
			}
		}
	')"
	if [[ -z "$references" ]]; then
		continue
	fi
	while IFS= read -r reference; do
		found=false
		for candidate in "${rules[@]}"; do
			if [[ "$candidate" == "$reference" ]]; then
				found=true
				break
			fi
		done
		if [[ "$found" == false ]]; then
			echo "Missing PKM style rule: $reference (referenced by $rule)" >&2
			exit 1
		fi
	done <<< "$references"
done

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
