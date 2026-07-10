---
name: apple-calendar-direct
description: Directly create and verify events in macOS Apple Calendar through EventKit without controlling the Calendar UI. Use for requests to add, import, schedule, record, or check personal calendar events, especially iCloud calendar requests, relative-date appointments, timed events, all-day events, notes, URLs, locations, and reminders.
---

# Apple Calendar Direct

Write calendar data through macOS EventKit. Do not control or click the Calendar app.

## Workflow

1. Resolve natural-language dates against the current date and timezone supplied by the environment.
   - Interpret `next Monday` as Monday of the next calendar week unless the user's locale clearly implies another convention.
   - Resolve relative phrases such as `tomorrow`, `next week`, and `the following Monday` before calling the helper.
   - Preserve a timezone explicitly stated by the user; otherwise use the environment timezone.
   - If only a start time is supplied, default to one hour unless context clearly implies another duration.
   - Ask only when ambiguity would materially change the event.
2. Default to source `iCloud`. Omit `--calendar` unless the user names one; the helper selects the writable iCloud default, then a localized primary calendar, then the sole writable iCloud calendar. If selection is ambiguous, run `list --source iCloud` and ask the user once.
3. Run `{baseDir}/scripts/cal-direct.sh create` with fully resolved values. Quote every argument; never use `eval`.
4. Read the JSON result. Treat `created` as a new event and `exists` as a verified exact duplicate that was not recreated.
5. Report the absolute date, local time, timezone, and calendar. Do not claim success if the command fails.

## Create an event

```bash
{baseDir}/scripts/cal-direct.sh create \
  --source "iCloud" \
  --title "Dentist appointment" \
  --start "2030-04-16 10:00" \
  --end "2030-04-16 11:00" \
  --timezone "America/New_York"
```

Optional arguments:

- `--location "..."`
- `--notes "..."`
- `--url "https://..."`
- `--alarm-minutes 15` for a reminder before the event
- `--all-day` with an exclusive end date at midnight
- `--allow-duplicate` only when the user explicitly wants another identical event

## Inspect calendars or events

```bash
{baseDir}/scripts/cal-direct.sh list
{baseDir}/scripts/cal-direct.sh search \
  --source "iCloud" --calendar "Calendar" \
  --from "2030-04-16 00:00" --to "2030-04-17 00:00" \
  --timezone "America/New_York" --query "dentist"
```

Use `list` only when the requested calendar cannot be resolved. Use `search` for verification or when the user asks to check events.

## Permission handling

This skill uses a per-user LaunchAgent because Codex command execution is sandboxed from the macOS Calendar service. It still writes through EventKit and never controls the Calendar UI.

If the command reports `calendar_backend_not_installed`, ask the user to run the repository installer once in Terminal. For a directly copied skill, run:

```bash
~/.codex/skills/apple-calendar-direct/scripts/install.sh
```

The installer compiles and starts the signed background helper, then requests Calendar access. The user must grant that system permission once. If a later command reports `calendar_access_denied`, ask the user to enable Calendar access for **Codex Calendar Direct** in **System Settings → Privacy & Security → Calendars**, then retry. Never fall back to UI automation unless the user explicitly requests it.
