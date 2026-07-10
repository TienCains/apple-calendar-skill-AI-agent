#!/bin/zsh
set -euo pipefail

SCRIPT_DIR="${0:A:h}"
LABEL="io.github.tiencains.apple-calendar-direct"
INSTALL_DIR="$HOME/Library/Application Support/CodexCalendarDirect"
HELPER="$INSTALL_DIR/calendar-direct"
MODULE_CACHE="$INSTALL_DIR/module-cache"
REQUEST_DIR="/private/tmp/codex-calendar-direct-${UID}"
LAUNCH_AGENT_DIR="$HOME/Library/LaunchAgents"
LAUNCH_AGENT="$LAUNCH_AGENT_DIR/$LABEL.plist"
LOG_FILE="$INSTALL_DIR/helper.log"

/bin/mkdir -p "$INSTALL_DIR" "$MODULE_CACHE" "$REQUEST_DIR" "$LAUNCH_AGENT_DIR"
/bin/chmod 700 "$REQUEST_DIR"

/usr/bin/xcrun --sdk macosx clang -O2 -fobjc-arc -fblocks \
  -fmodules-cache-path="$MODULE_CACHE" \
  -framework Foundation -framework EventKit \
  -Wl,-sectcreate,__TEXT,__info_plist,"$SCRIPT_DIR/calendar-direct-Info.plist" \
  "$SCRIPT_DIR/calendar-direct.m" -o "$HELPER"

/usr/bin/codesign --force --sign - \
  --identifier "$LABEL" "$HELPER"

/usr/bin/python3 "$SCRIPT_DIR/make-launch-agent.py" \
  "$LAUNCH_AGENT" "$LABEL" "$HELPER" "$REQUEST_DIR" "$INSTALL_DIR" "$LOG_FILE"
/usr/bin/plutil -lint "$LAUNCH_AGENT"

/bin/launchctl bootout "gui/${UID}/$LABEL" 2>/dev/null || true
/bin/launchctl bootstrap "gui/${UID}" "$LAUNCH_AGENT"
/bin/launchctl kickstart -k "gui/${UID}/$LABEL"

"$HELPER" list --source iCloud

/bin/echo "Apple Calendar Direct is installed and running."
