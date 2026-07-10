#!/usr/bin/env python3
import json
import os
import sys


def emit(payload, stream=sys.stdout):
    json.dump(payload, stream, ensure_ascii=False, indent=2, sort_keys=True)
    stream.write("\n")


mode = sys.argv[1] if len(sys.argv) > 1 else ""

if mode == "write":
    path = sys.argv[2]
    temporary = path + ".tmp"
    os.makedirs(os.path.dirname(path), mode=0o700, exist_ok=True)
    with open(temporary, "w", encoding="utf-8") as handle:
        json.dump({"arguments": sys.argv[3:]}, handle, ensure_ascii=False)
    os.replace(temporary, path)
elif mode == "read":
    with open(sys.argv[2], encoding="utf-8") as handle:
        payload = json.load(handle)
    emit(payload)
    raise SystemExit(1 if payload.get("status") == "error" else 0)
elif mode == "backend-error":
    emit(
        {
            "status": "error",
            "error": "calendar_backend_not_installed",
            "installer": sys.argv[2],
            "message": "Run the installer once from Terminal, then grant macOS Calendar access.",
        },
        sys.stderr,
    )
elif mode == "timeout-error":
    emit(
        {
            "status": "error",
            "error": "calendar_backend_timeout",
            "message": "The Calendar helper did not respond within 120 seconds.",
        },
        sys.stderr,
    )
else:
    emit({"status": "error", "error": "invalid_ipc_mode"}, sys.stderr)
    raise SystemExit(2)
