const { contextBridge, ipcRenderer } = require('electron');

contextBridge.exposeInMainWorld('daykeepApp', {
  show: () => ipcRenderer.send('daykeep:show'),
  status: (open) => ipcRenderer.send('daykeep:status', { open }),
  notify: (o) => ipcRenderer.send('daykeep:notify', o),
  onAction: (cb) => ipcRenderer.on('daykeep:action', (_e, m) => cb(m)),
  info: () => ipcRenderer.invoke('daykeep:info'),
});
