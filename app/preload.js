const { contextBridge, ipcRenderer } = require('electron');

contextBridge.exposeInMainWorld('daykeepApp', {
  show: () => ipcRenderer.send('daykeep:show'),
  status: (open, next) => ipcRenderer.send('daykeep:status', { open, next }),
  notify: (o) => ipcRenderer.send('daykeep:notify', o),
  onAction: (cb) => ipcRenderer.on('daykeep:action', (_e, m) => cb(m)),
  info: () => ipcRenderer.invoke('daykeep:info'),
  setNtfy: (on) => ipcRenderer.invoke('daykeep:set-ntfy', !!on),
  setPhone: (on) => ipcRenderer.invoke('daykeep:set-phone', !!on),
  ntfyTest: () => ipcRenderer.invoke('daykeep:ntfy-test'),
  setShortcut: (acc) => ipcRenderer.invoke('daykeep:set-shortcut', acc),
  saveNow: (changes) => ipcRenderer.sendSync('daykeep:save-now', changes),
  restoreBackup: () => ipcRenderer.invoke('daykeep:restore-backup'),
  backupNow: () => ipcRenderer.invoke('daykeep:backup-now'),
  showBackups: () => ipcRenderer.send('daykeep:show-backups'),
  loginGet: () => ipcRenderer.invoke('daykeep:login-get'),
  loginSet: (on) => ipcRenderer.send('daykeep:login-set', !!on),
});
