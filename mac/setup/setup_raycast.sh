#!/usr/bin/env bash

set -euo pipefail

RAYCONFIG="$HOME/dotfiles/mac/raycast/skyline.rayconfig"

if [[ ! -f "$RAYCONFIG" ]]; then
	echo "Raycast config not found: $RAYCONFIG" >&2
	exit 1
fi

open "$RAYCONFIG"
