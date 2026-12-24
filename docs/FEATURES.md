# Daykeep: complete guide

This describes version 2.3.2. Items marked **(2.3.2)** are not in 2.3.1.

**Contents:** [What it is](#what-it-is) · [Install](#install) · [The window](#the-window) · [Adding tasks](#adding-tasks) · [Priorities](#priorities) · [Cards](#cards) · [The Backlog](#the-backlog) · [Labels](#labels) · [Reminders](#reminders-and-notifications) · [Repeating tasks](#repeating-tasks) · [Week](#week) · [Focus, Standup, Summaries](#focus-standup-and-summaries) · [Search, Archive, Trash](#search-archive-and-trash) · [Menu bar and quick add](#menu-bar-and-quick-add) · [AI](#ai-optional) · [Settings](#settings) · [Data and backups](#data-backups-and-privacy) · [Shortcuts](#keyboard-shortcuts) · [Troubleshooting](#troubleshooting) · [Limits](#known-limits) · [How it's built](#how-its-built)

## What it is

Daykeep is a daily task board for the Mac. Each day has a card. You type tasks in plain words, and Daykeep works out the day, time, priority and label.

- **Colour shows urgency.** A card takes the colour of its most important open task and turns plain when everything is done.
- **Nothing piles up on today.** Unfinished tasks stay on their own day and are gathered in a Backlog.
- **It's private.** Everything is stored on your Mac. The app uses the network only if you turn on AI.
- **It's small.** A native Swift app, a download of a few MB, with no third-party code.

## Install

Needs macOS 14 or later on an Apple Silicon Mac.

1. On the [Releases](https://github.com/abhijeetw035/Daykeep/releases) page, download `Daykeep-<version>.zip`. "Source code (zip)" is not the app.
2. Unzip it and drag `Daykeep.app` to Applications. Quit any older copy first.
3. Open it. macOS stops it the first time because it isn't notarized. Click **Done**, then choose **Open Anyway** in System Settings → Privacy & Security.
4. Allow notifications, so reminders can ring.

**From version 1:** your cards, labels, repeats and settings are imported the first time version 2 opens. The old file is kept as `data.v1.json`.

## The window

| Place | What is there |
|---|---|
| Sidebar | Board, Week, Reminders, Repeating, Summaries, your labels, Archive, Trash |
| Bottom of the sidebar **(2.3.2)** | Theme, Help, Settings |
| Toolbar | Focus, Standup, Search, and Brain Dump when AI is on |
| Mac menu bar | Every command, including Settings (⌘,) and Help |

The **Board** shows, from top to bottom: the add field, any suggestions, pinned cards, today, the Backlog, other cards such as notes and recently finished days, and upcoming days.

## Adding tasks

Type in the field on the board and press Return. Small tags under the field show what Daykeep understood before you save. You can also add tasks inside a card, on a day in the Week page, on a label's page, or from any app with quick add.

Example: `Review PR #1771 !h tomorrow at 4pm @work` makes a high-priority task on tomorrow's work card, with a reminder at 4pm.

### What you can type

| Type | Result |
|---|---|
| `!h` `!m` `!l` (or `!high` `!mid` `!low`) | Priority |
| `today`, `tonight`, `tomorrow`, `day after tomorrow` | A day; `tonight` also sets 8pm |
| `friday`, `on fri`, `next monday`, `next week` | A day |
| `15 dec`, `dec 15`, `15 dec 2027` | A date |
| `in 3 days`, `in 2 weeks` | A day |
| `4pm`, `11.30 am`, `17:30`, `noon`, `midnight` | A reminder |
| `half past 3`, `quarter to 5` | A reminder |
| `in 30 min`, `in 2 hours`, `in half an hour` | A reminder counted from now |
| `2pm-3pm` | A reminder at 2pm; the range stays in the text |
| `every day`, `every weekday`, `every mon and wed` | A repeating task |
| `weekly`, `monthly`, `every month on the 5th` | A repeating task |
| `@home` | A label, created if it's new |
| `waiting on Sam`, `blocked by`, `depends on` | Marks the task as a blocker; the words stay |

### Times without am or pm

- For today, `at 8` means the next 8 o'clock.
- For other days, 8 to 11 means morning and anything else means afternoon or evening.
- Words help: "breakfast" and "morning" mean am; "dinner", "evening", "night" and "party" mean pm.
- If the time has already passed today and you gave no day, the reminder is set for tomorrow.

## Priorities

There are three: **high** (red), **mid** (yellow) and **low** (blue).

1. **You choose:** type `!h`, or click the coloured dot in an open card. Daykeep never changes a priority you chose.
2. **Words decide:** "urgent", "bug" or "deadline" mean high; "docs", "refactor" or "someday" mean low. Anything else is mid. You can edit both lists.
3. **Waiting raises it:** an unfinished task becomes at least mid after 2 days, and high after 4.

You can turn off steps 2 and 3 in Settings → Automation.

## Cards

Click a card to open it. Changes save by themselves.

**For the whole card:** title, note, pin, one of 12 colours or automatic, labels, archive, delete.

**For each task:** tick it off, edit its text, click the dot to change priority, or drag to reorder. The **⋯** menu has:

- Mark as blocker
- Add or change a reminder
- Repeat
- Move to today, tomorrow or any date
- Move to another label's card
- Labels
- Break into steps (with AI)
- Delete

**Also useful:**

- Point at a card, or right-click it, for pin, archive and delete.
- Drag cards on the board to rearrange them.
- ⇧⌘N makes a card without a date, for notes and lists.
- An issue number such as `#1771` can become a link: set the address in Settings → General.
- ⌘Z undoes your last actions, up to 100, until you quit. ⇧⌘Z brings them back. Settings are not part of undo.

## The Backlog

The Backlog lists unfinished tasks from past days, newest day first, with how long each has waited.

- Tick a task to finish it on its original day.
- Point at a task for **Today**, or use **⋯** for tomorrow, next week or another date.
- **Move all to today** moves everything. Nothing moves unless you ask.
- Tasks from repeats don't go here. A missed one is just missed.

If a task hasn't been touched for a week, the board asks about it: do it today, keep it, or delete it. **Later** hides the question for 3 days.

## Labels

Create one by typing `@name`, with **New Label…** in the sidebar, or in Settings → Labels. Click a label in the sidebar to see everything that has it.

| Option | What it does |
|---|---|
| Colour | The label's colour everywhere |
| Own card each day | The label gets a separate card per day, so work and home stay apart |
| Words | Tasks containing one of these words go to that card by themselves |
| Counts as work | Whether its tasks appear in your standup |

A label you type always beats a word match. Tasks with neither go on the day's General card. Deleting a label removes it from its tasks and joins its cards to General; undo restores it.

## Reminders and notifications

Reminders are handed to macOS in advance, so they ring even when Daykeep is closed.

- Each has two buttons: **Done** and **Snooze 10 min**.
- The **Reminders** page lists them by day.
- If your Mac was off, Daykeep lists what you missed the next time it opens.
- Moving a task to another day moves its reminder too.

**Daily summaries**, weekdays by default, with times and days you can change:

- **Morning, 9:30:** how much is planned, what is in the Backlog and what comes first.
- **Evening, 18:30:** what is done and what is left, with a button to move the rest to tomorrow.

## Repeating tasks

A task can repeat every day, every weekday, on chosen days, or once a month. Type it, or use **⋯ → Repeat** on a task.

- The task is added on each day it's due, with its time, priority and labels.
- The **Repeating** page is where you edit or stop them. Stopping keeps tasks already made.
- A task set for the 31st uses the last day of shorter months.
- If you add the same task by hand on 3 different days, Daykeep may offer to repeat it.

## Week

Seven days side by side, always opening on the current week.

- The strip on top shows tasks done and open, a bar of finished work by priority, and highlights.
- Drag tasks between days, or type in a day to add one.
- Repeating tasks that are coming up appear in grey.
- ⌘← and ⌘→ change the week.
- Weekends are a little narrower when there is room. You can turn this off.

## Focus, Standup and Summaries

- **Focus** suggests three tasks to do now. It weighs priority first, then how long a task has waited and whether a reminder is due within 2 hours. Blocked tasks are left out.
- **Standup** writes your notes: what you finished since the last working day, today's plan, and blockers. Monday covers Friday and the weekend. Edit the text, then copy it. Only work labels and tasks without a label are included.
- **Summaries** has one page per finished week: tasks done, still open, busiest priority and highlights. It is written after the week ends, if you finished something in it.

## Search, Archive and Trash

- **Search (⌘F)** looks through titles, notes and tasks, including archived cards.
- **Archive:** finished cards move here after 3 days. You can choose 1, 3, 7 or 14 days, or never. Pinned cards and cards with waiting tasks stay.
- **Trash:** deleted cards can be restored for 7 days, then they are removed for good. A single deleted task doesn't go to Trash; use ⌘Z.

## Menu bar and quick add

- The menu bar item shows how many tasks are open today. Click it for the Backlog count, the next three reminders and quick add. The Dock icon shows the same number.
- **⌥⇧Space** opens a small add field over any app. Press Return to save or Esc to close. All the typing shortcuts work there. You can change the keys or turn it off.
- Closing the window leaves Daykeep in the menu bar. ⌘Q quits it.

## AI (optional)

AI is off until you add your own [Groq](https://console.groq.com/keys) key in Settings → AI and choose a model. Everything else works without it.

| Feature | What it does |
|---|---|
| Fill the gaps | Finds a day or time the parser missed, and can choose a label. It tells you what it set, and ⌘Z takes it back |
| Brain Dump | Turns messy notes into tasks. You choose which to add |
| Break Into Steps | Adds 2 to 7 steps under a task |
| Make It Natural | Rewrites your standup the way you'd say it |

**What is sent to Groq:** the text being worked on, your label names with their words, and today's date. Your key is kept in the macOS keychain, never in backups or exports. If Groq is slow, busy or gives a bad answer, nothing changes.

## Settings

Open with ⌘, or from the bottom of the sidebar **(2.3.2)**.

| Tab | Options |
|---|---|
| General | System, light or dark theme; first day of the week; narrow weekends; open at login; issue link |
| Notifications | Reminders on or off; morning and evening summaries, their times and days |
| Labels | Create, edit and delete labels |
| Automation | Priority from words, and the words; raise waiting tasks; when to archive; when to delete old archived cards (off by default) |
| AI | Groq key, model, and what AI may do when you add a task |
| Shortcuts | Quick add on or off, and its keys |
| Data | Back up now, show backups, import, export, import version 1 again |
| About | Version, help, what's new, source code |

## Data, backups and privacy

| What | Where |
|---|---|
| Your data | `~/Library/Application Support/Daykeep/daykeep.sqlite` |
| Backups | `~/Documents/Daykeep Backups` |
| Groq key | macOS keychain |

- There is one backup per week, updated each day and when you quit. The last 8 weeks are kept.
- If the data file is damaged, Daykeep restores the latest backup by itself and keeps the damaged file.
- **Export** saves everything as a JSON file. **Import** adds what is missing and never replaces what you have.
- To move to another Mac, export here and import there.
- There are no accounts, tracking or ads.

## Keyboard shortcuts

| Keys | Action |
|---|---|
| ⌥⇧Space | Quick add from any app |
| ⌘N | New task |
| ⇧⌘N | New card |
| ⌘F | Search |
| ⌘1 to ⌘6 | Board, Week, Reminders, Repeating, Summaries, Archive |
| ⌘← ⌘→ | Previous and next week |
| ⌘Z ⇧⌘Z | Undo and redo |
| ⌘, | Settings |
| ⌘? | Help |
| ⌘Q | Quit |

## Troubleshooting

| Problem | What to do |
|---|---|
| macOS won't open the app | System Settings → Privacy & Security → Open Anyway |
| It says notifications are off, but you turned them on | In 2.3.1, quit with ⌘Q and reopen. Fixed in 2.3.2 |
| Reminders make no sound or banner | Check that a Focus such as Do Not Disturb isn't on |
| New Label opens several times | In 2.3.1, press Cancel each time. Fixed in 2.3.2 |
| A task disappeared | It may be on another day's card or in the Backlog. Search for it, or press ⌘Z |
| Quick add doesn't open | Another app may use the same keys. Change them in Settings → Shortcuts |

## Known limits

- Only for Apple Silicon Macs. There is no phone app, and no sync between Macs.
- The app isn't notarized by Apple, so the first launch needs an extra step.
- With the window closed it still uses about 54 MB of memory; the goal was 30 MB.
- AI has been tested against a stand-in server, not yet with a real Groq key.

## How it's built

Daykeep is written in Swift 6 with SwiftUI and AppKit, and stores data in SQLite. It has three layers:

| Layer | Job |
|---|---|
| `Daykeep` | Windows, menus, menu bar item, quick add |
| `DaykeepServices` | Storage, reminders, backups, import, AI |
| `DaykeepDomain` | The rules: typing, priorities, repeats, backlog, reports |

Building it needs only the Swift tools:

```
scripts/test.sh        # all tests
scripts/build-app.sh   # dist/Daykeep.app and a zip
scripts/measure.sh     # memory, CPU and launch time
```

More detail: [ARCHITECTURE.md](ARCHITECTURE.md) · [CHANGELOG.md](../CHANGELOG.md)

### Versions

| Version | Main change |
|---|---|
| 1.0 | First version, built with Electron |
| 2.0 | Rewritten as a native Mac app, with the Backlog |
| 2.1 | A card per label each day |
| 2.2 | Optional AI |
| 2.3 | New week page, dark theme and Help |
