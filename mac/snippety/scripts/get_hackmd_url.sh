#!/usr/bin/env bash

set -euo pipefail

url=$(/usr/bin/osascript -e \
	'tell application "Google Chrome" to get URL of active tab of front window')

# Remove HackMD view mode suffixes
url="${url%\?edit}"
url="${url%\?both}"
url="${url%\?view}"

printf '%s' "$url"
