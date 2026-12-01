#!/bin/bash

# Use macOS input sources for remote desktop sessions.
defaults write com.microsoft.rdc.macos \
	"ClientSettings.KeyboardDriverMode" -int 1
