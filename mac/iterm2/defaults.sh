#!/usr/bin/env bash
set -e

ITERM2_PREFS_DIR="$HOME/dotfiles/private-dotfiles/mac/iterm2"

if [ ! -f "$ITERM2_PREFS_DIR/com.googlecode.iterm2.plist" ]; then
	echo "iTerm2 preferences not found."
	exit 1
fi

# Validate the preferences file
plutil -lint "$ITERM2_PREFS_DIR/com.googlecode.iterm2.plist"

# Load preferences from private-dotfiles
defaults write com.googlecode.iterm2 PrefsCustomFolder \
	-string "$ITERM2_PREFS_DIR"

defaults write com.googlecode.iterm2 LoadPrefsFromCustomFolder \
	-bool true

# Automatically save changes to the preferences file
defaults write com.googlecode.iterm2 NoSyncNeverRemindPrefsChangesLostForFile \
	-bool true

defaults write com.googlecode.iterm2 NoSyncNeverRemindPrefsChangesLostForFile_selection \
	-int 2
