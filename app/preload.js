const { contextBridge, ipcRenderer } = require('electron');

contextBridge.exposeInMainWorld('daykeepApp', {
  show: () => ipcRenderer.send('daykeep:show'),
  status: (open, next) => ipcRenderer.send('daykeep:status', { open, next }),
  notify: (o) => ipcRenderer.send('daykeep:notify', o),
  onAction: (cb) => ipcRenderer.on('daykeep:action', (_e, m) => cb(m)),
  info: () => ipcRenderer.invoke('daykeep:info'),
  setShortcut: (acc) => ipcRenderer.invoke('daykeep:set-shortcut', acc),
});
