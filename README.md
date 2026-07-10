# Apple Calendar Direct for Codex

Directly create and verify Apple Calendar events from Codex on macOS—without clicking or controlling the Calendar app.

Apple Calendar Direct combines a Codex skill with a small, locally compiled EventKit helper. Natural-language requests such as “Call Alex tomorrow at 3 PM” or “Add a dentist appointment next Tuesday at 10” are resolved by Codex and written to your iCloud calendar through Apple's supported calendar API.

## Highlights

- Direct EventKit access; no Calendar UI automation
- Natural-language dates and time zones through Codex
- iCloud calendar selection with localized primary-calendar support
- Exact-duplicate prevention
- Notes, URLs, locations, alarms, and all-day events
- Read-back verification after every write
- Local-only request transport; no third-party calendar server

## Requirements

- macOS 14 or later
- Codex desktop app
- Xcode Command Line Tools (`xcode-select --install` if needed)
- An iCloud calendar configured in Apple Calendar

## Install

```bash
git clone https://github.com/TienCains/apple-calendar-direct.git
cd apple-calendar-direct
./install.sh
```

The installer:

1. Copies the skill to `${CODEX_HOME:-~/.codex}/skills/apple-calendar-direct`.
2. Compiles the EventKit helper locally from source.
3. Registers a per-user LaunchAgent so Codex's sandbox can send local calendar requests.
4. Asks for full Calendar access once so writes can be deduplicated and verified.

When macOS prompts for Calendar access, choose **Allow Full Access** for **Codex Calendar Direct**. Start a new Codex task after installation so the skill is discovered.

## Use

Tell Codex your schedule naturally:

```text
Call Alex tomorrow from 3 PM to 4 PM
Schedule a project check-in next Monday at 8 AM and remind me 15 minutes beforehand
Add a two-hour project review next Wednesday at 2 PM
```

You can also invoke the skill explicitly:

```text
Use $apple-calendar-direct to add dinner tomorrow at 7 PM.
```

## How it works

```mermaid
flowchart LR
    A["Natural-language request"] --> B["Codex skill resolves date and time"]
    B --> C["Local request directory, mode 0700"]
    C --> D["Per-user LaunchAgent"]
    D --> E["Apple EventKit"]
    E --> F["iCloud Calendar"]
```

Codex command execution is sandboxed from the Calendar XPC service. The helper runs as your user through `launchd`, accepts only local argument arrays in a private temporary directory, and calls EventKit. It does not open or control Calendar.app.

Full Calendar access is used because exact duplicate detection and post-write verification require reading events. The project contains no analytics, network client, cloud service, credentials, or prebuilt executable.

## Manual CLI

After installation:

```bash
~/.codex/skills/apple-calendar-direct/scripts/cal-direct.sh create \
  --source iCloud \
  --title "Project review" \
  --start "2030-04-16 15:00" \
  --end "2030-04-16 16:00" \
  --timezone "America/New_York"
```

List iCloud calendars:

```bash
~/.codex/skills/apple-calendar-direct/scripts/cal-direct.sh list --source iCloud
```

## Validate from source

```bash
./scripts/validate.sh
```

Validation compiles the helper, checks its property list and scripts, and runs the non-mutating help command. CI never requests Calendar access.

## Uninstall

```bash
./uninstall.sh --yes
```

Uninstalling removes the helper, LaunchAgent, request directory, and Codex skill. Existing calendar events are not deleted.

## License

MIT
