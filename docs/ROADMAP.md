# Roadmap

| Release | What it is |
|---|---|
| 2.4 | The redesign, with four bug fixes. **Released.** See the [changelog](../CHANGELOG.md) |
| 3.0 | All the features below, and fixes for anything found in 2.4 |

## 3.0

Nothing here is built yet.

### Repeats and reminders

| Type | Repeats |
|---|---|
| `every 2 weeks`, `every other friday`, `every 3 days` | At an interval, counted from the first day |
| `last friday of the month`, `first monday of the month` | On a weekday's position in the month |
| `water plants 3 days after done` | A number of days after you finish it |

- "After done" makes the next task when the last one is ticked, so there is never more than one open. If unfinished, it goes to Left over, unlike other repeats, because no new one is coming.
- Notification buttons: Done, 10 minutes, 1 hour, tomorrow morning.
- **Ring again** (off by default): an ignored reminder rings again after 10 minutes, up to 3 times. The extra rings are queued ahead, so they work while Daykeep is closed.
- A choice of sounds.

### Speed

- **Command palette (⌘K):** jump to any page, card or task, run any menu command by name, and change many tasks at once, such as `move all @work to friday`. It says how many tasks will change first, and one ⌘Z undoes it.
- **Templates:** save a card as a template and insert it by typing `/release`. Dates in it are worked out on the day you insert it.
- **Change any shortcut** in Settings.

### Time

- Start a timer on a task from Focus. The menu bar shows the running time.
- Standup and Review can say "about 2h". You can edit the time or turn this off.

### Looking back

- **Insights** in Review: which labels slip most, the average wait, your best days, and time by label. Shown once there are about four weeks of data.
- **Guided weekly review:** go through Left over with one key per task, see the week, then plan the next one.

### Data

- Restore from a backup inside the app, daily backups, and export as a spreadsheet.

### AI

- A clearer message when a Groq key isn't valid: "This key isn't valid. Copy it again from console.groq.com/keys and paste it here."

### Widgets, if macOS allows them

Today's tasks and the next reminder on the desktop. Daykeep isn't signed with a paid developer account, so macOS may refuse to load a widget. A small test comes first, and if it fails, widgets are left out.

## For every release

- Everything can be undone, works without AI, and stays within the memory, CPU and launch budgets.
- Data from older versions is upgraded by itself, with a backup first.
- [FEATURES.md](FEATURES.md), Help and the changelog are updated with it.

## Not decided

Sync between Macs, Shortcuts and Siri actions, a calendar view, an iPhone app.
