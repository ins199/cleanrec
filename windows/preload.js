const { contextBridge, ipcRenderer } = require('electron');

contextBridge.exposeInMainWorld('cleanrec', {
  appInfo: () => ipcRenderer.invoke('app:info'),
  saveSettings: (patch) => ipcRenderer.invoke('settings:save', patch),
  chooseDir: () => ipcRenderer.invoke('dir:choose'),
  recentFiles: () => ipcRenderer.invoke('files:recent'),
  reveal: (p) => ipcRenderer.invoke('file:reveal', p),
  openFile: (p) => ipcRenderer.invoke('file:open', p),
  deleteFile: (p) => ipcRenderer.invoke('file:delete', p),
  listSources: (opts) => ipcRenderer.invoke('sources:list', opts),
  captureScreenshot: (opts) => ipcRenderer.invoke('screenshot:capture', opts),
  selectArea: (displayId) => ipcRenderer.invoke('overlay:select-area', { displayId }),
  setPendingSource: (payload) => ipcRenderer.invoke('set-pending-source', payload),
  clearPendingSource: () => ipcRenderer.invoke('clear-pending-source'),
  savePng: (opts) => ipcRenderer.invoke('save:png', opts),
  saveBlob: (arrayBuffer, name, dir) => ipcRenderer.invoke('save:blob', arrayBuffer, name, dir),
  runCountdown: (seconds) => ipcRenderer.invoke('countdown:run', seconds),
  setShortcut: (payload) => ipcRenderer.invoke('shortcut:set', payload),
  reapplyShortcuts: () => ipcRenderer.invoke('shortcut:reapply'),

  showControl: () => ipcRenderer.send('control:show'),
  hideControl: () => ipcRenderer.send('control:hide'),
  controlState: (st) => ipcRenderer.send('control:state', st),
  showFrame: (rect, displayId) => ipcRenderer.send('frame:show', rect, displayId),
  hideFrame: () => ipcRenderer.send('frame:hide'),

  hideMain: () => ipcRenderer.send('window:hide'),
  showMain: () => ipcRenderer.send('window:show'),
  setBackgroundMode: (enabled) => ipcRenderer.invoke('window:set-background', enabled),

  log: (msg) => ipcRenderer.send('renderer:log', String(msg)),
  selftestDone: () => ipcRenderer.send('selftest:done'),

  onCommand: (cb) => {
    ipcRenderer.on('app-command', (_e, cmd) => cb(cmd));
  },

  // overlay 选区窗口
  overlayInit: (cb) => {
    ipcRenderer.on('overlay:init', (_e, data) => cb(data));
  },
  overlayDone: (rect) => ipcRenderer.send('overlay:done', rect),
  overlayCancel: () => ipcRenderer.send('overlay:cancel'),

  // 录制控制条窗口
  controlOnState: (cb) => {
    ipcRenderer.on('control:state', (_e, st) => cb(st));
  },
  controlStop: () => ipcRenderer.send('control:stop')
});
