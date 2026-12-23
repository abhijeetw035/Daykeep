const { app, BrowserWindow, ipcMain, shell, Menu, Notification } = require('electron');
const path = require('path');
const fs = require('fs');
const http = require('http');
const crypto = require('crypto');

const PORT_BASE = 47821; // rarely used by dev servers
let port = PORT_BASE;
let win = null, server = null, quitting = false;

/* ---------------- config + data ---------------- */
const ud = () => app.getPath('userData');
let cfg = {};
const cfgFile = () => path.join(ud(), 'config.json');
function saveCfg() { try { fs.writeFileSync(cfgFile(), JSON.stringify(cfg, null, 2)); } catch (e) {} }
function loadCfg() {
  try { cfg = JSON.parse(fs.readFileSync(cfgFile(), 'utf8')) || {}; } catch (e) { cfg = {}; }
  if (!cfg.key) cfg.key = crypto.randomBytes(18).toString('base64url');
  saveCfg();
}

let docs = {};
const dataFile = () => path.join(ud(), 'data.json');
let saveT = null;
function loadData() { try { docs = JSON.parse(fs.readFileSync(dataFile(), 'utf8')) || {}; } catch (e) { docs = {}; } }
function saveData() {
  clearTimeout(saveT);
  saveT = setTimeout(() => {
    try { const tmp = dataFile() + '.tmp'; fs.writeFileSync(tmp, JSON.stringify(docs)); fs.renameSync(tmp, dataFile()); } catch (e) {}
  }, 300);
}

/* ---------------- local server ---------------- */
const clients = new Set();
let bT = null;
function broadcast() {
  clearTimeout(bT);
  bT = setTimeout(() => {
    const msg = 'data: ' + JSON.stringify(docs) + '\n\n';
    for (const r of clients) { try { r.write(msg); } catch (e) {} }
  }, 50);
}
const safeEq = (a, b) => { const x = Buffer.from(String(a)), y = Buffer.from(String(b)); return x.length === y.length && crypto.timingSafeEqual(x, y); };
function send(res, code, body, type = 'text/plain; charset=utf-8') {
  res.writeHead(code, {
    'Content-Type': type, 'Cache-Control': 'no-store',
    'Access-Control-Allow-Origin': '*',
    'Access-Control-Allow-Headers': 'Content-Type, X-Daykeep-Key',
    'Access-Control-Allow-Methods': 'GET, PUT, DELETE, OPTIONS',
  });
  res.end(body);
}
function readBody(req) {
  return new Promise((ok, bad) => {
    let s = '';
    req.on('data', (c) => { s += c; if (s.length > 5e6) { bad(new Error('too big')); req.destroy(); } });
    req.on('end', () => ok(s)); req.on('error', bad);
  });
}
function handler() {
  return async (req, res) => {
    try {
      const u = new URL(req.url, 'http://x');
      if (req.method === 'OPTIONS') return send(res, 204, '');
      if (!u.pathname.startsWith('/api/')) return send(res, 404, 'Not found');
      const key = req.headers['x-daykeep-key'] || u.searchParams.get('k');
      if (!key || !safeEq(key, cfg.key)) return send(res, 401, 'Wrong or missing key.');
      if (u.pathname === '/api/events') {
        res.writeHead(200, { 'Content-Type': 'text/event-stream', 'Cache-Control': 'no-store', Connection: 'keep-alive', 'Access-Control-Allow-Origin': '*' });
        res.write('retry: 3000\n\n');
        res.write('data: ' + JSON.stringify(docs) + '\n\n');
        clients.add(res);
        const ping = setInterval(() => { try { res.write(': ping\n\n'); } catch (e) {} }, 25000);
        req.on('close', () => { clients.delete(res); clearInterval(ping); });
        return;
      }
      const m = u.pathname.match(/^\/api\/doc\/([\w-]{1,80})$/);
      if (m && req.method === 'PUT') { docs[m[1]] = JSON.parse(await readBody(req)); saveData(); broadcast(); return send(res, 200, 'ok'); }
      if (m && req.method === 'DELETE') { delete docs[m[1]]; saveData(); broadcast(); return send(res, 200, 'ok'); }
      send(res, 404, 'Not found');
    } catch (e) { send(res, 500, 'error'); }
  };
}
// Listens inside this Mac only; the app's own window is the client.
function startServer(tries = 0) {
  server = http.createServer(handler());
  server.on('error', (e) => { if (e.code === 'EADDRINUSE' && tries < 8) { port++; startServer(tries + 1); } });
  server.listen(port, '127.0.0.1');
}

