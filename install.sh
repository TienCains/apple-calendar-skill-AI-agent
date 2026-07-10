#!/bin/zsh
set -euo pipefail

ROOT="${0:A:h}"
CODEX_ROOT="${CODEX_HOME:-$HOME/.codex}"
SKILLS_DIR="$CODEX_ROOT/skills"
TARGET="$SKILLS_DIR/apple-calendar-direct"
STAGING="$SKILLS_DIR/.apple-calendar-direct.install.$$"
BACKUP=""

/bin/mkdir -p "$SKILLS_DIR"
/bin/rm -rf "$STAGING"
/bin/cp -R "$ROOT/skill" "$STAGING"
/bin/chmod +x "$STAGING/scripts/cal-direct.sh" "$STAGING/scripts/install.sh" \
  "$STAGING/scripts/calendar-ipc.py" "$STAGING/scripts/make-launch-agent.py"

if [[ -e "$TARGET" ]]; then
  BACKUP="$TARGET.backup.$(/bin/date +%Y%m%d%H%M%S)"
  /bin/mv "$TARGET" "$BACKUP"
fi

/bin/mv "$STAGING" "$TARGET"
if ! "$TARGET/scripts/install.sh"; then
  /bin/rm -rf "$TARGET"
  if [[ -n "$BACKUP" && -e "$BACKUP" ]]; then
    /bin/mv "$BACKUP" "$TARGET"
  fi
  /bin/echo "Installation failed; the previous skill was restored." >&2
  exit 1
fi

/bin/echo "Installed skill: $TARGET"
if [[ -n "$BACKUP" ]]; then
  /bin/echo "Previous skill backup: $BACKUP"
fi
/bin/echo "Start a new Codex task to use Apple Calendar Direct."
