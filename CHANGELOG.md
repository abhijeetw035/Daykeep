# Changelog

Daykeep follows [Semantic Versioning](https://semver.org).

The versions were renumbered in 1.5.0. Early builds came out quickly, with numbers up to 3.1.0. Their old numbers are shown below, and nothing about them has changed.

## 1.5.0 - 2026-12-30

- **AI with any key:** Claude, OpenAI, Gemini, Groq, OpenRouter, xAI, Mistral or DeepSeek, or anything that works like OpenAI's API, including a model on your own Mac. A Groq key you already added keeps working.
- **A calmer Board:** the left column is only days, one card each. Everything else fills the other columns, and finished days are one line at the bottom.
- **One card per day:** a label shows under its tasks instead of having its own card. Cards of the same day are joined when you update. Turn on “Its own card each day” for a label to have it back.
- **AI has its own panel** at the right of the window: a chat for questions and changes, Brain dump, a plan for your day and your standup in sentences. Suggestions are a list you can untick, and it remembers what you said before in the same chat.
- **Smoother everywhere:** cards glide to their new places, light and dark fade together, and pages open already filled.
- **A nicer opening:** the first time, the sun rises out of its pocket. After that Daykeep fades in at once, Today first, in the right theme from the first moment. You can type or click straight away.
- If your data can't be read, Daykeep says so and leaves the file alone. You choose whether to go on with the latest backup.
- Notifications are asked for after your first task, no longer at the first launch.
- **AI makes fewer mistakes:** it knows the time and gets a calendar, so "on monday" and "in 2 hours" come out right. It answers in a fixed form where the service allows it, never adds what is already on your Board again, and waits by itself when a minute limit is full.
- Dark: cards no longer have a bright coloured line around them. The colour is in the title.
- **Name a card while adding:** "add test to the Ideas card" puts "test" on that card, in Quick add, the field on the Board, the menu bar and the AI panel. You see it under the field before you press Return.
- While AI works, it says what it is doing, and Send turns into Stop. Errors are one sentence with Try again, and long pasted messages fold.
- **A calmer AI panel:** a text you will use, such as a standup or a message, is in a box with Copy, and under it "Shorter" and "More casual". "Put on Standup card" shows it there; ⌘Z or "Back to list" brings the full list back. Text fades under the title, and new answers don't pull you down when you have scrolled up.
- **You see what AI sees:** tags in the text field, with Today to start. Add a card with the plus, or take a tag away. Only what the tags show, what you type and the chat are sent, with the names of your labels, the date and a calendar. Click a tag to read exactly what goes.
- Name a card or a task and its tag appears while you type. "How do I say this in standup?" needs nothing pasted. If AI has to see more, it says so and you decide.
- **A standup you can say out loud:** two to four short sentences, with how many instead of every name, no PR numbers unless one is blocked, and the right day. What you only read, checked or went through is never called finished. "Write my standup", "Make it natural" and a pasted standup all sound the same.
- AI can change, make and stop repeats: "yoga at 8 instead", "stop the yoga reminders".
- Typing "every mon wed fri", "every mon to fri", "alternate tuesdays" or "on the 1st of every month" works, also without AI. Before, only the first day was kept or nothing repeated.
- AI can add repeating tasks, such as a meeting every Friday. When an answer only talks and changes nothing, the panel says so.
- Standup: once today's is over, Done starts again with today. Monday still covers Friday and the weekend.
- Quick add can be dragged anywhere, and opens there again.
- Thin scroll bars that show only while you scroll, also with a mouse connected.
- **Late tasks** say so, with Done, Snooze and Skip today or Move to tomorrow right there.
- Words you give a label now work for every label.
- A calmer top bar: Search, Focus and More in one group, then New card and AI. The timer slides in beside them while it runs.
- Issue numbers such as `#482` are no longer separate links. They stay in the task's text as you typed them.
- **Six dark themes:** Night, Pitch black, Graphite, Ocean, Plum and Forest. Choose one in Settings → General. Night is the one you had, and stays unless you change it.
- The half circle at the bottom of the sidebar now switches between light and dark with one click. "Same as Mac" is in Settings → General and in the View menu.

## 1.4.0 - 2026-12-29

### Build 3.1.0

A finer design in every screen. Your data and features are the same.

**New**

- **Dark theme:** near black. Coloured cards show their colour as a border and title; violet and green cards are solid.
- **Menu bar panel:** click the icon to see, tick and add today's tasks. The menu is now on right-click.
- **Animations:** ticking a task draws a line through it before it moves, a card opens from its own place, and a small sun comes up when today is done. They respect Reduce Motion.
- The sidebar lets a little of the desktop through, and has a button to hide it.
- Settings, popovers and small windows use soft groups of rows, like System Settings. Changes to a reminder or repeat save as you make them.
- On the Board, the arrow keys, Space, Delete and Return work on a card's tasks.
- **Ask AI (⇧⌘A):** say what you want in plain words. It lists the changes to your tasks, and makes them only when you agree. One ⌘Z undoes them all.
- AI keeps work and personal tasks apart, and makes a Work label if none of yours is for work.
- New app and menu bar icons.

**Changed**

- Highlights are only high priority tasks you finished.
- The Groq key is kept in a file only your Mac account can read, not in the keychain. **Paste it once more in Settings → AI.**

**Fixed**

- macOS asked for the keychain password after every update, and Daykeep didn't open until it was answered.
- Pointing at a task no longer pushes its details onto a second line.
- Hints in empty fields were too faint.
- Icon buttons, such as the three dots on a task, react to a click anywhere on them, not only on the drawing.
- A new label gets a colour no other label has.
- When AI finds the day in what you typed, those words now leave the task's text. Common misspellings, such as "tommorow", work without AI.
- Changing a repeat twice in one go could count "every 2 weeks" from the wrong day.

### Build 3.0.0

**Repeats and reminders**

- New repeats: `every 2 weeks`, `every 3 days`, `every other friday`, `last friday of the month`, and `3 days after done`, which comes back once you tick it.
- Snooze a notification for 10 minutes, 1 hour or until tomorrow morning.
- **Ring again** (off by default) repeats a reminder you ignore after 10, 20 and 30 minutes. Four new sounds to choose from.

**Speed**

- **Command palette (⌘K):** go anywhere, run any command, or change many tasks at once, such as `move all @work to friday`. It says how many first, and one ⌘Z undoes it.
- **Templates:** save a list and add it by typing / in any add field.
- Every shortcut can be changed or removed in Settings → Shortcuts.

**Time and looking back**

- **Timer:** start it from Focus or a task's menu. The menu bar shows the time, and Standup and Review say about how long things took.
- **Weekly review:** go through what's left over with one key per task, see your week, then plan the next one. Daykeep can offer it on a day you choose.
- **Insights** in Review: which labels slip, how long tasks wait, your best days, and time by label. They appear after about four weeks.

**Standup**

- Only work goes in. A label called others, misc or random no longer counts as work (you can change that for each label), and **Leave Out of Standup** in a task's menu keeps out a single task.
- Click the text to edit it. Edits save by themselves; before, leaving the page without pressing Done lost them.

**Data**

- Trash keeps cards for 30 days instead of 7. Choose 1, 7, 30 or 90 days, or never, at the top of the page. Archive has the same choice and keeps everything until you change it.
- Go back to any of the last 7 days or 8 weeks in Settings → Data. It can be undone.
- Export every task as a spreadsheet.
- A wrong Groq key now gets a message that says what to do.

**Fixed**

- Clicking a card on Scheduled or Archive left a blue box around it that didn't go away. Clicking on nothing now also takes the cursor out of a field.

Widgets were planned too. In a test, macOS never ran a widget from an app without a paid Apple developer certificate, so they are left out for now.

## 1.3.0 - 2026-12-25

### Build 2.4.0

A new design for every screen. Your data and features are the same.

**New look**

- Plain cards in soft colours, a new heading font, and matching light and dark themes. Today is yellow; other cards are white until you colour them. To keep colours by priority, turn on **Colour cards by priority** in Settings → General.
- **Scheduled** replaces Reminders and Repeating. **Review** replaces Summaries. The Backlog is now called **Left over**.
- Point at a task to move it, add a reminder or open More. Right-click gives the same menu everywhere.
- Cards open over the board in their own colour. Return starts the next task and Tab makes a step.
- Works in a narrow window: the sidebar shrinks to icons and the week uses two columns.

**New**

- Standup is a card on the Board that follows your tasks until you edit it. ⇧⌘C copies it.
- Focus says why it chose each task (⇧⌘F).
- Search has its own page and marks the words it found.
- Snooze reminders from the Scheduled page: 10 minutes, 1 hour, this evening, tomorrow or any time.
- Move a task to any card, make it a step, or link it to an issue, all from its menu.
- Settings → AI has a third switch, **Improve the wording**: corrects spelling and makes new tasks clearer. It is off until you turn it on.
- **Info** in a task's menu says when it was finished, added and first planned for.
- `#work` adds a label you already have. The add field shows examples before you type.
- Trash shows how many days each card has left, and asks before deleting forever.

**Fixed**

- One week could have two summaries with different numbers, and tasks finished late in the evening could be missing. Review counts from the tasks themselves.
- Finished tasks beyond the fourth were hidden without saying so. Cards now say how many more there are.
- Repeating tasks are listed with their next times, not only on the day they're due.
- A finished task dragged to today's card opens its list of finished tasks, so it doesn't seem to disappear.
- A message shown once after a week no longer comes back after 3 days; it waits a week.

**Removed**

- The narrow weekends setting, because all days on the week page are now the same size.

## 1.2.0 - 2026-12-25

### Build 2.3.2

- Theme, Help and Settings are at the bottom of the sidebar. Before, they were only in the menu bar.
- Focus and Standup show their names in the toolbar, and the View menu can change the theme.
- New Label… and Edit… open one pop-up. Before, it came back after Cancel, once for every row in the Labels list.
- After you turn on notifications in System Settings, Daykeep notices when you come back to it. Reminders that were blocked until then are scheduled; before, they stayed silent.
- Weekend columns on the week page no longer break words, and messages on empty pages are centred.
- New: a [complete guide](https://github.com/abhijeetw035/Daykeep/blob/main/docs/FEATURES.md) and a [roadmap](https://github.com/abhijeetw035/Daykeep/blob/main/docs/ROADMAP.md).

### Build 2.3.1

- The downloaded app keeps a valid signature when you unpack it with `unzip` in Terminal. Unpacking in Finder already worked.

### Build 2.3.0

A new look, and help inside the app.

- The week page shows what's done and open, a bar of finished work by priority, and highlights at the top. Tasks have a priority stripe, free days invite you to plan, and weekends are narrower (you can turn that off).
- New dark colours. Text on every card colour meets the WCAG AA contrast standard in light and dark, and a test checks it.
- Cards, tasks and pages move gently when they change, and not at all with Reduce Motion on.
- **Help → Daykeep Help** has searchable topics and answers to common questions.
- Settings has an About tab, can delete old archived cards after a year or more (off by default), and can import version 1 again.

### Build 2.2.0

Optional AI, using your own Groq key. It is off until you add one in Settings → AI, and Daykeep works fully without it.

- When you add a task, AI can find a day or time the parser missed, and choose a label. It only fills gaps, tells you what it set, and undo takes it back.
- **Brain Dump** turns messy notes into tasks. You choose which to add.
- **Break Into Steps** adds the steps under a task. Steps move with their task.
- **Make It Natural** rewrites your standup the way you'd say it.
- The key is kept in your keychain, never in backups or exports. The text being worked on, your labels with their words, and today's date are sent to Groq, and nothing else.
- If Groq is slow, busy or answers nonsense, nothing changes.
- The parser understands `day after tomorrow`.

### Build 2.1.0

A day can have more than one card.

- Each label gets its own card per day. `Gym at 6pm @home` goes to today's home card, and everything else stays on the General card. A label can opt out.
- Give a label words such as "gym, dentist" and matching tasks go to its card on their own. The hint under the field shows where a task will go.
- Move a task to another card from its menu, and undo it like anything else.
- Standup includes only labels that count as work, and tasks without a label. New labels such as `@home` start as not work.
- The words that set a priority can be edited in Settings.
- Settings has a Labels tab.

## 1.1.0 - 2026-12-24

### Build 2.0.0

Daykeep is now a native Mac app written in Swift. It downloads as 2 MB, uses about 57 MB of memory and does nothing while idle. Your version 1 data is imported at the first launch.

**New**

- Unfinished tasks stay on their day and are gathered in a Backlog, each with its age. Nothing moves to today unless you ask.
- Reminders are queued with macOS, so they ring even when Daykeep is closed. Any that were missed are listed once.
- The typing parser is new: `11.30 am`, `half past 3`, `2pm-3pm` and `dinner at 8` work, and `look at 3 PRs` or `fix 10 decimal bug` are left alone.
- ⌘Z undoes every action.
- The week page shows all seven days, opens on the current week and follows the date.
- Completed tasks show when they were done. Weekly summaries have their own page and count the weekend.
- Full app menus, a Settings window, and a hidden title bar.
- Data is stored in SQLite, checked at every launch, and restored from a backup if it is damaged.

**Fixed**

- Monthly repeats on the 29th to 31st work in short months, and repeats keep their labels and blocker flag.
- Reminders keep their time when the clocks change.
- Deleting a label removes it everywhere, and importing a backup keeps labels.
- Empty day cards are removed. Dates from other years show the year.

**Removed**

- The phone board, ntfy and the local server. Daykeep no longer uses the network. Version 1 stays on the `v1.x` branch.

## 1.0.0 - 2026-12-23

### Build 1.0.1

Safety and data fixes for the Electron app.

- Phone access and ntfy notifications are now **off by default**. They are also switched off once when you update; turn them back on in Settings if you use them.
- Edits made just before quitting are no longer lost.
- A damaged `data.json` is moved aside and recovered from the window's own copy or the latest weekly backup, instead of being overwritten.
- Apostrophes in tasks display correctly.

First release: a web board and an Electron app for the Mac.

- **Board:** one card per day coloured by its highest open priority, checklists, notes, pin, archive, trash, drag to reorder, search
- **Typing shortcuts:** priority, dates, times, repeats, `@labels` and blockers, with live hints
- **Automation:** unfinished tasks carry over to today, old tasks rise in priority, finished cards archive themselves
- **Reminders and repeating tasks**, with suggestions for tasks you keep adding
- **Labels** with colours and their own sidebar views
- **Planning:** week view, standup generator, focus list, stale-task check, morning, evening and weekly summaries
- **Look:** light and dark themes, resizable sidebar
- **Mac app:** native notifications, Dock badge, menu bar item, global quick add, weekly backups, open at login
- **Phone:** the board over Wi-Fi with a QR code, and ntfy push notifications
- **AI helpers** when opened inside Claude: brain dump, break into steps, natural standup
