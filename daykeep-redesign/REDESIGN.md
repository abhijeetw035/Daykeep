# Daykeep redesign

Restyle the existing Daykeep Mac app to match the four screens in `screens/`.
The feel is Google Keep: soft coloured cards, plain checklists, lots of white space. When unsure, leave things out.

## What is in this folder

- `screens/*.png`: what each screen should look like. These are the target.
- `reference/*.html`: source of the mockups. Read them for exact sizes, colours and behaviour. They are web mockups, so do not copy the HTML into the app, and they do not open properly on their own.

If a picture and this file disagree, follow this file.

## Ground rules

1. Read the codebase first. Keep its language, UI framework and architecture. Do not rewrite the app or wrap a web page.
2. Keep all existing user data and the storage format. If a change needs a migration, stop and ask first.
3. Do not remove working features. If this design has no place for one, list it and ask.
4. Task names and dates in the mockups are sample data. Never hardcode them.
5. Use native controls, the system font for body text, and existing keyboard shortcuts.
6. Mac window controls and the menu bar item stay as they are.

## Colours

| Use | Hex |
| --- | --- |
| Main text, ticked checkbox | `#2A1F3D` |
| Secondary text | `#5F5A6B` |
| Window background | `#FFFFFF` |
| Sidebar background | `#F7F5FA` |
| Selected sidebar item | `#FFDF80` |
| Card yellow (Today) | `#FFEBA6` |
| Card pink (Left over) | `#FBDDD7` |
| Card lavender (Standup, Scheduled) | `#E8E2F4` |
| Card green (Done in Review) | `#D9EEE3` |
| Card blue (extra choice) | `#D8E8F6` |
| Card border | `#2A1F3D` at 16% |
| High priority dot, 8 px | `#C2362B` |
| Label dot | the label's own colour |

If the app supports dark mode today, keep it working and propose dark versions of these colours before applying them.

## Type and shape

- Headings: Bricolage Grotesque SemiBold (Google Fonts, open licence). Page titles 30, card titles 20 to 21.
- Everything else: system font, 15 to 16. Small notes 14.
- Cards: corner radius 12 on Board, Scheduled and Review, 14 on Week. Thin border, no shadow.
- Gap between cards: 16 on Board and Review, 12 on Week.
- Finished tasks: struck through, in secondary text colour.

## Sidebar

About 204 wide. Board, Week, Scheduled, Review, then labels and New label. Archive and Trash sit at the bottom.
Each item has a simple line icon. The selected one is a yellow pill.

| Old | New |
| --- | --- |
| Board | Board |
| Week | Week |
| Reminders and Repeating | Scheduled, one screen |
| Summaries | Review |

## Board

- Top row: one "Add a task…" field, with a search button and a Standup button on the right.
- Enter adds the task. Keep the current shortcuts such as `!h` and `at 4pm`, and show what was understood under the field while typing, for example "High priority" and "Reminder at 4pm".
- Cards in up to three columns, fewer when the window is narrow:
  1. **Today** (yellow): open tasks, high priority first, with the red dot. Finished tasks are tucked behind "1 done"; clicking it shows them.
  2. **Left over** (pink): unfinished tasks from earlier days, each with its age such as "13 days". "Move to today" moves them all. Hide the card when it is empty.
  3. **Past days** (white): one card per day, below Left over, as the current board does.
  4. **Standup** (lavender): Done, Next and Blockers, updated as tasks change, with Copy. The Standup button shows or hides it. Keep the app's existing standup rules for what goes where.
- "Colour" appears only while the pointer is over a card, or keyboard focus is in it. It picks from white and the five card colours, and the choice is saved.
- The old Focus popover is replaced by the high-priority-first order.

## Week

- Title such as "21 to 27 December", then "1 of 6 done". Previous and next arrows on the right, and a "This week" button when viewing another week.
- Eight cards in a grid, four per row: Monday to Sunday, then Left over. Fewer per row when narrow.
- Each day card: day name on the left, date number on the right, tasks, and "+ Add" at the bottom.
- Today's card says "Today" and is yellow. Other days are white. Left over is pink.
- "+ Add" turns into a text field in that card. Enter saves it.
- Drag tasks between days, and from Left over onto a day. Outline the card being dragged over. Past days do not accept drops and have no "+ Add".
- Each Left over task has "Do today", so dragging is never the only way.
- Repeating tasks show on their upcoming days.

## Scheduled

- One field: "Try “Call vendor at 4pm”". It accepts one-time and repeating phrases.
- One card per reminder or repeating task: name, then when it happens, such as "Every weekday, 9:30 am". Edit and Delete show on hover or focus.
- Sort by what comes next.

## Review

- One week at a time with previous and next arrows, not a long list.
- Two cards: "9 done" (green) and "3 left over" (pink). Combine repeats, as in "(twice)".
- Copy puts both lists on the clipboard as plain text.

## Rarely used actions

Put these in each task's right-click menu: mark or unmark as blocked, change priority, move to another day, delete. Show a task's blocked state in the Standup card under Blockers.

## Check these possible bugs

Seen in screenshots of the current app. Confirm each in the code before changing anything.

- Summaries had two entries for one week: 14–20 Dec and 14–18 Dec.
- The 7–11 Dec summary said 4 finished, while Archive showed 7.
- An Archive card said "5 completed" but listed 4.
- Reminders was empty although a repeating task was set for 9:30 am.

## Order of work

Do one step at a time. After each, build, run, compare with the picture and stop for review.

1. Colours, fonts and one shared card component
2. Sidebar
3. Board
4. Week
5. Scheduled
6. Review
7. The possible bugs above

Finished means: the app builds, existing tests pass, old data still loads, everything works by keyboard, and nothing is cut off in a small window.
