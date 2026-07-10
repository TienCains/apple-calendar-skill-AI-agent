#!/bin/zsh
set -euo pipefail

ROOT="${0:A:h:h}"
SKILL="$ROOT/skill"
TEMP_DIR="$(/usr/bin/mktemp -d "${TMPDIR:-/private/tmp}/apple-calendar-direct-validate.XXXXXX")"
trap '/bin/rm -rf "$TEMP_DIR"' EXIT

/bin/zsh -n "$ROOT/install.sh" "$ROOT/uninstall.sh" \
  "$SKILL/scripts/install.sh" "$SKILL/scripts/cal-direct.sh"
PYTHONPYCACHEPREFIX="$TEMP_DIR/pycache" /usr/bin/python3 -m py_compile \
  "$SKILL/scripts/calendar-ipc.py" "$SKILL/scripts/make-launch-agent.py"
/usr/bin/plutil -lint "$SKILL/scripts/calendar-direct-Info.plist"

/usr/bin/xcrun --sdk macosx clang -O2 -fobjc-arc -fblocks \
  -fmodules-cache-path="$TEMP_DIR/module-cache" \
  -framework Foundation -framework EventKit \
  -Wl,-sectcreate,__TEXT,__info_plist,"$SKILL/scripts/calendar-direct-Info.plist" \
  "$SKILL/scripts/calendar-direct.m" -o "$TEMP_DIR/calendar-direct"

"$TEMP_DIR/calendar-direct" help > "$TEMP_DIR/help.json"
/usr/bin/python3 -c 'import json,sys; data=json.load(open(sys.argv[1])); assert data["status"] == "help"' "$TEMP_DIR/help.json"

/usr/bin/grep -q '^name: apple-calendar-direct$' "$SKILL/SKILL.md"
/usr/bin/grep -q '^description: ' "$SKILL/SKILL.md"

/bin/echo "Validation passed."
