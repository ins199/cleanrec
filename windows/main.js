const {
  app, BrowserWindow, ipcMain, desktopCapturer, screen, dialog, shell,
  clipboard, globalShortcut, nativeImage, Menu, session, Tray
} = require('electron');
const path = require('path');
const fs = require('fs');
const os = require('os');

let mainWindow = null;
let controlWindow = null;
let frameWindow = null;
let overlayWindow = null;
let overlayResolve = null;
let pendingCaptureSource = null;
let tray = null;
let isQuitting = false;
let backgroundMode = true;

const isSelfTest = process.argv.includes('--selftest');

// ---------- 设置 ----------

function settingsPath() {
  return path.join(app.getPath('userData'), 'settings.json');
}

function loadSettings() {
  try {
    return JSON.parse(fs.readFileSync(settingsPath(), 'utf8')) || {};
  } catch {
    return {};
  }
}

function saveSettings(patch) {
  const next = { ...loadSettings(), ...patch };
  try {
    fs.writeFileSync(settingsPath(), JSON.stringify(next, null, 2));
  } catch (e) {
    console.error('saveSettings failed:', e);
  }
  return next;
}

function saveDir() {
  const dir = loadSettings().saveDir || path.join(app.getPath('videos'), 'CleanRec');
  fs.mkdirSync(dir, { recursive: true });
  return dir;
}

function listRecent() {
  let names = [];
  try {
    names = fs.readdirSync(saveDir());
  } catch {
    return [];
  }
  const exts = new Set(['.mp4', '.webm', '.mov', '.png']);
  return names
    .filter((n) => exts.has(path.extname(n).toLowerCase()))
    .map((n) => {
      const full = path.join(saveDir(), n);
      let st = null;
      try { st = fs.statSync(full); } catch { return null; }
      return { name: n, path: full, size: st.size, mtime: st.mtimeMs };
    })
    .filter(Boolean)
    .sort((a, b) => b.mtime - a.mtime)
    .slice(0, 8);
}

function timestamp() {
  const d = new Date();
  const p = (n) => String(n).padStart(2, '0');
  return `${d.getFullYear()}${p(d.getMonth() + 1)}${p(d.getDate())}_${p(d.getHours())}${p(d.getMinutes())}${p(d.getSeconds())}`;
}

// ---------- 显示器 / 截图 ----------

function primaryDisplay() {
  return screen.getPrimaryDisplay();
}

function cursorDisplay() {
  return screen.getDisplayNearestPoint(screen.getCursorScreenPoint());
}

function displayInfo(d) {
  return {
    id: d.id,
    bounds: d.bounds,
    size: d.size,
    scaleFactor: d.scaleFactor,
    isPrimary: d.id === screen.getPrimaryDisplay().id
  };
}

function physicalSize(display) {
  return {
    width: Math.max(1, Math.round(display.size.width * display.scaleFactor)),
    height: Math.max(1, Math.round(display.size.height * display.scaleFactor))
  };
}

async function getScreenSource(display, thumbSize) {
  const size = thumbSize || physicalSize(display);
  const sources = await desktopCapturer.getSources({ types: ['screen'], thumbnailSize: size });
  let src = sources.find((s) => String(s.display_id) === String(display.id));
  if (!src) src = sources[0];
  if (!src) throw new Error('找不到可用的屏幕源');
  return src;
}

function selectAreaOverlay(dataUrl, display, mode = 'select') {
  return new Promise((resolve) => {
    const win = new BrowserWindow({
      x: display.bounds.x,
      y: display.bounds.y,
      width: display.bounds.width,
      height: display.bounds.height,
      frame: false,
      resizable: false,
      movable: false,
      minimizable: false,
      maximizable: false,
      fullscreenable: false,
      transparent: true,
      backgroundColor: '#00000000',
      hasShadow: false,
      alwaysOnTop: true,
      skipTaskbar: true,
      enableLargerThanScreen: true,
      webPreferences: {
        preload: path.join(__dirname, 'preload.js'),
        contextIsolation: true,
        sandbox: true
      }
    });
    win.setAlwaysOnTop(true, 'screen-saver');
    win.setBounds(display.bounds);
    overlayWindow = win;

    let finished = false;
    const finish = (result) => {
      if (finished) return;
      finished = true;
      overlayResolve = null;
      overlayWindow = null;
      if (!win.isDestroyed()) win.close();
      resolve(result);
    };
    overlayResolve = finish;

    win.on('closed', () => finish(null));
    win.loadFile(path.join(__dirname, 'renderer', 'overlay.html'));
    win.webContents.once('did-finish-load', () => {
      win.webContents.send('overlay:init', {
        dataUrl,
        width: display.bounds.width,
        height: display.bounds.height,
        scaleFactor: display.scaleFactor,
        mode
      });
      win.show();
      win.focus();
    });
  });
}

