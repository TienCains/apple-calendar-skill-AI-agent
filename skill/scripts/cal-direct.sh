#!/bin/zsh
set -euo pipefail

SCRIPT_DIR="${0:A:h}"
REQUEST_DIR="/private/tmp/codex-calendar-direct-${UID}"
READY_FILE="$REQUEST_DIR/ready"

if [[ ! -f "$READY_FILE" ]]; then
  /usr/bin/python3 "$SCRIPT_DIR/calendar-ipc.py" backend-error "$SCRIPT_DIR/install.sh"
  exit 1
fi

REQUEST_ID="$(/usr/bin/uuidgen | /usr/bin/tr '[:upper:]' '[:lower:]')"
REQUEST_FILE="$REQUEST_DIR/$REQUEST_ID.request.json"
RESPONSE_FILE="$REQUEST_DIR/$REQUEST_ID.response.json"

/usr/bin/python3 "$SCRIPT_DIR/calendar-ipc.py" write "$REQUEST_FILE" "$@"

for _ in {1..2400}; do
  if [[ -f "$RESPONSE_FILE" ]]; then
    /usr/bin/python3 "$SCRIPT_DIR/calendar-ipc.py" read "$RESPONSE_FILE"
    result=$?
    /bin/rm -f "$RESPONSE_FILE"
    exit "$result"
  fi
  /bin/sleep 0.05
done

/bin/rm -f "$REQUEST_FILE"
/usr/bin/python3 "$SCRIPT_DIR/calendar-ipc.py" timeout-error
exit 1
