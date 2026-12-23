const { app, BrowserWindow, ipcMain, shell, Menu, Tray, nativeImage, Notification, globalShortcut, screen } = require('electron');
const path = require('path');
const fs = require('fs');
const http = require('http');
const https = require('https');
const os = require('os');
const crypto = require('crypto');
const QRCode = require('qrcode');

const PORT_BASE = 47821; // rarely used by dev servers
let port = PORT_BASE;
let win = null, quickWin = null, tray = null, server = null, quitting = false;

/* ---------------- config + data ---------------- */
const ud = () => app.getPath('userData');
let cfg = {};
const cfgFile = () => path.join(ud(), 'config.json');
function saveCfg() { try { fs.writeFileSync(cfgFile(), JSON.stringify(cfg, null, 2)); } catch (e) {} }
function loadCfg() {
  try { cfg = JSON.parse(fs.readFileSync(cfgFile(), 'utf8')) || {}; } catch (e) { cfg = {}; }
  if (!cfg.key) cfg.key = crypto.randomBytes(18).toString('base64url');
  if (!cfg.ntfyTopic) cfg.ntfyTopic = 'daykeep-' + crypto.randomBytes(10).toString('hex');
  // Both send data off this Mac, so they stay off until someone turns them on.
  // 1.0.0 saved them as on without asking, so existing installs are switched off once too.
  if (!cfg.phoneOptIn) { cfg.phoneOn = false; cfg.ntfyOn = false; cfg.phoneOptIn = true; }
  if (!cfg.shortcut) cfg.shortcut = 'Alt+Shift+Space';
  saveCfg();
}

let docs = {};
const dataFile = () => path.join(ud(), 'data.json');
let saveT = null;
let damaged = false;
const isObj = (o) => !!o && typeof o === 'object' && !Array.isArray(o);
function loadData() {
  try {
    const o = JSON.parse(fs.readFileSync(dataFile(), 'utf8'));
    if (!isObj(o)) throw new Error('not a Daykeep data file');
    docs = o;
  } catch (e) {
    docs = {};
    if (e.code === 'ENOENT') return;
    damaged = true; // never overwrite it: move it aside so it can still be recovered by hand
    try { fs.renameSync(dataFile(), dataFile().replace(/\.json$/, `.damaged-${Date.now()}.json`)); } catch (_) {}
  }
}
function writeData() {
  clearTimeout(saveT); saveT = null;
  try { const tmp = dataFile() + '.tmp'; fs.writeFileSync(tmp, JSON.stringify(docs)); fs.renameSync(tmp, dataFile()); } catch (e) { console.error('Could not save', e); }
}
function saveData() {
  clearTimeout(saveT);
  saveT = setTimeout(writeData, 300);
}