async function captureScreenshot(opts) {
  const { kind = 'fullscreen', sourceId = null, displayId = null } = opts || {};
  let display = null;
  if (displayId != null) {
    display = screen.getAllDisplays().find((d) => d.id === displayId) || null;
  }
  if (!display) display = kind === 'area' ? cursorDisplay() : primaryDisplay();
  const px = physicalSize(display);

  if (kind === 'fullscreen') {
    const src = await getScreenSource(display, px);
    const img = src.thumbnail;
    const size = img.getSize();
    return { dataUrl: img.toDataURL(), width: size.width, height: size.height };
  }

  if (kind === 'window') {
    const sources = await desktopCapturer.getSources({ types: ['window'], thumbnailSize: px });
    const src = sources.find((s) => s.id === sourceId);
    if (!src) throw new Error('找不到该窗口，请刷新后重试');
    const img = src.thumbnail;
    const size = img.getSize();
    return { dataUrl: img.toDataURL(), width: size.width, height: size.height };
  }

  if (kind === 'area') {
    const src = await getScreenSource(display, px);
    const fullDataUrl = src.thumbnail.toDataURL();
    // screenshot 模式：overlay 内自行裁剪 + 标注 + 导出 PNG
    const result = await selectAreaOverlay(fullDataUrl, display, 'screenshot');
    if (!result) return null;
    return {
      dataUrl: result.dataUrl,
      width: result.width,
      height: result.height,
      copyToClipboard: result.copyToClipboard !== false
    };
  }

  throw new Error('unknown screenshot kind: ' + kind);
}

// ---------- 倒计时浮层 ----------

function runCountdown(seconds) {
  return new Promise((resolve) => {
    const display = primaryDisplay();
    const win = new BrowserWindow({
      x: display.bounds.x,
      y: display.bounds.y,
      width: display.bounds.width,
      height: display.bounds.height,
      frame: false,
      resizable: false,
      movable: false,
      minimizable: false,
      maximizable: false,
      fullscreenable: false,
      transparent: true,
      backgroundColor: '#00000000',
      hasShadow: false,
      alwaysOnTop: true,
      skipTaskbar: true,
      focusable: false,
      enableLargerThanScreen: true,
      webPreferences: { contextIsolation: true }
    });
    win.setAlwaysOnTop(true, 'screen-saver');
    win.setIgnoreMouseEvents(true);
    win.setBounds(display.bounds);
    win.on('closed', () => resolve());
    win.loadFile(path.join(__dirname, 'renderer', 'countdown.html'), {
      query: { seconds: String(seconds || 3) }
    });
    win.webContents.once('did-finish-load', () => {
      if (!win.isDestroyed()) win.show();
    });
  });
}

// ---------- 录制选区高亮框 ----------

function showFrameWindow(rect, display) {
  closeFrameWindow();
  if (!rect || rect.width < 4 || rect.height < 4) return;
  const win = new BrowserWindow({
    x: Math.round(display.bounds.x + rect.x),
    y: Math.round(display.bounds.y + rect.y),
    width: Math.round(rect.width),
    height: Math.round(rect.height),
    frame: false,
    resizable: false,
    movable: false,
    minimizable: false,
    maximizable: false,
    fullscreenable: false,
    transparent: true,
    backgroundColor: '#00000000',
    hasShadow: false,
    alwaysOnTop: true,
    skipTaskbar: true,
    focusable: false,
    webPreferences: { contextIsolation: true }
  });
  win.setAlwaysOnTop(true, 'screen-saver');
  win.setIgnoreMouseEvents(true);
  win.setContentProtection(true);
  win.loadFile(path.join(__dirname, 'renderer', 'frame.html'));
  win.webContents.once('did-finish-load', () => {
    if (!win.isDestroyed()) win.showInactive();
  });
  frameWindow = win;
}

function closeFrameWindow() {
  if (frameWindow && !frameWindow.isDestroyed()) frameWindow.close();
  frameWindow = null;
}

// ---------- 录制控制条 ----------

