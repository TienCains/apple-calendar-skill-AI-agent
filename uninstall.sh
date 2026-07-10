#!/bin/zsh
set -euo pipefail

if [[ "${1:-}" != "--yes" ]]; then
  /bin/echo "This removes Apple Calendar Direct, but keeps all calendar events."
  /bin/echo "Run: $0 --yes"
  exit 2
fi

LABEL="io.github.tiencains.apple-calendar-direct"
CODEX_ROOT="${CODEX_HOME:-$HOME/.codex}"
SKILL_DIR="$CODEX_ROOT/skills/apple-calendar-direct"
INSTALL_DIR="$HOME/Library/Application Support/CodexCalendarDirect"
LAUNCH_AGENT="$HOME/Library/LaunchAgents/$LABEL.plist"
REQUEST_DIR="/private/tmp/codex-calendar-direct-${UID}"

/bin/launchctl bootout "gui/${UID}/$LABEL" 2>/dev/null || true
/bin/rm -f "$LAUNCH_AGENT"
/bin/rm -rf "$INSTALL_DIR" "$REQUEST_DIR" "$SKILL_DIR"
/bin/echo "Apple Calendar Direct was removed. Existing calendar events were kept."
