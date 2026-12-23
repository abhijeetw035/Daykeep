const { contextBridge, ipcRenderer } = require('electron');

contextBridge.exposeInMainWorld('quick', {
  add: (text) => ipcRenderer.send('quick:add', text),
  close: () => ipcRenderer.send('quick:close'),
  onShow: (cb) => ipcRenderer.on('quick:show', () => cb()),
});
