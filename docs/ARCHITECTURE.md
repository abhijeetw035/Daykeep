# How Daykeep is built

A Swift package with three targets. Dependencies point inward only, and the compiler enforces it.

```
Daykeep            SwiftUI views, menus, menu bar item, quick add panel, AppContainer
   ↓
DaykeepServices    DaykeepStore, SQLite storage, reminders, backups, v1 import, global shortcut
   ↓
DaykeepDomain      Models, typing parser, priority, repeats, left over, standup, focus, review
```

`DaykeepDomain` may import `Foundation` only. `scripts/test.sh` fails if it imports anything else.

## What happens when you tick a task

1. The view calls `store.toggle(id)`. Views only talk to `DaykeepStore`.
2. The store adds the action to a queue, so actions run in order and each sees what the last one saved.
3. The action reads the task, changes it through a method such as `complete(at:)`, and returns a list of `Change`s.
4. `SQLiteRepository.apply` saves the list in one transaction and returns the changes that undo it. Those go on the undo stack.
5. The store reloads what is on screen. Only properties that differ are assigned, so SwiftUI redraws only those views.
6. `ReminderService` updates the notifications waiting in macOS.

## Rules worth knowing

- **Tasks stay on their day.** Left over is worked out (`BacklogBuilder`) from open tasks on past days and never stored.
- **A day card exists only while something is on it.** Adding the first task creates it; removing the last deletes it, in the same undo step.
- **Lanes.** A day is one card. A label can ask for a card of its own each day, its lane (`hasLane`). `Router` picks the lane by asking its steps in order: a typed label, then a label's keywords, then the day's card. Before 4.0 every label had one; `oneCardADay` joins those cards once. To add a way of routing, add a `RouteStep`.
- **Repeats** make one task on each day they are due. `lastMade` stops a day getting two. A missed repeat is never left over, except one that comes back after it's done: its next task is made by ticking the last.
- **Review is counted, not stored.** `WeekReview` is worked out from the tasks each time. Saved summaries only say which weeks to list, and stand in when a week's tasks are gone.
- **Nothing polls.** Reminders are queued with macOS (the next 50). Day, clock and time zone changes and waking come from system notifications.
- **Days are `LocalDate`**, not `Date`, so they don't move with the time zone.

- **Templates and times** are JSON values next to the settings (`templates`, `times`), so undo, backups and exports cover them without a new table.
- **`together`** runs several actions as one undo step, for when each has to see what the last one saved. `act` is for everything else.
- **`AppAction`** lists every command once. Menus, the command palette and the shortcut settings all read it.
- **Restoring a backup is an action.** It works out the changes between now and then, so it can be undone.

## AI

`AIProvider` has two methods. `ClaudeProvider` speaks Anthropic's API, and `OpenAIProvider` the one nearly every other service understands. `AIService` lists the services with their addresses and recognises keys. An address you type must be https, or this Mac. `AIAssistant` writes the questions and checks every answer: dates must be within a year, times must exist, labels must be ones you have. `AIController` holds the key, which `KeyFile` keeps in a private file, and is the only thing that knows whether AI is on.

A new task is always saved first. AI then fills gaps as a separate, undoable action, and only if the task hasn't changed in the meantime.

## Storage

SQLite, using the copy in macOS, in `~/Library/Application Support/Daykeep/daykeep.sqlite`. `Schema.steps` holds numbered steps: to change the schema, add a step and never edit a released one. Settings are stored in the same file, so backups include them.

**Opening** (`Opening.swift`): Sunrise plays once, when there is no Daykeep data at all; every other launch is Quick, within 0.3 seconds. Neither delays anything: the page is complete and takes keys from its first frame, and only its opacity and place are animated. Any key or click ends it. A small copy of the theme and the height of Standup are in the app's preferences, because they are needed before the data has been read; the real setting always wins.

At launch `DataStore` checks the file. One that can't be read is left exactly as it is: `DataStore.open` throws `Unreadable`, and the window offers to show it, try again, or go on with the latest backup (`recover`, which keeps the old file next to the new one). If version 1's `data.json` is there and hasn't been imported, it is copied to `data.v1.json` and imported in one transaction.

## Adding things

- **A new phrase for the parser:** write a `ParseRule` and add it to `QuickParser.standard`, with cases in `ParserTests`.
- **A new action:** a method on `DaykeepStore` that calls `act("Name") { … }`. Undo works without more code.

## Colours, motion and help

- `Palette` holds every colour. `PaletteTests` fails if text on any card would drop below WCAG AA.
- `Heading` holds the heading sizes. The font is in `Resources/Fonts`, and the system font takes its place if the file is missing.
- `KeepCard` is the card every page uses, `TaskLine` the task on it, and `TaskMenu` everything you can do with a task.
- `DarkValues` has the ten colours that differ between dark themes. To add a theme, add a case to `AppSettings.DarkTheme` and a set of values; no screen needs to change.
- `Tone` is a colour that follows the theme and the card it is on. In dark, violet and green cards are solid and need lighter text; `CardSurface` tells everything on a card which one it is.
- `Panels` has the parts of popovers, windows and Settings: groups of rows, pop-ups, soft fields and buttons.
- Animate with `.motion(value)`, which does nothing when Reduce Motion is on.
- `Ticking` keeps a ticked task in its place for a moment while the line is drawn. The change is saved on the click; only what is on screen waits.
- `OpenCard` grows out of the card's place, which `CardFrames` remembers.
- `TodayPanel` is the menu bar panel. Its views are made on opening and dropped on closing.
- Help pages are the Markdown files in `Resources/Help`, in file name order. They support headings, bullets, two-column tables and inline styles. A test tries every example on the typing page in the real parser.

## Performance budget

`scripts/measure.sh` checks a built app on three years of data (1,100 cards, 11,000 tasks).

| | Budget | 3.2.0 on an Apple Silicon Mac |
|---|---|---|
| Memory, window open | 60 MB | 60 to 62 MB |
| Idle CPU | 0.5% | 0% |
| Launch to first board | 500 ms | 150 ms (about 560 ms the first time after installing) |
| Download | 10 MB | 4 MB |

Memory is close to the budget, and rows are what cost it: a full board has about a hundred. That is why controls on a task are made only while you point at it, and why checkboxes on the Board are not real buttons.

With the window closed the target was 30 MB and the app uses about 54 MB. The views are released, but macOS keeps the emptied pages with the app. An empty SwiftUI window alone uses about 25 MB.
