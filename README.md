# Daykeep

A daily task board for the Mac. One card per day, in the style of paper notes.

- Type tasks the way you'd say them: `Review PR #1771 !h tomorrow at 4pm @work`
- Unfinished tasks wait in Left over instead of piling onto today
- Reminders that ring even when Daykeep is closed, with Done and Snooze
- ⌘K to go anywhere, run any command or move many tasks at once
- Templates, a timer, and a guided weekly review
- A card per label each day, so work and home stay apart
- Repeating tasks, a week page, a standup card, focus and weekly review
- Today's tasks in the menu bar, and quick add from any app with ⌥⇧Space
- A light theme, six dark ones, and 12 card colours
- ⌘Z undoes anything
- Optional AI with your own key, from Claude, OpenAI, Gemini, Groq and others: turn notes into tasks, break a task into steps, rewrite your standup

Native Swift, about 4 MB, with no third-party code. Your data stays on your Mac, and Daykeep doesn't use the network unless you turn on AI.

## Install

Needs macOS 14 or later on Apple Silicon.

1. Download the zip from [Releases](https://github.com/abhijeetw035/Daykeep/releases), unzip it and move Daykeep to Applications.
2. Open it. The app isn't notarized, so the first time macOS stops it: go to System Settings → Privacy & Security and choose Open Anyway.
3. Allow notifications when asked, so reminders can ring.

**Coming from version 1?** Quit it first, then replace the app. Your cards, labels, repeats and settings are imported at the first launch, and the old file is kept as `data.v1.json`. The phone board and ntfy are not in version 2; version 1 stays on the [`v1.x`](https://github.com/abhijeetw035/Daykeep/tree/v1.x) branch.

Everything is explained in **Help → Daykeep Help**.

## Typing shortcuts

| Type | Get |
|---|---|
| `!h` `!m` `!l` | High, mid or low priority |
| `tomorrow`, `friday`, `next monday`, `15 dec` | A day |
| `at 5pm`, `11.30 am`, `half past 3`, `noon`, `in 30 min` | A reminder |
| `2pm-3pm` | A reminder at the start, with the range kept in the text |
| `every weekday at 10:25am`, `every 2 weeks`, `last friday of the month` | A repeating task |
| `3 days after done` | Comes back three days after you tick it |
| `/release-day` | Adds a template you saved |
| `@work` | A label with its own card each day, created if it's new |
| `#work` | The same, for a label you already have |
| `waiting on Priya` | Marks the task as blocked |
| `#1771` | A link, once you set the address in Settings |

What Daykeep understood appears under the field as you type.

## AI

Off until you add a key in Settings → AI, where you also choose the model. It works with Claude, OpenAI, Gemini, Groq, OpenRouter, xAI, Mistral or DeepSeek, and with anything else that works like OpenAI's API, including a model on your own Mac. The text of the tasks and notes it works on is sent to the service you chose, along with your labels, their words and today's date. The key is kept in a file only your Mac account can read, never in backups or exports.

## Where things are

| | |
|---|---|
| Data | `~/Library/Application Support/Daykeep/daykeep.sqlite` |
| Backups | `~/Documents/Daykeep Backups`: the last 7 days and 8 weeks, as a database, with readable JSON for each week |

## Build it

Needs Swift 6. The Command Line Tools are enough; Xcode can open `Package.swift` too.

```
scripts/test.sh        # layer check and all tests
scripts/build-app.sh   # dist/Daykeep.app and a zip
scripts/measure.sh     # memory, CPU and launch time on three years of data
```

To try a build without touching your own data, set a separate folder:

```
DAYKEEP_HOME=/tmp/daykeep dist/Daykeep.app/Contents/MacOS/Daykeep
```

The heading font is [Bricolage Grotesque](https://github.com/ateliertriay/bricolage), used under the SIL Open Font Licence (`Resources/Fonts/OFL.txt`).

[Complete guide](docs/FEATURES.md) · [Roadmap](docs/ROADMAP.md) · [How it's built](docs/ARCHITECTURE.md) · [Changes](CHANGELOG.md)
