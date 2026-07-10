#!/usr/bin/env python3
import plistlib
import sys


path, label, helper, request_dir, working_dir, log_file = sys.argv[1:]
payload = {
    "Label": label,
    "ProgramArguments": [helper, "serve", "--request-dir", request_dir],
    "WorkingDirectory": working_dir,
    "RunAtLoad": True,
    "KeepAlive": True,
    "ProcessType": "Background",
    "StandardOutPath": log_file,
    "StandardErrorPath": log_file,
}
with open(path, "wb") as handle:
    plistlib.dump(payload, handle, sort_keys=True)
