# Daykeep

A Keep-style daily task board: one card per day, coloured by priority, white when everything is done.
Tasks carry over, routines repeat, reminders ring on the Mac and on an Android phone (via ntfy),
and the board opens in Chrome on your phone over the same Wi-Fi.

## What's in here

```
web/index.html            The whole app UI in one file (HTML, CSS, JS). Runs in a browser or as a Claude artifact.
app/                      The Mac app (Electron)
  main.js                 Window, menu bar, tray, local server (port 47821), ntfy, quick add, backups
  preload.js              Safe bridge between the page and main.js (window.daykeepApp)
  quick.html, quickPreload.js   The floating quick-add bar (default shortcut ⌥⇧Space)
  index.html              Generated from web/index.html by build/make-app-html.py. Don't edit by hand.
  icon.png, trayTemplate*.png   App and menu bar icons
build/
  make-app-html.py        Copies web/index.html into app/ with the Mac-only tweaks
  icon.icns, icon-1024.png, icon.svg   App icon
  extend.plist            Extra Info.plist keys (notification style, Documents access text)
```

## Run it

Needs Node.js 18+ and Python 3.

```
npm install          # installs Electron and the app's one dependency (qrcode)
npm start            # opens the Mac app in development mode
```

The browser version needs no build: open `web/index.html` in a browser. It saves to that browser's local storage.

## Build the Mac app (Apple Silicon)

```
npm run build        # creates dist/Daykeep-darwin-arm64/Daykeep.app
npm run sign         # ad-hoc signature so it runs on Apple Silicon (macOS only)
```

For an Intel Mac, change `--arch=arm64` to `--arch=x64` in the build script.
The app is not notarized, so the first launch needs System Settings → Privacy & Security → Open Anyway.

## How the pieces fit

- **Data.** In the Mac app, `main.js` keeps every card as a JSON document in
  `~/Library/Application Support/Daykeep/data.json` and serves it on `http://127.0.0.1:47821`.
  The window and the phone both talk to it (`PUT/DELETE /api/doc/:id`, live updates over `/api/events`).
  Settings (key, ntfy channel, shortcut, switches) live in `config.json` next to it.
- **Phone access** is off until you turn it on in Settings. When on, the server listens on your network (port 47821, or the next free one).
  Every API call needs the private key that's in the QR link. When off, it listens on 127.0.0.1 only.
- **Phone notifications** are also off until you turn them on. `main.js` then posts to `https://ntfy.sh` with your private channel name.
  Done/Snooze buttons call back to the Mac over your network.
- **Reminders and routines** run in the Mac window's page (`tick()` and `daily()` in index.html), which keeps
  running while the window is hidden.
- **Backups.** One JSON file per week in `~/Documents/Daykeep Backups`, last 8 weeks kept.
  The format is the same one Settings → Import backup reads.

## Typing shortcuts

`!h !m !l` priority · `tomorrow`, `friday`, `15 dec` date · `at 5pm`, `in 30 min` reminder ·
`every day`, `every weekday`, `every monday` repeat · `@label` · `#1771` issue link ·
`waiting on …` marks a blocker