/* ---------------- windows ---------------- */
function toRenderer(msg) { if (win && !win.isDestroyed()) win.webContents.send('daykeep:action', msg); }

function createWindow() {
  win = new BrowserWindow({
    width: 1200, height: 820, minWidth: 420, minHeight: 500, title: 'Daykeep', backgroundColor: '#ffffff',
    webPreferences: { preload: path.join(__dirname, 'preload.js'), backgroundThrottling: false, contextIsolation: true },
  });
  win.loadFile(path.join(__dirname, 'index.html'));
  win.webContents.setWindowOpenHandler(({ url }) => { if (/^https?:\/\//.test(url)) shell.openExternal(url); return { action: 'deny' }; });
  win.webContents.on('will-navigate', (e, url) => { if (!url.startsWith('file://')) { e.preventDefault(); shell.openExternal(url); } });
  win.on('close', (e) => { if (!quitting) { e.preventDefault(); win.hide(); } });
}
function showWindow() { if (!win) createWindow(); win.show(); win.focus(); }

/* ---------------- Mac menu bar ---------------- */
function setAppMenu() {
  Menu.setApplicationMenu(Menu.buildFromTemplate([
    { label: 'Daykeep', submenu: [
      { role: 'about', label: 'About Daykeep' },
      { type: 'separator' },
      { label: 'Settings…', accelerator: 'CmdOrCtrl+,', click: () => { showWindow(); toRenderer({ act: 'settings' }); } },
      { type: 'separator' },
      { role: 'hide', label: 'Hide Daykeep' },
      { role: 'hideOthers' },
      { role: 'unhide' },
      { type: 'separator' },
      { label: 'Quit Daykeep', accelerator: 'CmdOrCtrl+Q', click: () => { quitting = true; app.quit(); } },
    ] },
    { label: 'File', submenu: [
      { label: 'New Task', accelerator: 'CmdOrCtrl+N', click: () => { showWindow(); toRenderer({ act: 'newtask' }); } },
      { type: 'separator' },
      { role: 'close', label: 'Close Window' },
    ] },
    { role: 'editMenu' },
    { label: 'View', submenu: [
      { label: 'Focus', accelerator: 'CmdOrCtrl+Shift+F', click: () => { showWindow(); toRenderer({ act: 'focus' }); } },
      { label: 'Standup', accelerator: 'CmdOrCtrl+Shift+S', click: () => { showWindow(); toRenderer({ act: 'standup' }); } },
      { type: 'separator' },
      { role: 'resetZoom' }, { role: 'zoomIn' }, { role: 'zoomOut' },
      { type: 'separator' },
      { role: 'togglefullscreen' },
    ] },
    { role: 'windowMenu' },
  ]));
}

/* ---------------- notifications ---------------- */
const live = new Set();
function notifyAll(o) {
  try {
    if (Notification.isSupported()) {
      const actions = o.kind === 'reminder' ? [{ type: 'button', text: 'Done' }, { type: 'button', text: 'Snooze 10 min' }]
        : o.kind === 'evening' ? [{ type: 'button', text: 'Move to tomorrow' }] : [];
      const nt = new Notification({ title: o.title || 'Daykeep', body: String(o.body || '').slice(0, 300), actions, silent: false });
      live.add(nt);
      const drop = () => live.delete(nt);
      nt.on('click', () => { showWindow(); drop(); });
      nt.on('action', (_e, i) => { toRenderer({ act: o.kind === 'reminder' ? (i === 0 ? 'done' : 'snooze') : 'moveall', n: o.n, t: o.t }); drop(); });
      nt.on('close', drop);
      nt.show();
    }
  } catch (e) {}
}
/* ---------------- IPC ---------------- */
ipcMain.on('daykeep:show', showWindow);
ipcMain.on('daykeep:status', (_e, { open }) => {
  const n = Number(open) || 0;
  if (app.dock) app.dock.setBadge(n ? String(n) : '');
});
ipcMain.on('daykeep:notify', (_e, o) => notifyAll(o || {}));
ipcMain.handle('daykeep:info', () => {
  return {
    port, key: cfg.key, local: `http://127.0.0.1:${port}`,
  };
});

/* ---------------- lifecycle ---------------- */
if (!app.requestSingleInstanceLock()) {
  app.quit();
} else {
  app.on('second-instance', showWindow);
  app.whenReady().then(() => {
    app.setName('Daykeep');
    setAppMenu();
    loadCfg(); loadData(); startServer();
    createWindow();
    app.on('activate', showWindow);
  });
  app.on('before-quit', () => { quitting = true; });
}
