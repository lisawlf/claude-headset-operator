#!/bin/bash
# Stops Claude Headset Operator and removes everything install.sh added.
set -euo pipefail
LABEL="io.github.lisawlf.claude-headset-operator"
launchctl bootout "gui/$UID/$LABEL" 2>/dev/null || true
rm -f "$HOME/Library/LaunchAgents/$LABEL.plist" "$HOME/Library/Logs/claude-headset-operator.log"
rm -rf "$HOME/Applications/Claude Headset Operator.app"
echo "Claude Headset Operator has been removed."
