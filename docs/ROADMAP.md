# Roadmap

What is planned after 2.3.2, in order. Nothing here is built yet. Each release is finished and usable by itself, so the order can change.

| Release | Theme | What it adds |
|---|---|---|
| [2.4](#24-repeats-and-reminders) | Repeats and reminders | More repeat patterns, better snooze |
| [2.5](#25-speed) | Speed | Command palette, templates |
| [2.6](#26-time) | Time | Timer from Focus |
| [2.7](#27-looking-back) | Looking back | Insights, guided weekly review |
| [3.0](#30-widgets) | Widgets | Today and the next reminder on the desktop |

## 2.4: Repeats and reminders

### More repeat patterns

| Type | Repeats |
|---|---|
| `every 2 weeks`, `every other friday`, `every 3 days` | At an interval, counted from the first day |
| `last friday of the month`, `first monday of the month` | On a weekday's position in the month |
| `water plants 3 days after done` | A number of days after you finish it |

- The Repeat menu and the Repeating page offer the same choices as typing.
- "After done" makes the next task when the last one is ticked, so there is never more than one open. Unticking takes the next one back.
- An unfinished "after done" task goes to the Backlog, unlike other repeats, because no new one is coming to replace it.

*Needs:* new cases in `Rule.Frequency`, `RuleEngine` and `RepeatRule`. Reminders for "after done" can only be queued once the task exists.

### Better snooze

- Notification buttons: Done, 10 minutes, 1 hour, tomorrow morning. "Tomorrow morning" uses the time of your morning summary.
- **Ring again** (off by default): if you ignore a reminder, it rings again after 10 minutes, up to 3 times. Pressing any button, or finishing the task, stops it.

*Needs:* the extra rings must be queued ahead, so they work while Daykeep is closed. Daykeep queues at most 50 notifications, so only the nearest reminders get extra rings.

## 2.5: Speed

### Command palette (⌘K)

- Jump to any page, label, card or task.
- Run any action in the menus, by name.
- Commands on many tasks: `move all @work to friday`, `move backlog to tomorrow`, `archive done`.
- It shows how many tasks a command will change before you press Return, and one ⌘Z undoes all of it.

*Needs:* the existing search and typing parser, plus a small command parser.

### Templates

- Type `/release` in any add field to insert a saved checklist.
- Make one from any card with **Save as Template**, or in Settings → Templates.
- Lines can use the usual shortcuts, such as `!h` and `tomorrow at 10am`, worked out on the day you insert it.
- Inserting is one undo step. Backups and exports include templates.

*Needs:* a new table. A list of templates appears as soon as you type `/`.

## 2.6: Time

### Timer from Focus

- Start a timer on a task from Focus, its ⋯ menu or the command palette. One runs at a time.
- The menu bar item shows the running time. Finishing the task stops the timer.
- The standup and weekly summary can say "about 2h on #1771", rounded to a quarter of an hour. You can turn this off.
- Time is editable, for when you forget to stop it. After the Mac sleeps, Daykeep asks whether to keep that time.

*Needs:* a new table of start and end times. The menu bar text should change once a minute, to stay within the CPU budget.

## 2.7: Looking back

### Insights in Summaries

- Which labels slip most: the share of tasks finished after the day they were first planned for.
- Average wait: days from that first planned day to done.
- Best days: which weekdays you finish the most on.
- Time by label, if you use the timer.
- Nothing is shown until there is enough data to mean something, about four weeks and 20 finished tasks.

*Needs:* no new data. The first planned day and the finish time are already saved, so it works on your existing history. Cards you delete no longer count.

### Guided weekly review

1. Go through the Backlog one task at a time: **today**, **next week** or **drop**, each with a single key.
2. See the week's summary and insights.
3. Plan next week on the Week page.

- Offered on Friday or Sunday, at a time you choose, or started whenever you like.
- You can stop halfway and continue later. Every choice can be undone.

*Needs:* only existing pieces. It comes after Insights so that step 2 can show them.

## 3.0: Widgets

- Today's open tasks and the next reminder, on the desktop or in Notification Center.
- Tick tasks off in the widget without opening Daykeep.
- Small, medium and large sizes, and a label to show if you want only work or only home.

**To find out first**, because the answers decide whether this is possible as planned:

- Widgets run as a separate, sandboxed part of the app. They need a shared place for the data, which normally depends on an Apple developer team.
- Daykeep is not signed with a paid certificate, so macOS may not load its widget.
- The build uses only Apple's command line tools today. Widgets may need Xcode.

A small test comes before any design. If it fails, widgets wait until the app is signed with a developer account, which would also remove the warning on first launch.

## For every release

- Everything can be undone, works without AI, and stays within the memory, CPU and launch budgets.
- Data from older versions is upgraded by itself. An older Daykeep can't open upgraded data, so each release backs up before upgrading.
- [FEATURES.md](FEATURES.md), Help and the changelog are updated with it.

## Later, not decided

Sync between Macs, Shortcuts and Siri actions, a calendar view, an iPhone app.