function createControlWindow() {
  if (controlWindow && !controlWindow.isDestroyed()) return controlWindow;
  const display = primaryDisplay();
  const w = 300;
  const h = 56;
  const x = Math.round(display.bounds.x + (display.bounds.width - w) / 2);
  const y = Math.round(display.bounds.y + display.bounds.height - 100 - h);
  controlWindow = new BrowserWindow({
    x,
    y,
    width: w,
    height: h,
    frame: false,
    resizable: false,
    movable: true,
    minimizable: false,
    maximizable: false,
    fullscreenable: false,
    transparent: true,
    backgroundColor: '#00000000',
    hasShadow: false,
    alwaysOnTop: true,
    skipTaskbar: true,
    focusable: true,
    webPreferences: {
      preload: path.join(__dirname, 'preload.js'),
      contextIsolation: true,
      sandbox: true
    }
  });
  controlWindow.setAlwaysOnTop(true, 'screen-saver');
  controlWindow.setContentProtection(true);
  controlWindow.loadFile(path.join(__dirname, 'renderer', 'control.html'));
  controlWindow.on('closed', () => { controlWindow = null; });
  return controlWindow;
}

// ---------- 主窗口 ----------

function createMainWindow() {
  mainWindow = new BrowserWindow({
    width: 780,
    height: 860,
    minWidth: 720,
    minHeight: 620,
    title: 'CleanRec 录屏 · 截屏',
    show: false,
    autoHideMenuBar: true,
    backgroundColor: '#f5f5f7',
    webPreferences: {
      preload: path.join(__dirname, 'preload.js'),
      contextIsolation: true,
      nodeIntegration: false,
      sandbox: true
    }
  });
  mainWindow.once('ready-to-show', () => {
    if (!isSelfTest) mainWindow.show();
  });
  mainWindow.setSkipTaskbar(backgroundMode);
  mainWindow.on('close', (e) => {
    // 常驻后台：点关闭只是藏起来，缩到系统托盘
    if (backgroundMode && !isQuitting) {
      e.preventDefault();
      mainWindow.hide();
    }
  });
  mainWindow.loadFile(path.join(__dirname, 'renderer', 'index.html'));
  mainWindow.on('closed', () => { mainWindow = null; });
}

function showMainWindowNow() {
  if (!mainWindow || mainWindow.isDestroyed()) return;
  mainWindow.show();
  mainWindow.focus();
}

function createTray() {
  if (tray) return;
  try {
    let img = nativeImage.createFromPath(path.join(__dirname, 'assets', 'tray.png'));
    if (!img.isEmpty()) img = img.resize({ width: 16, height: 16 });
    tray = new Tray(img);
    tray.setToolTip('CleanRec 录屏 · 截屏');
    tray.setContextMenu(Menu.buildFromTemplate([
      { label: '显示主窗口', click: () => showMainWindowNow() },
      { type: 'separator' },
      { label: '开始 / 停止录制', click: () => sendCommand('toggle') },
      { label: '选区截屏', click: () => sendCommand('screenshot-area') },
      { type: 'separator' },
      { label: '退出 CleanRec', click: () => { isQuitting = true; app.quit(); } }
    ]));
    tray.on('click', () => showMainWindowNow());
  } catch (e) {
    console.error('createTray failed:', e);
  }
}

function sendCommand(cmd) {
  if (mainWindow && !mainWindow.isDestroyed()) {
    mainWindow.webContents.send('app-command', cmd);
  }
}

const DEFAULT_SHORTCUT = 'CommandOrControl+Shift+R';
const DEFAULT_SCREENSHOT_SHORTCUT = 'CommandOrControl+Shift+S';

function tryRegister(accelerator, handler) {
  if (!accelerator) return { ok: true };
  try {
    const ok = globalShortcut.register(accelerator, handler);
    if (!ok) return { ok: false, error: '快捷键已被系统或其他应用占用' };
    return { ok: true };
  } catch (e) {
    return { ok: false, error: String(e.message || e) };
  }
}

function applySavedShortcuts() {
  const s = loadSettings();
  globalShortcut.unregisterAll();
  const record = s.shortcut || DEFAULT_SHORTCUT;
  const shot = s.screenshotShortcut || DEFAULT_SCREENSHOT_SHORTCUT;
  const r1 = tryRegister(record, () => sendCommand('toggle'));
  if (!r1.ok) return r1;
  const r2 = tryRegister(shot, () => sendCommand('screenshot-area'));
  if (!r2.ok) return r2;
  return { ok: true };
}

// ---------- IPC ----------

ipcMain.handle('app:info', () => ({
  settings: loadSettings(),
  saveDir: saveDir(),
  defaultSaveDir: path.join(app.getPath('videos'), 'CleanRec'),
  recent: listRecent(),
  displays: screen.getAllDisplays().map(displayInfo),
  platform: process.platform,
  version: app.getVersion(),
  tmpDir: os.tmpdir(),
  selftest: isSelfTest
}));

