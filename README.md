# Daykeep

A Keep-style daily task board: one card per day, coloured by priority, white when everything is done.

The app UI is one file, `web/index.html`. It runs in a browser, or as a Mac app through Electron (`app/`).

## Run the Mac app

Needs Node.js 18+ and Python 3.

```
npm install
npm start            # opens the Mac app in development mode
npm run build        # creates dist/Daykeep-darwin-arm64/Daykeep.app
npm run sign         # ad-hoc signature so it runs on Apple Silicon
```

`app/index.html` is generated from `web/index.html` by `build/make-app-html.py`. Don't edit it by hand.
