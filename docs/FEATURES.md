# Daykeep: complete guide

This describes version 4.0.0, which isn't released yet.

**Contents:** [What it is](#what-it-is) · [Install](#install) · [The window](#the-window) · [Adding tasks](#adding-tasks) · [Priorities](#priorities) · [Cards](#cards) · [Left over](#left-over) · [Labels](#labels) · [Reminders and repeats](#reminders-and-repeating-tasks) · [Week](#week) · [Focus, Standup, Review](#focus-standup-and-review) · [Commands, templates, timer](#commands-templates-and-timer) · [Search, Archive, Trash](#search-archive-and-trash) · [Menu bar and quick add](#menu-bar-and-quick-add) · [AI](#ai-optional) · [Settings](#settings) · [Data and backups](#data-backups-and-privacy) · [Shortcuts](#keyboard-shortcuts) · [Troubleshooting](#troubleshooting) · [Limits](#known-limits) · [How it's built](#how-its-built)

## What it is

Daykeep is a daily task board for the Mac. Each day has a card. You type tasks in plain words, and Daykeep works out the day, time, priority and label.

- **Calm by default.** Today is yellow, other cards are white, and a small dot marks what is urgent. You can colour any card. In dark, most colours show as a border and title.
- **Nothing piles up on today.** Unfinished tasks stay on their own day and are gathered in Left over.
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
| Sidebar | Board, Week, Scheduled, Review, your labels, Archive, Trash |
| Bottom of the sidebar | Light or dark, Help, Settings |
| Above the Board | The add field, Search, Focus, More (show or hide Standup, copy it), New card, and AI when it is on. The timer shows here while it runs |
| Mac menu bar | Every command, including Settings (⌘,) and Help; the Daykeep icon opens today's tasks |

On the **Board**, the left column is for days: today, tomorrow, then later days that have tasks, one card each. Pinned cards, Left over, Standup and notes fill the other columns. Finished tasks from past days are one line at the bottom, such as “Earlier: 5 done”; click it to see them by day. In a narrow window the sidebar shrinks to icons and the less used buttons move behind **More**. The button at the top of the sidebar, or ⌃⌘S, hides it.

## Adding tasks

Type in the field on the board and press Return. The line under the field shows what Daykeep understood before you save. You can also add tasks inside a card, on a day in the Week page, on a label's page, or from any app with quick add.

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
| `every 2 weeks`, `every 3 days`, `every other friday`, `every 2 weeks on mon and wed` | A repeating task, counted from the first day |
| `last friday of the month`, `first monday of the month` | A repeating task |
| `3 days after done`, `a week after done` | Comes back that long after you tick it |
| `/release-day` | Adds a template you saved |
| `@home` | A label, created if it's new |
| `#home` | The same, but only for a label you already have |
| `waiting on Sam`, `blocked by`, `depends on` | Marks the task as blocked; the words stay |

### Times without am or pm

- For today, `at 8` means the next 8 o'clock.
- For other days, 8 to 11 means morning and anything else means afternoon or evening.
- Words help: "breakfast" and "morning" mean am; "dinner", "evening", "night" and "party" mean pm.
- If the time has already passed today and you gave no day, the reminder is set for tomorrow.

## Priorities

There are three: **high** (a red dot), **mid** (no dot) and **low** (a blue ring).

1. **You choose:** type `!h`, or use the task's menu, or click the dot in an open card. Daykeep never changes a priority you chose.
2. **Words decide:** "urgent", "bug" or "deadline" mean high; "docs", "refactor" or "someday" mean low. Anything else is mid. You can edit both lists.
3. **Waiting raises it:** an unfinished task becomes at least mid after 2 days, and high after 4.

You can turn off steps 2 and 3 in Settings → Automation.

## Cards

Click a card to open it over the board. Changes save by themselves. Esc, **Close** or a click outside closes it.

**In an open card**

- Return starts the next task. Tab makes a task a step of the one above, and ⇧Tab makes it a task again.
- Along the bottom: one of 12 colours or automatic, labels, archive, delete.
- Notes can be given a day with **No date**.

**For each task,** point at it for move to tomorrow, add a reminder, and **More**. Right-clicking gives the same menu:

- Edit, priority, reminder, repeat, label
- Move to today, tomorrow, next week, any day, another card or a new card
- Start or stop the timer, correct the time
- Mark as blocked
- Add a step, make it a step or a task, break into steps (with AI)
- **Info**: when it was finished and added, and the day it was first planned for
- Delete

**Also useful**

- Today lists high priority first. Finished tasks fold away under "2 done"; click it to see them.
- Point at a card for **Colour**, or right-click it for pin, labels, archive and delete.
- With the keyboard: Tab to a card, ↑ and ↓ between its tasks, Space to tick, Delete to remove, Return to open. Turn on **Keyboard navigation** in System Settings → Keyboard first.
- Drag cards to rearrange them. Drop a task on a card, a day or a label to move it.
- ⇧⌘N makes a card without a date, for notes and lists.
- **Colour cards by priority** in Settings → General gives cards the colour of their most important open task.
- ⌘Z undoes your last actions, up to 100, until you quit. ⇧⌘Z brings them back. Settings are not part of undo.

## Left over

This card lists unfinished tasks from past days, oldest first, with how long each has waited.

- Tick a task to finish it on its original day.
- Point at a task for the arrow, which moves it to today, or **More** for another day.
- **Move to today** moves everything. Nothing moves unless you ask.
- Tasks from repeats don't go here. A missed one is just missed.

If tasks haven't been touched for a week, the card says so. **Go through them** offers today, next week, keep or delete for each. **Not now** hides the message for a week.

## Labels

Create one by typing `@name`, with **New label** in the sidebar, or in Settings → Labels. Click a label in the sidebar to see everything that has it.

| Option | What it does |
|---|---|
| Colour | The label's colour everywhere |
| Its own card each day (off at first) | The label gets a separate card per day. Without it, a day is one card and the label shows under the task |
| Words | Tasks containing one of these words get the label by themselves |
| Counts as work | Whether its tasks appear in your standup |

A label you type always beats a word match. Deleting a label removes it from its tasks and joins cards of its own to the day's card; undo restores it.

## Reminders and repeating tasks

Reminders are handed to macOS in advance, so they ring even when Daykeep is closed.

- Each has four buttons: **Done**, **In 10 minutes**, **In 1 hour** and **Tomorrow morning** (the time of your morning summary).
- **Ring again** (off by default) repeats one you ignore after 10, 20 and 30 minutes. Clicking it or changing the task stops it.
- Choose the Mac's sound, one of four others, or none.
- The **Scheduled** page lists reminders on the left and repeating tasks on the right, whatever comes next first. Point at one to snooze it (10 minutes, 1 hour, this evening, tomorrow or any time) or edit it. Edits save as you make them.
- If your Mac was off, Daykeep lists what you missed the next time it opens.
- Moving a task to another day moves its reminder too.

**Daily summaries**, weekdays by default, with times and days you can change:

- **Morning, 9:30:** how much is planned, what is left over and what comes first.
- **Evening, 18:30:** what is done and what is left, with a button to move the rest to tomorrow.

### Late tasks

When a task's time today has passed, it gets a **Late** tag and three buttons: **Done**, **Snooze** (in 1 hour, this evening, tomorrow) and **Skip today**, which leaves a repeat's next dates alone. A task that doesn't repeat has **Move to tomorrow** instead.

### Repeating tasks

A task can repeat every day, every weekday, on chosen days, every few days or weeks, once a month by date or by weekday, or some days after it's done. Type it, or use **Repeat** in a task's menu.

- The task is added on each day it's due, with its time, priority and labels.
- Edit or stop them on the **Scheduled** page. Stopping keeps tasks already made.
- One that comes back after it's done has only one open at a time. Unfinished, it waits in Left over. Unticking takes the next one back, and deleting skips to it.
- A task set for the 31st uses the last day of shorter months.
- If you add the same task by hand on 3 different days, Daykeep may offer to repeat it.

## Week

Seven equal days, always opening on the current week, with Left over as the eighth card.

- The top shows how many tasks are done, how many of each priority, and highlights: up to three high priority tasks you finished.
- Drag tasks between days, or press **+ Add** in a day.
- Repeating tasks that are coming up are shown on their days.
- Past days show what you finished. What you didn't is under Left over, with **Do today**.
- ⌘← and ⌘→ change the week, and **This week** brings you back.

## Focus, Standup and Review

- **Focus (⇧⌘F)** suggests three tasks to do now and says why. It weighs priority first, then how long a task has waited and whether a reminder is due within 2 hours. Blocked tasks are left out.
- **Standup** is a card on the Board: what you finished since the last working day, what's next, and blockers. Monday covers Friday and the weekend. Once today's standup time has passed, it is about the next one and Done starts with today. It follows your tasks until you edit it: click the text, and it saves by itself. Your version stays until the end of the day. ⇧⌘C copies it. Only work labels and tasks without a label are included. New labels such as home, others or misc don't count as work. **Leave out of Standup** in a task's menu keeps out one task, or a repeat for good. **Hide Standup** under More above the Board hides the card.
- **Review** shows a week: tasks done, left over, highlights and the busiest priority, counted from your tasks each time. Copy it as text, or open an older week from the list below.
- **Weekly review** goes through what's left over: **T** today, **N** next week, **D** drop, **S** skip. Then it shows your week and opens the next one to plan. Stop anywhere; what you decided is done. It can be offered on a day and time you choose.
- **Insights** in Review cover the last 12 weeks: which labels finish late, the average wait, your best days, and time by label. They need about four weeks and 20 finished tasks.

## Commands, templates and timer

- **Command palette (⌘K):** type a page, label, card, task or command. It also changes many tasks at once: `move left over to tomorrow`, `move all @work to friday`, `move today to monday`, `finish today`, `archive done`. It says how many tasks first, and one ⌘Z undoes it all. Repeating tasks stay on their day.
- **Templates:** saved lists. Make one in Settings → Templates, or right-click a card and choose **Save as template**. Type / in any add field to use it. Lines take the usual shortcuts, and a line that starts with a space is a step.
- **Timer (⇧⌘T):** start it from Focus or a task's menu. One runs at a time, and the menu bar shows how long. Ticking the task or quitting stops it. After your Mac sleeps, Daykeep asks whether to count that time. **Edit time** in the task's menu corrects it. Standup and Review round to a quarter of an hour, and you can turn that off.

## Search, Archive and Trash

- **Search (⌘F)** looks through titles, notes and tasks, including archived cards, and marks the words it found.
- **Archive:** finished cards move here after 3 days. You can choose 1, 3, 7 or 14 days, or never. Pinned cards and cards with waiting tasks stay. Archived days are kept forever, unless you choose a time at the top of the page; then they move to Trash.
- **Trash:** deleted cards can be restored for 30 days, then they are removed for good. Each says how many days it has left. At the top of the page you can choose 1, 7, 30 or 90 days, or never. A single deleted task doesn't go to Trash; use ⌘Z.

## Menu bar and quick add

- The menu bar icon shows how many tasks are open today, and so does the Dock icon.
- **Click it** for today's tasks: tick them, add one with the usual typing shortcuts, or click a name to open its card. Esc closes the panel.
- **Right-click it** for the menu: how many are left over, the next three reminders, the timer, quick add and Quit.
- **⌥⇧Space** opens a small add field over any app. Press Return to save or Esc to close. All the typing shortcuts work there. You can change the keys or turn it off.
- Closing the window leaves Daykeep in the menu bar. ⌘Q quits it.

## AI (optional)

AI is off until you add your own key in Settings → AI. It can be from Claude, OpenAI, Gemini, Groq, OpenRouter, xAI, Mistral or DeepSeek, or from any other service that works like OpenAI's, including a model on your own Mac. Daykeep recognises most keys, starts with a small, quick model, and lets you choose another. Everything else works without it.

| Feature | What it does |
|---|---|
| Find the day or time | When you add a task and the parser found none |
| Choose a label | When you add a task without one. Work never goes under a personal label. If you have labels but none for work, it makes a **Work** label, once |
| AI panel (⇧⌘A) | A chat at the right of the window. Say what you want in plain words, such as `move my work tasks to monday`. It lists the changes, you untick what you don't want, and nothing happens until you agree. It can also plan your day and write your standup |
| Improve the wording (off at first) | Corrects spelling and makes a new task clearer. Numbers, links, issues and @names always stay |
| Brain dump (⇧⌘D) | In the panel: turns messy notes into tasks. You choose which to add and can change their names |
| Break into steps | Adds 2 to 7 steps under a task |
| Make it natural | Rewrites your standup the way you'd say it |

Finding the day, choosing a label and improving the wording are switches in Settings → AI. Each time, Daykeep tells you what changed, and ⌘Z takes it back.

**What is sent to the service you chose:** the text being worked on, your label names with their words, and today's date. A question in the AI panel also sends your open tasks and that chat. Opening the panel sends nothing. Your key is kept in a file only your Mac account can read, never in backups or exports. If it is slow, busy or gives a bad answer, nothing changes.

## Settings

Open with ⌘, or from the bottom of the sidebar.

| Tab | Options |
|---|---|
| General | Light, dark or the same as your Mac; one of six dark themes (Night, Pitch black, Graphite, Ocean, Plum, Forest); first day of the week; open at login; the Standup card and its time; say how long things took; colour cards by priority |
| Notifications | Reminders on or off; sound; ring again; morning and evening summaries, their times and days; when to offer the weekly review |
| Templates | Create, edit and delete templates |
| Labels | Create, edit and delete labels |
| Automation | Priority from words, and the words; raise waiting tasks; when to archive; when to delete old archived cards (off by default) |
| AI | Service, key, model, and what AI may do when you add a task |
| Shortcuts | Change or remove any shortcut; quick add on or off |
| Data | Back up now, show or restore backups, import, export, spreadsheet, import version 1 again |
| About | Version, help, what's new, source code, font licence |

## Data, backups and privacy

| What | Where |
|---|---|
| Your data | `~/Library/Application Support/Daykeep/daykeep.sqlite` |
| Backups | `~/Documents/Daykeep Backups` |
| AI key | `~/Library/Application Support/Daykeep/ai-key`, readable only by you |

- There is a backup for each of the last 7 days and the last 8 weeks, updated each day and when you quit.
- **Restore a backup** in Settings → Data puts everything back as it was. ⌘Z undoes it, and what you had is saved in the Backups folder first.
- If the data file can't be read, Daykeep tells you and leaves it alone. You choose: try again, or go on with the latest backup. The old file is kept either way, with the date in its name.
- **Export as Spreadsheet** saves every task as a row, for Numbers, Excel or Google Sheets.
- **Export** saves everything as a JSON file. **Import** adds what is missing and never replaces what you have.
- To move to another Mac, export here and import there.
- There are no accounts, tracking or ads.

## Keyboard shortcuts

| Keys | Action |
|---|---|
| ⌥⇧Space | Quick add from any app |
| ⌘K | Command palette |
| ⌘N | New task |
| ⇧⌘N | New card |
| ⌘F | Search |
| ⇧⌘F | Focus |
| ⇧⌘T | Start or stop the timer |
| ⇧⌘A | Ask AI, when AI is on |
| ⇧⌘D | Brain dump, when AI is on |
| ⇧⌘C | Copy the standup |
| ⌘1 to ⌘5 | Board, Week, Scheduled, Review, Archive |
| ⌘← ⌘→ | Previous and next week |
| ⌘Z ⇧⌘Z | Undo and redo |
| ⌃⌘S | Hide or show the sidebar |
| ⌘, | Settings |
| ⌘? | Help |
| ⌘Q | Quit |

All but ⌘Z, ⌘,, ⌘? and ⌘Q can be changed in Settings → Shortcuts.

## Troubleshooting

| Problem | What to do |
|---|---|
| macOS won't open the app | System Settings → Privacy & Security → Open Anyway |
| Reminders make no sound or banner | Check that a Focus such as Do Not Disturb isn't on |
| A task disappeared | It may be on another day's card or in Left over. Search for it, or press ⌘Z |
| AI is off after updating to 3.1 | Paste your key once more in Settings → AI. It has a new place, so macOS no longer asks for a password |
| Quick add doesn't open | Another app may use the same keys. Change them in Settings → Shortcuts |

## Known limits

- Only for Apple Silicon Macs. There is no phone app, and no sync between Macs.
- The app isn't notarized by Apple, so the first launch needs an extra step.
- No widgets: macOS didn't run them without a paid developer certificate.
- With the window closed it still uses about 54 MB of memory; the goal was 30 MB.
- AI has been tested against a stand-in for each service, not with real keys.

## How it's built

Daykeep is written in Swift 6 with SwiftUI and AppKit, and stores data in SQLite. It has three layers:

| Layer | Job |
|---|---|
| `Daykeep` | Windows, menus, menu bar item, quick add |
| `DaykeepServices` | Storage, reminders, backups, import, AI |
| `DaykeepDomain` | The rules: typing, priorities, repeats, left over, reports |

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
| 2.0 | Rewritten as a native Mac app, with unfinished tasks kept on their day |
| 2.1 | A card per label each day |
| 2.2 | Optional AI |
| 2.3 | New week page, dark theme and Help |
| 2.4 | New design for every screen |
| 3.0 | Command palette, templates, timer, weekly review, more repeats, restore |
| 3.1 | New dark theme, animations, menu bar panel, Settings and icon |
| 3.2 | Six dark themes |
