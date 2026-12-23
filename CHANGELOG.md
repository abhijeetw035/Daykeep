# Changelog

Daykeep follows [Semantic Versioning](https://semver.org).

## 1.0.1 - 2026-12-23

Safety and data fixes for the Electron app.

- Phone access and ntfy notifications are now **off by default**. They are also switched off once when you update; turn them back on in Settings if you use them.
- Edits made just before quitting are no longer lost.
- A damaged `data.json` is moved aside and recovered from the window's own copy or the latest weekly backup, instead of being overwritten.
- Apostrophes in tasks display correctly.

## 1.0.0 - 2026-12-23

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