/* ---------------- local server (Mac window + phone) ---------------- */
const clients = new Set();
let bT = null;
function broadcast() {
  clearTimeout(bT);
  bT = setTimeout(() => {
    const msg = 'data: ' + JSON.stringify(docs) + '\n\n';
    for (const r of clients) { try { r.write(msg); } catch (e) {} }
  }, 50);
}
function lanIPs() {
  const out = [];
  for (const [name, list] of Object.entries(os.networkInterfaces()))
    for (const a of list || []) if (a.family === 'IPv4' && !a.internal && !a.address.startsWith('169.254.')) out.push({ name, ip: a.address });
  return out.sort((a, b) => (/^en/.test(b.name) ? 1 : 0) - (/^en/.test(a.name) ? 1 : 0));
}
const lanBase = () => { const l = lanIPs()[0]; return l ? `http://${l.ip}:${port}` : ''; };
const lanUrl = () => { const b = lanBase(); return b ? `${b}/?k=${cfg.key}` : ''; };
const safeEq = (a, b) => { const x = Buffer.from(String(a)), y = Buffer.from(String(b)); return x.length === y.length && crypto.timingSafeEqual(x, y); };
function send(res, code, body, type = 'text/plain; charset=utf-8') {
  res.writeHead(code, {
    'Content-Type': type, 'Cache-Control': 'no-store',
    'Access-Control-Allow-Origin': '*',
    'Access-Control-Allow-Headers': 'Content-Type, X-Daykeep-Key',
    'Access-Control-Allow-Methods': 'GET, PUT, DELETE, POST, OPTIONS',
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
let pageCache = null;
const page = () => pageCache || (pageCache = fs.readFileSync(path.join(__dirname, 'index.html'), 'utf8').replace('<head>', '<head><script>window.DAYKEEP_SERVER=1</script>'));

const isLoop = (a) => /^(::1|127\.|::ffff:127\.)/.test(String(a || ''));
function handler() {
  return async (req, res) => {
    if (!cfg.phoneOn && !isLoop(req.socket.remoteAddress)) { req.socket.destroy(); return; }
    try {
      const u = new URL(req.url, 'http://x');
      if (req.method === 'OPTIONS') return send(res, 204, '');
      if (u.pathname === '/' && req.method === 'GET') return send(res, 200, page(), 'text/html; charset=utf-8');
      if (!u.pathname.startsWith('/api/')) return send(res, 404, 'Not found');
      const key = req.headers['x-daykeep-key'] || u.searchParams.get('k');
      if (!key || !safeEq(key, cfg.key)) return send(res, 401, 'Wrong or missing key. Scan the QR code in Daykeep settings on your Mac.');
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
      if (u.pathname === '/api/action') {
        const act = u.searchParams.get('do');
        if (!['done', 'snooze', 'moveall'].includes(act)) return send(res, 400, 'bad action');
        toRenderer({ act, n: u.searchParams.get('n'), t: u.searchParams.get('t') });
        return send(res, 200, 'ok');
      }
      send(res, 404, 'Not found');
    } catch (e) { send(res, 500, 'error'); }
  };
}
// Phone access on: listen on the network. Off: listen only inside this Mac (the app's own window needs it).
function startServer(tries = 0) {
  server = http.createServer(handler());
  server.on('error', (e) => { if (e.code === 'EADDRINUSE' && tries < 8) { port++; startServer(tries + 1); } });
  server.listen(port, cfg.phoneOn ? '0.0.0.0' : '127.0.0.1');
}
function setPhone(on) {
  cfg.phoneOn = !!on; saveCfg();
  for (const r of [...clients]) if (!isLoop(r.socket && r.socket.remoteAddress)) { try { r.end(); } catch (e) {} clients.delete(r); }
  const old = server;
  return new Promise((done) => {
    old.close(() => { startServer(); server.once('listening', () => done(cfg.phoneOn)); });
    try { old.closeAllConnections(); } catch (e) {}
  }).then((v) => { refreshTray(); toRenderer({ act: 'cfg' }); return v; });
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

function createQuick() {
  quickWin = new BrowserWindow({
    width: 680, height: 104, frame: false, transparent: true, resizable: false, alwaysOnTop: true, show: false,
    skipTaskbar: true, fullscreenable: false, hasShadow: false, minimizable: false, maximizable: false,
    webPreferences: { preload: path.join(__dirname, 'quickPreload.js'), contextIsolation: true },
  });
  quickWin.setVisibleOnAllWorkspaces(true, { visibleOnFullScreen: true, skipTransformProcessType: true }); // keep Daykeep a normal app so its menu (and ⌘H) stays
  quickWin.loadFile(path.join(__dirname, 'quick.html'));
  quickWin.on('blur', hideQuick);
}
function openQuick() {
  if (!quickWin || quickWin.isDestroyed()) createQuick();
  const d = screen.getDisplayNearestPoint(screen.getCursorScreenPoint()).workArea;
  quickWin.setPosition(Math.round(d.x + (d.width - 680) / 2), Math.round(d.y + d.height * 0.26));
  app.focus({ steal: true });
  quickWin.show(); quickWin.focus();
  quickWin.webContents.send('quick:show');
}
function hideQuick() {
  if (!quickWin || quickWin.isDestroyed() || !quickWin.isVisible()) return;
  quickWin.hide();
  if (!win || !win.isVisible() || win.isMinimized()) app.hide(); // give focus back to the previous app
}
function regShortcut(acc) {
  const prev = cfg.shortcut;
  try { if (prev) globalShortcut.unregister(prev); } catch (e) {}
  let ok = false;
  try { ok = globalShortcut.register(acc, openQuick); } catch (e) { ok = false; }
  if (ok) { cfg.shortcut = acc; saveCfg(); }
  else if (prev) { try { globalShortcut.register(prev, openQuick); } catch (e) {} }
  return ok;
}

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
      { label: 'Quick Add…', click: openQuick },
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

/* ---------------- tray ---------------- */
function createTray() {
  const icon = nativeImage.createFromPath(path.join(__dirname, 'trayTemplate.png'));
  icon.setTemplateImage(true);
  tray = new Tray(icon);
  tray.setToolTip('Daykeep');
  setTrayMenu([]);
}
let trayItems = [];
function refreshTray() { setTrayMenu(trayItems); }
function setTrayMenu(items) {
  if (!tray) return;
  trayItems = items;
  tray.setContextMenu(Menu.buildFromTemplate([
    { label: 'Show Daykeep', click: showWindow },
    { label: 'Quick add…', click: openQuick },
    { type: 'separator' },
    { label: 'Phone access (Wi-Fi)', type: 'checkbox', checked: !!cfg.phoneOn, click: (it) => setPhone(it.checked) },
    { label: 'Phone notifications (ntfy)', type: 'checkbox', checked: !!cfg.ntfyOn, click: (it) => { cfg.ntfyOn = !!it.checked; saveCfg(); refreshTray(); toRenderer({ act: 'cfg' }); } },
    { type: 'separator' },
    ...(items.length ? items.map((label) => ({ label, enabled: false })) : [{ label: 'No upcoming reminders', enabled: false }]),
    { type: 'separator' },
    { label: 'Quit Daykeep', click: () => { quitting = true; app.quit(); } },
  ]));
}

/* ---------------- notifications: Mac + ntfy ---------------- */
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
  ntfy(o, false);
}
function ntfy(o, force) {
  if (!cfg.ntfyOn && !force) return;
  const base = cfg.phoneOn ? lanBase() : '', k = encodeURIComponent(cfg.key), actions = [];
  if (o.kind === 'reminder' && base && o.n && o.t) {
    actions.push({ action: 'http', label: 'Done', url: `${base}/api/action?k=${k}&do=done&n=${o.n}&t=${o.t}`, method: 'POST', clear: true });
    actions.push({ action: 'http', label: 'Snooze 10 min', url: `${base}/api/action?k=${k}&do=snooze&n=${o.n}&t=${o.t}`, method: 'POST', clear: true });
  }
  if (o.kind === 'evening' && base) actions.push({ action: 'http', label: 'Move to tomorrow', url: `${base}/api/action?k=${k}&do=moveall`, method: 'POST', clear: true });
  if (base) actions.push({ action: 'view', label: 'Open board', url: `${base}/?k=${k}` });
  const tag = { reminder: 'bell', morning: 'sunrise', evening: 'city_sunset' }[o.kind] || 'memo';
  const body = JSON.stringify({ topic: cfg.ntfyTopic, title: o.title || 'Daykeep', message: String(o.body || '').slice(0, 1000), tags: [tag], priority: o.kind === 'reminder' ? 4 : 3, actions });
  try {
    const r = https.request({ hostname: 'ntfy.sh', path: '/', method: 'POST', headers: { 'Content-Type': 'application/json', 'Content-Length': Buffer.byteLength(body) } }, (res) => res.resume());
    r.on('error', () => {}); r.setTimeout(15000, () => r.destroy()); r.end(body);
  } catch (e) {}
}

/* ---------------- backups ---------------- */
const bdir = () => path.join(app.getPath('documents'), 'Daykeep Backups');
let lastBackup = '';
function backup() {
  try {
    const ids = Object.keys(docs);
    if (!ids.length) return { ok: false, reason: 'nothing to back up yet' };
    const d = new Date(), p2 = (n) => String(n).padStart(2, '0');
    const mon = new Date(d); mon.setDate(d.getDate() - ((d.getDay() + 6) % 7)); // one file per week, named by its Monday
    const dir = bdir(); fs.mkdirSync(dir, { recursive: true });
    const file = path.join(dir, `daykeep-week-of-${mon.getFullYear()}-${p2(mon.getMonth() + 1)}-${p2(mon.getDate())}.json`);
    const notes = ids.filter((k) => k !== 'meta').map((k) => docs[k]);
    fs.writeFileSync(file, JSON.stringify({ app: 'daykeep', v: 1, saved: d.toISOString(), notes, meta: docs.meta || null }, null, 1));
    lastBackup = d.toLocaleString();
    const files = fs.readdirSync(dir).filter((x) => /^daykeep-week-of-\d{4}-\d\d-\d\d\.json$/.test(x)).sort();
    files.slice(0, Math.max(0, files.length - 8)).forEach((x) => { try { fs.unlinkSync(path.join(dir, x)); } catch (e) {} });
    return { ok: true, file };
  } catch (e) { return { ok: false, reason: e.message }; }
}
function restoreBackup() {
  try {
    const last = fs.readdirSync(bdir()).filter((x) => /^daykeep-week-of-\d{4}-\d\d-\d\d\.json$/.test(x)).sort().pop();
    if (!last) return { ok: false };
    const o = JSON.parse(fs.readFileSync(path.join(bdir(), last), 'utf8'));
    if (!Array.isArray(o.notes)) return { ok: false };
    docs = Object.fromEntries(o.notes.filter((n) => n && n.id).map((n) => [n.id, n]));
    if (o.meta) docs.meta = o.meta;
    writeData();
    return { ok: true, file: last };
  } catch (e) { return { ok: false }; }
}

/* ---------------- IPC ---------------- */
ipcMain.on('daykeep:show', showWindow);
ipcMain.on('daykeep:status', (_e, { open, next }) => {
  const n = Number(open) || 0;
  if (app.dock) app.dock.setBadge(n ? String(n) : '');
  if (tray) tray.setTitle(n ? String(n) : '');
  setTrayMenu(Array.isArray(next) ? next.slice(0, 3).map(String) : []);
});
ipcMain.on('daykeep:notify', (_e, o) => notifyAll(o || {}));
ipcMain.handle('daykeep:info', async () => {
  const lan = lanUrl();
  return {
    damaged, port, key: cfg.key, local: `http://127.0.0.1:${port}`, lan: cfg.phoneOn ? lan : '', phoneOn: !!cfg.phoneOn,
    boardQr: lan && cfg.phoneOn ? await QRCode.toDataURL(lan, { margin: 1, width: 300 }) : '',
    ntfyTopic: cfg.ntfyTopic, ntfyOn: !!cfg.ntfyOn,
    ntfyQr: await QRCode.toDataURL('https://ntfy.sh/' + cfg.ntfyTopic, { margin: 1, width: 220 }),
    shortcut: cfg.shortcut, backupDir: bdir(), lastBackup, login: app.getLoginItemSettings().openAtLogin,
  };
});
ipcMain.handle('daykeep:set-ntfy', (_e, on) => { cfg.ntfyOn = !!on; saveCfg(); refreshTray(); return cfg.ntfyOn; });
ipcMain.handle('daykeep:set-phone', (_e, on) => setPhone(on));
ipcMain.handle('daykeep:ntfy-test', () => { ntfy({ kind: 'test', title: 'Daykeep', body: 'Test: phone notifications work' }, true); return true; });
ipcMain.handle('daykeep:set-shortcut', (_e, acc) => regShortcut(String(acc || '')));
ipcMain.handle('daykeep:restore-backup', () => (damaged && !Object.keys(docs).length ? restoreBackup() : { ok: false }));
ipcMain.on('daykeep:save-now', (e, changes) => {
  for (const [id, doc] of Object.entries(changes || {})) {
    if (!/^[\w-]{1,80}$/.test(id)) continue;
    if (doc) docs[id] = doc; else delete docs[id];
  }
  writeData();
  e.returnValue = true;
});
ipcMain.handle('daykeep:backup-now', () => backup());
ipcMain.on('daykeep:show-backups', () => { try { fs.mkdirSync(bdir(), { recursive: true }); } catch (e) {} shell.openPath(bdir()); });
ipcMain.handle('daykeep:login-get', () => app.getLoginItemSettings().openAtLogin);
ipcMain.on('daykeep:login-set', (_e, on) => app.setLoginItemSettings({ openAtLogin: !!on, openAsHidden: true }));
ipcMain.on('quick:add', (_e, text) => { if (text) toRenderer({ act: 'quickadd', text: String(text).slice(0, 500) }); hideQuick(); });
ipcMain.on('quick:close', hideQuick);

/* ---------------- lifecycle ---------------- */
if (!app.requestSingleInstanceLock()) {
  app.quit();
} else {
  app.on('second-instance', showWindow);
  app.whenReady().then(() => {
    app.setName('Daykeep');
    setAppMenu();
    loadCfg(); loadData(); startServer();
    createWindow(); createTray(); createQuick();
    regShortcut(cfg.shortcut);
    setTimeout(backup, 60 * 1000);
    setInterval(backup, 60 * 60 * 1000);
    app.on('activate', showWindow);
  });
  app.on('before-quit', () => { quitting = true; });
  // The window has closed and handed over its last edits by now.
  app.on('will-quit', () => { globalShortcut.unregisterAll(); if (saveT) writeData(); backup(); });
}