ipcMain.handle('settings:save', (_e, patch) => {
  saveSettings(patch || {});
  return true;
});

ipcMain.handle('dir:choose', async () => {
  const res = await dialog.showOpenDialog(mainWindow, {
    title: '选择保存文件夹',
    defaultPath: saveDir(),
    properties: ['openDirectory', 'createDirectory']
  });
  if (res.canceled || !res.filePaths.length) return null;
  saveSettings({ saveDir: res.filePaths[0] });
  fs.mkdirSync(res.filePaths[0], { recursive: true });
  return res.filePaths[0];
});

ipcMain.handle('files:recent', () => listRecent());
ipcMain.handle('file:reveal', (_e, p) => shell.showItemInFolder(p));
ipcMain.handle('file:open', (_e, p) => shell.openPath(p));
ipcMain.handle('file:delete', async (_e, p) => {
  try {
    await shell.trashItem(p);
    return { ok: true };
  } catch (e) {
    return { ok: false, error: String(e.message || e) };
  }
});

ipcMain.handle('sources:list', async (_e, opts) => {
  const { types = ['screen', 'window'], thumbWidth = 320, thumbHeight = 180 } = opts || {};
  const sources = await desktopCapturer.getSources({
    types,
    thumbnailSize: { width: thumbWidth, height: thumbHeight },
    fetchWindowIcons: true
  });
  return sources.map((s) => ({
    id: s.id,
    name: s.name,
    display_id: s.display_id || '',
    thumbnail: s.thumbnail.toDataURL(),
    appIcon: s.appIcon ? s.appIcon.toDataURL() : null
  }));
});

ipcMain.handle('screenshot:capture', async (_e, opts) => {
  // 截屏时先把主窗口藏起来（不会弹到最前，也不会把自己截进画面），截完恢复
  const winVisible = !!(mainWindow && !mainWindow.isDestroyed() && mainWindow.isVisible());
  if (winVisible) mainWindow.hide();
  try {
    return await captureScreenshot(opts);
  } finally {
    if (winVisible && mainWindow && !mainWindow.isDestroyed()) {
      mainWindow.show();
      mainWindow.focus();
    }
  }
});

ipcMain.handle('overlay:select-area', async (_e, payload) => {
  const { displayId = null } = payload || {};
  let display = screen.getAllDisplays().find((d) => d.id === displayId) || null;
  if (!display) display = cursorDisplay();
  const px = physicalSize(display);
  const src = await getScreenSource(display, px);
  const dataUrl = src.thumbnail.toDataURL();
  const rect = await selectAreaOverlay(dataUrl, display);
  if (!rect) return null;
  return { ...rect, displayId: display.id };
});

ipcMain.handle('set-pending-source', async (_e, payload) => {
  const { sourceId, audio } = payload || {};
  const sources = await desktopCapturer.getSources({ types: ['screen', 'window'], thumbnailSize: { width: 64, height: 36 } });
  const src = sources.find((s) => s.id === sourceId);
  pendingCaptureSource = src ? { source: src, audio: !!audio } : null;
  return !!pendingCaptureSource;
});

ipcMain.handle('clear-pending-source', () => {
  pendingCaptureSource = null;
  return true;
});

ipcMain.handle('save:png', (_e, { dataUrl, name, dir, copyToClipboard = true }) => {
  const targetDir = dir || saveDir();
  fs.mkdirSync(targetDir, { recursive: true });
  const base = (name || `截屏_${timestamp()}`).replace(/\.png$/i, '');
  let file = path.join(targetDir, base + '.png');
  let i = 2;
  while (fs.existsSync(file)) {
    file = path.join(targetDir, `${base}_${i}.png`);
    i++;
  }
  const img = nativeImage.createFromDataURL(dataUrl);
  const png = img.toPNG();
  fs.writeFileSync(file, png);
  if (copyToClipboard) clipboard.writeImage(img);
  return { path: file, name: path.basename(file), size: png.length };
});

ipcMain.handle('save:blob', (_e, arrayBuffer, name, dir) => {
  const targetDir = dir || saveDir();
  fs.mkdirSync(targetDir, { recursive: true });
  let file = path.join(targetDir, name);
  const ext = path.extname(name);
  const stem = name.slice(0, name.length - ext.length);
  let i = 2;
  while (fs.existsSync(file)) {
    file = path.join(targetDir, `${stem}_${i}${ext}`);
    i++;
  }
  const buf = Buffer.from(arrayBuffer);
  fs.writeFileSync(file, buf);
  return { path: file, name: path.basename(file), size: buf.length };
});

ipcMain.handle('countdown:run', async (_e, seconds) => {
  await runCountdown(seconds || 3);
  return true;
});

