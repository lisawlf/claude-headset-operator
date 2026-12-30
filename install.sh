#!/bin/bash
# Builds Claude Headset Operator, installs it for the current user and starts it at every login.
# Options are passed on to the helper, for example: ./install.sh --product 0x1234
set -euo pipefail
cd "$(dirname "$0")"

LABEL="io.github.lisawlf.claude-headset-operator"
APP="$HOME/Applications/Claude Headset Operator.app"
BIN="$APP/Contents/MacOS/claude-headset-operator"
PLIST="$HOME/Library/LaunchAgents/$LABEL.plist"
LOG="$HOME/Library/Logs/claude-headset-operator.log"

command -v swiftc >/dev/null || { echo "Apple's command line tools are missing. Run: xcode-select --install"; exit 1; }

BUILD="$(mktemp -d)"
trap 'rm -rf "$BUILD"' EXIT
echo "Building..."
swiftc -O Sources/main.swift -o "$BUILD/claude-headset-operator"
for arg in "$@"; do
  case "$arg" in --monitor|--help|-h) echo "Run $arg directly, see README."; exit 1;; esac
done

launchctl bootout "gui/$UID/$LABEL" 2>/dev/null || true
mkdir -p "$APP/Contents/MacOS" "$HOME/Library/LaunchAgents" "$HOME/Library/Logs"
cp Info.plist "$APP/Contents/Info.plist"
cp "$BUILD/claude-headset-operator" "$BIN"
codesign --force --sign - "$APP" 2>/dev/null

rm -f "$PLIST"
plutil -create xml1 "$PLIST"
plutil -insert Label -string "$LABEL" "$PLIST"
plutil -insert ProgramArguments -array "$PLIST"
i=0
for arg in "$BIN" "$@"; do
  plutil -insert "ProgramArguments.$i" -string "$arg" "$PLIST"
  i=$((i + 1))
done
plutil -insert RunAtLoad -bool true "$PLIST"
plutil -insert KeepAlive -bool true "$PLIST"
plutil -insert LimitLoadToSessionType -string Aqua "$PLIST"
plutil -insert ProcessType -string Interactive "$PLIST"
plutil -insert StandardOutPath -string "$LOG" "$PLIST"
plutil -insert StandardErrorPath -string "$LOG" "$PLIST"

# macOS can need a moment to finish unloading an earlier version.
for try in 1 2 3 4 5; do
  if launchctl bootstrap "gui/$UID" "$PLIST" 2>/dev/null; then
    echo "Installed and running. It starts by itself at every login."
    echo "Log: $LOG"
    exit 0
  fi
  sleep 1
done
echo "Installed, but macOS did not start it. Log out and back in, then check: $LOG"
exit 1