ipcMain.handle('shortcut:set', (_e, payload) => {
  // payload 为空 = 临时注销（快捷键捕获期间用），不写入设置
  if (!payload) {
    globalShortcut.unregisterAll();
    return { ok: true };
  }
  const { kind = 'record', accelerator } = payload;
  const s = loadSettings();
  const recordAccel = kind === 'record' ? accelerator : (s.shortcut || DEFAULT_SHORTCUT);
  const shotAccel = kind === 'screenshot' ? accelerator : (s.screenshotShortcut || DEFAULT_SCREENSHOT_SHORTCUT);
  globalShortcut.unregisterAll();
  const r1 = tryRegister(recordAccel, () => sendCommand('toggle'));
  if (!r1.ok) {
    applySavedShortcuts();
    return r1;
  }
  const r2 = tryRegister(shotAccel, () => sendCommand('screenshot-area'));
  if (!r2.ok) {
    applySavedShortcuts();
    return r2;
  }
  if (kind === 'record') saveSettings({ shortcut: accelerator });
  else saveSettings({ screenshotShortcut: accelerator });
  return { ok: true };
});

ipcMain.handle('shortcut:reapply', () => applySavedShortcuts());

ipcMain.on('overlay:done', (_e, rect) => {
  const r = overlayResolve;
  if (r) r(rect);
});
ipcMain.on('overlay:cancel', () => {
  const r = overlayResolve;
  if (r) r(null);
});

ipcMain.on('control:show', () => {
  const w = createControlWindow();
  w.showInactive();
});
ipcMain.on('control:hide', () => {
  if (controlWindow && !controlWindow.isDestroyed()) controlWindow.hide();
});
ipcMain.on('control:state', (_e, st) => {
  if (controlWindow && !controlWindow.isDestroyed()) controlWindow.webContents.send('control:state', st);
});
ipcMain.on('control:stop', () => sendCommand('stop'));

ipcMain.on('frame:show', (_e, rect, displayId) => {
  const display = screen.getAllDisplays().find((d) => d.id === displayId) || primaryDisplay();
  showFrameWindow(rect, display);
});
ipcMain.on('frame:hide', () => closeFrameWindow());

ipcMain.on('window:hide', () => {
  if (mainWindow && !mainWindow.isDestroyed()) mainWindow.hide();
});
ipcMain.on('window:show', () => {
  if (mainWindow && !mainWindow.isDestroyed()) {
    mainWindow.show();
    mainWindow.focus();
  }
});

ipcMain.handle('window:set-background', (_e, enabled) => {
  backgroundMode = !!enabled;
  saveSettings({ backgroundMode });
  if (mainWindow && !mainWindow.isDestroyed()) mainWindow.setSkipTaskbar(backgroundMode);
  createTray();
  return backgroundMode;
});

ipcMain.on('renderer:log', (_e, msg) => console.log('[renderer]', msg));
ipcMain.on('selftest:done', () => app.quit());

// ---------- 生命周期 ----------

if (!app.requestSingleInstanceLock()) {
  app.quit();
} else {
  app.on('second-instance', () => {
    if (mainWindow && !mainWindow.isDestroyed()) {
      mainWindow.show();
      mainWindow.focus();
    }
  });

  app.whenReady().then(() => {
    if (process.platform !== 'darwin') Menu.setApplicationMenu(null);

    // getDisplayMedia 回退路径：用主进程选好的源 + 系统音频 loopback
    session.defaultSession.setDisplayMediaRequestHandler((request, callback) => {
      if (pendingCaptureSource && pendingCaptureSource.source) {
        callback({
          video: pendingCaptureSource.source,
          audio: pendingCaptureSource.audio ? 'loopback' : undefined
        });
      } else {
        callback({});
      }
    }, { useSystemPicker: false });

    backgroundMode = loadSettings().backgroundMode !== false;
    createMainWindow();
    createTray();

    if (!applySavedShortcuts().ok) {
      // 已保存的快捷键不可用（被占用等），回退默认
      saveSettings({ shortcut: DEFAULT_SHORTCUT, screenshotShortcut: DEFAULT_SCREENSHOT_SHORTCUT });
      applySavedShortcuts();
    }

    app.on('activate', () => {
      if (BrowserWindow.getAllWindows().length === 0) createMainWindow();
    });
  });

  app.on('before-quit', () => {
    isQuitting = true;
  });

  app.on('will-quit', () => {
    globalShortcut.unregisterAll();
  });

  app.on('window-all-closed', () => {
    if (process.platform !== 'darwin' && !backgroundMode) app.quit();
  });
}
