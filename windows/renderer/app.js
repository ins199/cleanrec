/* global cleanrec */
const api = window.cleanrec;

const DEFAULTS = {
  mode: 'fullscreen',
  systemAudio: true,
  microphone: false,
  fps: 30,
  countdown: true,
  saveDir: '',
  shortcut: 'CommandOrControl+Shift+R',
  screenshotShortcut: 'CommandOrControl+Shift+S',
  backgroundMode: true
};

const DEFAULT_SHORTCUT = 'CommandOrControl+Shift+R';
const DEFAULT_SCREENSHOT_SHORTCUT = 'CommandOrControl+Shift+S';
let shortcutCapture = null; // { kind: 'record' | 'screenshot' } | null

const state = {
  info: null,
  settings: { ...DEFAULTS },
  phase: 'idle', // idle | countdown | recording | stopping
  recording: null,
  elapsedTimer: null,
  lastElapsed: 0,
  startedAt: 0,
  pickedSource: null, // 选中的窗口源（录制或截屏共用）
  pickerIntent: 'record' // record | screenshot
};

const $ = (sel) => document.querySelector(sel);
const $$ = (sel) => Array.from(document.querySelectorAll(sel));

// ---------- 小工具 ----------

function fmtSize(bytes) {
  if (bytes == null) return '';
  if (bytes < 1024) return bytes + ' B';
  if (bytes < 1024 * 1024) return (bytes / 1024).toFixed(1) + ' KB';
  return (bytes / 1024 / 1024).toFixed(1) + ' MB';
}

function fmtTime(sec) {
  const t = Math.max(0, Math.floor(sec));
  const h = Math.floor(t / 3600);
  const m = Math.floor((t % 3600) / 60);
  const s = t % 60;
  const p = (n) => String(n).padStart(2, '0');
  return h > 0 ? `${h}:${p(m)}:${p(s)}` : `${p(m)}:${p(s)}`;
}

function fmtDate(ms) {
  const d = new Date(ms);
  const p = (n) => String(n).padStart(2, '0');
  return `${p(d.getMonth() + 1)}-${p(d.getDate())} ${p(d.getHours())}:${p(d.getMinutes())}`;
}

function stamp() {
  const d = new Date();
  const p = (n) => String(n).padStart(2, '0');
  return `${d.getFullYear()}${p(d.getMonth() + 1)}${p(d.getDate())}_${p(d.getHours())}${p(d.getMinutes())}${p(d.getSeconds())}`;
}

function prettyAccel(accel) {
  if (!accel) return '未设置';
  const isMac = state.info && state.info.platform === 'darwin';
  return String(accel)
    .split('+')
    .map((p) => {
      if (p === 'CommandOrControl') return isMac ? '⌘' : 'Ctrl';
      if (p === 'Control') return isMac ? '⌃' : 'Ctrl';
      if (p === 'Shift') return isMac ? '⇧' : 'Shift';
      if (p === 'Alt') return isMac ? '⌥' : 'Alt';
      if (p === 'Super') return 'Win';
      return p;
    })
    .join(isMac ? '' : '+');
}

function accelFromEvent(e) {
  const mods = [];
  if (e.ctrlKey || e.metaKey) mods.push('CommandOrControl');
  if (e.altKey) mods.push('Alt');
  if (e.shiftKey) mods.push('Shift');
  if (mods.length === 0) return null;

  let key = null;
  const code = e.code || '';
  if (code.startsWith('Key')) key = code.slice(3);
  else if (code.startsWith('Digit')) key = code.slice(5);
  else if (/^F\d{1,2}$/.test(code)) key = code;
  else {
    const map = {
      Space: 'Space', Enter: 'Enter', NumpadEnter: 'Enter', Tab: 'Tab', Backspace: 'Backspace',
      Delete: 'Delete', ArrowUp: 'Up', ArrowDown: 'Down', ArrowLeft: 'Left', ArrowRight: 'Right',
      Minus: '-', Equal: '=', Comma: ',', Period: '.', Slash: '/', Semicolon: ';', Quote: "'",
      BracketLeft: '[', BracketRight: ']', Backslash: '\\', Backquote: '`'
    };
    key = map[code] || null;
  }
  if (!key) return null;
  return mods.join('+') + '+' + key;
}

// ---------- 初始化 ----------

async function init() {
  const info = await api.appInfo();
  state.info = info;
  state.settings = { ...DEFAULTS, ...(info.settings || {}) };
  if (!state.settings.saveDir) state.settings.saveDir = info.saveDir;
  applySettings();
  renderRecent(info.recent);
  bindEvents();
  api.onCommand(handleCommand);
  api.setBackgroundMode(state.settings.backgroundMode !== false);
  if (info.selftest) runSelfTest();
}

function persist(patch) {
  Object.assign(state.settings, patch);
  api.saveSettings(patch);
}

function applySettings() {
  const s = state.settings;
  $$('.mode-card').forEach((el) => {
    el.classList.toggle('active', el.dataset.mode === s.mode);
  });
  $('#opt-systemAudio').checked = !!s.systemAudio;
  $('#opt-microphone').checked = !!s.microphone;
  $('#opt-countdown').checked = !!s.countdown;
  $$('#seg-fps button').forEach((el) => {
    el.classList.toggle('active', Number(el.dataset.v) === Number(s.fps));
  });
  $('#save-dir').textContent = state.info ? state.info.saveDir : s.saveDir;
  if (!shortcutCapture) {
    const recordPretty = prettyAccel(s.shortcut);
    $('#btn-shortcut').textContent = recordPretty;
    $('#kbd-shortcut').textContent = recordPretty;
    $('#sub-shortcut').textContent = recordPretty;
    $('#btn-shortcut-shot').textContent = prettyAccel(s.screenshotShortcut);
  }
  $('#btn-shortcut-reset').classList.toggle('hidden', s.shortcut === DEFAULT_SHORTCUT);
  $('#btn-shot-shortcut-reset').classList.toggle('hidden', s.screenshotShortcut === DEFAULT_SCREENSHOT_SHORTCUT);
  $('#opt-background').checked = s.backgroundMode !== false;
  $('#window-row').classList.toggle('hidden', s.mode !== 'window');
  renderWindowRow();
  renderPhase();
}

function bindEvents() {
  $$('.mode-card').forEach((el) => {
    el.addEventListener('click', () => {
      persist({ mode: el.dataset.mode });
      applySettings();
    });
  });

  $('#opt-systemAudio').addEventListener('change', (e) => persist({ systemAudio: e.target.checked }));
  $('#opt-microphone').addEventListener('change', (e) => persist({ microphone: e.target.checked }));
  $('#opt-countdown').addEventListener('change', (e) => persist({ countdown: e.target.checked }));
  $('#opt-background').addEventListener('change', (e) => {
    persist({ backgroundMode: e.target.checked });
    api.setBackgroundMode(e.target.checked);
  });

  $$('#seg-fps button').forEach((el) => {
    el.addEventListener('click', () => {
      persist({ fps: Number(el.dataset.v) });
      applySettings();
    });
  });

  $('#btn-choose-dir').addEventListener('click', async () => {
    const dir = await api.chooseDir();
    if (dir) {
      state.info.saveDir = dir;
      state.info.recent = await api.recentFiles();
      applySettings();
      renderRecent(state.info.recent);
    }
  });

  $('#btn-start').addEventListener('click', () => {
    if (state.phase === 'idle') startRecording();
    else if (state.phase === 'recording') stopRecording();
  });

  $$('.shot-row [data-shot]').forEach((el) => {
    el.addEventListener('click', () => takeScreenshot(el.dataset.shot));
  });

  $('#btn-pick-window').addEventListener('click', () => openPicker('record'));
  $('#btn-open-dir').addEventListener('click', () => api.openFile(state.info.saveDir));
  $('#btn-shortcut').addEventListener('click', () => beginShortcutCapture('record'));
  $('#btn-shortcut-reset').addEventListener('click', () => {
    if (shortcutCapture) return;
    changeShortcut('record', DEFAULT_SHORTCUT);
  });
  $('#btn-shortcut-shot').addEventListener('click', () => beginShortcutCapture('screenshot'));
  $('#btn-shot-shortcut-reset').addEventListener('click', () => {
    if (shortcutCapture) return;
    changeShortcut('screenshot', DEFAULT_SCREENSHOT_SHORTCUT);
  });

  $('#picker-cancel').addEventListener('click', closePicker);
  $('#picker-refresh').addEventListener('click', loadPickerSources);
  $('#picker-confirm').addEventListener('click', confirmPicker);

  document.addEventListener('keydown', (e) => {
    if (shortcutCapture) {
      e.preventDefault();
      e.stopPropagation();
      if (e.key === 'Escape') {
        endShortcutCapture(null);
        return;
      }
      if (['Control', 'Shift', 'Alt', 'Meta'].includes(e.key)) return;
      const accel = accelFromEvent(e);
      if (!accel) {
        shortcutButton(shortcutCapture.kind).textContent = '需包含 Ctrl / Alt / Shift …';
        return;
      }
      endShortcutCapture(accel);
      return;
    }
    if (e.key === 'Escape' && !$('#picker-modal').classList.contains('hidden')) closePicker();
  });
}

// ---------- 快捷键设置 ----------

function shortcutButton(kind) {
  return kind === 'record' ? $('#btn-shortcut') : $('#btn-shortcut-shot');
}

async function beginShortcutCapture(kind) {
  if (shortcutCapture) return;
  shortcutCapture = { kind };
  const btn = shortcutButton(kind);
  btn.textContent = '请按下新快捷键…（Esc 取消）';
  btn.classList.add('capturing');
  // 先临时注销全局快捷键，避免按到旧组合时误触发
  await api.setShortcut(null);
}

async function endShortcutCapture(accel) {
  const kind = shortcutCapture ? shortcutCapture.kind : 'record';
  shortcutButton(kind).classList.remove('capturing');
  shortcutCapture = null;
  if (accel) {
    await changeShortcut(kind, accel);
  } else {
    await api.reapplyShortcuts();
    applySettings();
  }
}

async function changeShortcut(kind, accel) {
  const res = await api.setShortcut({ kind, accelerator: accel });
  if (res && res.ok) {
    persist(kind === 'record' ? { shortcut: accel } : { screenshotShortcut: accel });
    showBanner('success', '快捷键已更新', prettyAccel(accel));
  } else {
    showBanner('error', '快捷键不可用', (res && res.error) || '注册失败');
    await api.reapplyShortcuts();
  }
  applySettings();
}

// ---------- 阶段 / 按钮 ----------

function renderPhase() {
  const badge = $('#phase-badge');
  const btn = $('#btn-start');
  const label = $('#start-label');
  const phase = state.phase;

  btn.classList.toggle('recording', phase === 'recording');
  btn.disabled = phase === 'countdown' || phase === 'stopping';

  if (phase === 'idle') {
    const needPick = state.settings.mode === 'window' && !state.pickedSource;
    label.textContent = needPick ? '选择窗口并开始录制' : '开始录制';
    badge.classList.add('hidden');
  } else if (phase === 'countdown') {
    label.textContent = '即将开始…';
    badge.textContent = '准备中…';
    badge.classList.remove('hidden');
  } else if (phase === 'recording') {
    label.textContent = '停止录制';
    badge.textContent = `录制中 ${fmtTime(state.lastElapsed)}`;
    badge.classList.remove('hidden');
  } else if (phase === 'stopping') {
    label.textContent = '正在保存…';
    badge.textContent = '保存中…';
    badge.classList.remove('hidden');
  }
}

// ---------- 窗口选择器 ----------

function renderWindowRow() {
  const nameEl = $('#window-name');
  const btn = $('#btn-pick-window');
  if (state.pickedSource) {
    nameEl.textContent = state.pickedSource.name;
    btn.textContent = '更换窗口…';
  } else {
    nameEl.textContent = '还没有选择窗口';
    btn.textContent = '选择窗口…';
  }
}

async function openPicker(intent) {
  state.pickerIntent = intent;
  state.pickedSource = null;
  const modal = $('#picker-modal');
  modal.classList.remove('hidden');
  $('#picker-title').textContent = intent === 'screenshot' ? '选择要截屏的窗口' : '选择要录制的窗口';
  $('#picker-confirm').textContent = intent === 'screenshot' ? '截屏此窗口' : '开始录制';
  $('#picker-hint').textContent = intent === 'screenshot' ? '选中后点「截屏此窗口」' : '选中后点「开始录制」';
  $('#picker-confirm').disabled = true;
  await loadPickerSources();
}

function closePicker() {
  $('#picker-modal').classList.add('hidden');
  state.pickedSource = null;
  renderWindowRow();
  renderPhase();
}

async function loadPickerSources() {
  const list = $('#picker-list');
  list.innerHTML = '<div class="picker-empty">正在查找可录制的窗口…</div>';
  try {
    const sources = await api.listSources({ types: ['window'], thumbWidth: 480, thumbHeight: 270 });
    const filtered = sources.filter((s) => {
      const n = (s.name || '').trim();
      if (!n) return false;
      if (n.includes('CleanRec 录屏')) return false;
      return true;
    });
    if (filtered.length === 0) {
      list.innerHTML = '<div class="picker-empty">没有找到可录制的窗口</div>';
      return;
    }
    renderPicker(filtered);
  } catch (e) {
    list.innerHTML = `<div class="picker-empty">获取窗口列表失败：${String(e.message || e)}</div>`;
  }
}

function renderPicker(sources) {
  const list = $('#picker-list');
  list.innerHTML = '';
  for (const s of sources) {
    const row = document.createElement('div');
    row.className = 'picker-row';

    const img = document.createElement('img');
    img.className = 'thumb';
    img.src = s.thumbnail;
    img.alt = '';

    const info = document.createElement('div');
    info.className = 'info';
    const name = document.createElement('div');
    name.textContent = s.name;
    const sub = document.createElement('span');
    sub.textContent = s.appIcon ? '应用窗口' : '窗口';
    info.append(name, sub);

    const check = document.createElement('span');
    check.className = 'check';
    check.textContent = '';

    row.append(img, info, check);

    row.addEventListener('click', () => {
      state.pickedSource = { id: s.id, name: s.name };
      $$('#picker-list .picker-row').forEach((el) => {
        el.classList.remove('active');
        el.querySelector('.check').textContent = '';
      });
      row.classList.add('active');
      check.textContent = '✓';
      $('#picker-confirm').disabled = false;
    });

    list.append(row);
  }
}

function confirmPicker() {
  if (!state.pickedSource) return;
  const intent = state.pickerIntent;
  const picked = state.pickedSource;
  $('#picker-modal').classList.add('hidden');
  if (intent === 'screenshot') {
    state.pickedSource = null;
    const sourceId = picked.id;
    runWindowScreenshot(sourceId);
  } else {
    renderWindowRow();
    renderPhase();
    startRecording();
  }
}

// ---------- 提示条 ----------

function showBanner(type, title, detail, filePath) {
  const area = $('#banner-area');
  const div = document.createElement('div');
  div.className = `banner ${type}`;

  const wrap = document.createElement('div');
  wrap.className = 'banner-text';
  const t = document.createElement('strong');
  t.textContent = title;
  const d = document.createElement('span');
  d.textContent = detail || '';
  wrap.append(t, d);
  div.append(wrap);

  if (filePath) {
    const openBtn = document.createElement('button');
    openBtn.className = 'btn ghost sm';
    openBtn.textContent = '打开';
    openBtn.addEventListener('click', () => api.openFile(filePath));
    const revealBtn = document.createElement('button');
    revealBtn.className = 'btn ghost sm';
    revealBtn.textContent = '在文件夹中显示';
    revealBtn.addEventListener('click', () => api.reveal(filePath));
    div.append(openBtn, revealBtn);
  }

  const close = document.createElement('button');
  close.className = 'banner-x';
  close.textContent = '×';
  close.addEventListener('click', () => div.remove());
  div.append(close);

  area.append(div);
}

function hideBanners() {
  $('#banner-area').innerHTML = '';
}

// ---------- 最近文件 ----------

async function refreshRecent() {
  try {
    renderRecent(await api.recentFiles());
  } catch (e) {
    console.error(e);
  }
}

function renderRecent(files) {
  const section = $('#recent-section');
  const list = $('#recent-list');
  if (!files || files.length === 0) {
    section.classList.add('hidden');
    return;
  }
  section.classList.remove('hidden');
  list.innerHTML = '';
  for (const f of files) {
    const row = document.createElement('div');
    row.className = 'recent-row';

    const icon = document.createElement('span');
    icon.className = 'recent-icon';
    icon.textContent = f.name.toLowerCase().endsWith('.png') ? '🖼' : '🎬';

    const nameWrap = document.createElement('div');
    nameWrap.className = 'recent-name';
    const name = document.createElement('div');
    name.textContent = f.name;
    const meta = document.createElement('span');
    meta.textContent = `${fmtSize(f.size)} · ${fmtDate(f.mtime)}`;
    nameWrap.append(name, meta);

    const play = document.createElement('button');
    play.className = 'btn ghost sm';
    play.textContent = '打开';
    play.addEventListener('click', () => api.openFile(f.path));

    const reveal = document.createElement('button');
    reveal.className = 'btn ghost sm';
    reveal.textContent = '文件夹';
    reveal.addEventListener('click', () => api.reveal(f.path));

    const del = document.createElement('button');
    del.className = 'btn ghost sm';
    del.textContent = '删除';
    del.title = '移到回收站';
    del.addEventListener('click', async () => {
      const res = await api.deleteFile(f.path);
      if (res && res.ok) await refreshRecent();
      else showBanner('error', '删除失败', (res && res.error) || '');
    });

    row.append(icon, nameWrap, play, reveal, del);
    list.append(row);
  }
}

// ---------- 录制 ----------

function handleCommand(cmd) {
  if (cmd === 'toggle') {
    if (state.phase === 'idle') startRecording();
    else if (state.phase === 'recording') stopRecording();
  } else if (cmd === 'stop') {
    stopRecording();
  } else if (cmd === 'screenshot-area') {
    if (state.phase === 'idle') takeScreenshot('area');
  }
}

function pickMime(skipMp4) {
  let candidates = [
    ['video/mp4;codecs=avc1.42E01E,mp4a.40.2', 'mp4'],
    ['video/mp4;codecs=avc1', 'mp4'],
    ['video/webm;codecs=vp9,opus', 'webm'],
    ['video/webm;codecs=vp8,opus', 'webm'],
    ['video/webm', 'webm']
  ];
  if (skipMp4) candidates = candidates.filter(([, ext]) => ext !== 'mp4');
  if (typeof MediaRecorder === 'undefined') return { mime: '', ext: 'webm' };
  for (const [mime, ext] of candidates) {
    try {
      if (MediaRecorder.isTypeSupported(mime)) return { mime, ext };
    } catch (e) {
      /* ignore */
    }
  }
  return { mime: '', ext: 'webm' };
}

// 有些环境 isTypeSupported 返回 true 但编码器实际不可用（如高分辨率 H.264），
// 用一个小画布录 0.3 秒探针确认真的能出数据。
function probeMime(mime) {
  return new Promise((resolve) => {
    let canvas;
    let rec;
    try {
      canvas = document.createElement('canvas');
      canvas.width = 640;
      canvas.height = 360;
      const ctx = canvas.getContext('2d');
      ctx.fillStyle = '#223344';
      ctx.fillRect(0, 0, 640, 360);
      const stream = canvas.captureStream(15);
      rec = new MediaRecorder(stream, { mimeType: mime });
      let got = 0;
      rec.ondataavailable = (e) => {
        if (e.data) got += e.data.size;
      };
      rec.onerror = () => {
        stream.getTracks().forEach((t) => t.stop());
        resolve(false);
      };
      rec.onstop = () => {
        stream.getTracks().forEach((t) => t.stop());
        resolve(got > 0);
      };
      rec.start();
      ctx.fillStyle = '#445566';
      ctx.fillRect(0, 0, 320, 360);
      setTimeout(() => {
        try {
          if (rec.state !== 'inactive') rec.stop();
          else resolve(got > 0);
        } catch (e) {
          resolve(false);
        }
      }, 350);
    } catch (e) {
      resolve(false);
    }
  });
}

async function chooseRecordingFormat() {
  const preferred = pickMime(false);
  if (!preferred.ext.startsWith('mp4')) return preferred;
  const ok = await probeMime(preferred.mime);
  if (ok) return preferred;
  return pickMime(true);
}

function getUserMediaLegacy(sourceId, { audio, fps }) {
  const video = {
    mandatory: {
      chromeMediaSource: 'desktop',
      chromeMediaSourceId: sourceId,
      maxFrameRate: fps
    }
  };
  const audioConstraint = audio
    ? { mandatory: { chromeMediaSource: 'desktop', chromeMediaSourceId: sourceId } }
    : false;
  return navigator.mediaDevices.getUserMedia({ audio: audioConstraint, video });
}

async function captureDesktopStream(sourceId, { systemAudio, fps }) {
  // 1) 传统 desktop 约束（Windows 上可同时录系统声音）
  try {
    return await getUserMediaLegacy(sourceId, { audio: systemAudio, fps });
  } catch (e1) {
    // 2) 不带声音再试
    if (systemAudio) {
      try {
        return await getUserMediaLegacy(sourceId, { audio: false, fps });
      } catch (e2) {
        /* fallthrough */
      }
    }
    // 3) getDisplayMedia + 主进程预选源
    await api.setPendingSource({ sourceId, audio: systemAudio });
    try {
      const stream = await navigator.mediaDevices.getDisplayMedia({
        audio: systemAudio,
        video: true
      });
      await api.clearPendingSource();
      return stream;
    } catch (e3) {
      await api.clearPendingSource();
      throw e1;
    }
  }
}

function waitFor(cond, timeoutMs) {
  return new Promise((resolve, reject) => {
    const start = Date.now();
    const tick = () => {
      if (cond()) return resolve(true);
      if (Date.now() - start > timeoutMs) return reject(new Error('等待超时'));
      setTimeout(tick, 30);
    };
    tick();
  });
}

async function startRecording() {
  if (state.phase !== 'idle') return;
  hideBanners();
  const s = state.settings;

  let sourceId = null;
  let display = null;
  let areaRect = null;

  try {
    if (s.mode === 'fullscreen') {
      const info = await api.appInfo();
      display = info.displays.find((d) => d.isPrimary) || info.displays[0];
      const sources = await api.listSources({ types: ['screen'], thumbWidth: 64, thumbHeight: 36 });
      const src = sources.find((x) => String(x.display_id) === String(display.id)) || sources[0];
      if (!src) throw new Error('找不到可录制的屏幕');
      sourceId = src.id;
    } else if (s.mode === 'window') {
      if (!state.pickedSource) {
        await openPicker('record');
        return;
      }
      sourceId = state.pickedSource.id;
    } else if (s.mode === 'area') {
      const info = await api.appInfo();
      display = info.displays.find((d) => d.isPrimary) || info.displays[0];
      const sel = await api.selectArea(display.id);
      if (!sel) return;
      areaRect = { x: sel.x, y: sel.y, width: sel.width, height: sel.height };
      if (areaRect.width < 16 || areaRect.height < 16) return;
      api.showFrame(areaRect, display.id);
      const sources = await api.listSources({ types: ['screen'], thumbWidth: 64, thumbHeight: 36 });
      const src = sources.find((x) => String(x.display_id) === String(display.id)) || sources[0];
      if (!src) throw new Error('找不到可录制的屏幕');
      sourceId = src.id;
    }
  } catch (e) {
    api.hideFrame();
    showBanner('error', '准备录制失败', String(e.message || e));
    return;
  }

  if (s.countdown) {
    state.phase = 'countdown';
    renderPhase();
    await api.runCountdown(3);
  }

  state.phase = 'recording';
  renderPhase();
  api.hideMain();

  try {
    await beginCapture({ sourceId, areaRect, display });
  } catch (e) {
    console.error(e);
    cleanupAfterFailure();
    showBanner('error', '启动录制失败', String(e.message || e));
  }
}

function cleanupAfterFailure() {
  stopElapsedTimer();
  const rec = state.recording;
  if (rec) {
    try { rec.recorder && rec.recorder.state !== 'inactive' && rec.recorder.stop(); } catch (e) {}
    rec.sysStream && rec.sysStream.getTracks().forEach((t) => t.stop());
    rec.micStream && rec.micStream.getTracks().forEach((t) => t.stop());
    rec.finalStream && rec.finalStream.getTracks().forEach((t) => t.stop());
    if (rec.raf) cancelAnimationFrame(rec.raf);
    if (rec.audioCtx) { try { rec.audioCtx.close(); } catch (e) {} }
  }
  state.recording = null;
  state.phase = 'idle';
  api.hideControl();
  api.hideFrame();
  api.showMain();
  renderPhase();
}

async function beginCapture({ sourceId, areaRect, display }) {
  const s = state.settings;
  const fps = Number(s.fps) || 30;

  let sysStream = null;
  let audioWarn = false;
  try {
    sysStream = await captureDesktopStream(sourceId, { systemAudio: s.systemAudio, fps });
    if (s.systemAudio && sysStream.getAudioTracks().length === 0) audioWarn = true;
  } catch (e) {
    if (s.systemAudio) {
      sysStream = await captureDesktopStream(sourceId, { systemAudio: false, fps });
      audioWarn = true;
    } else {
      throw e;
    }
  }

  const videoTrack = sysStream.getVideoTracks()[0];
  if (!videoTrack) throw new Error('没有拿到视频轨道');

  let micStream = null;
  let micTracks = [];
  if (s.microphone) {
    try {
      micStream = await navigator.mediaDevices.getUserMedia({
        audio: { echoCancellation: true, noiseSuppression: true }
      });
      micTracks = micStream.getAudioTracks();
    } catch (e) {
      showBanner('error', '麦克风不可用', String(e.message || e));
    }
  }

  // 混音：系统声音 + 麦克风 → 一条音轨
  const allAudio = [...sysStream.getAudioTracks(), ...micTracks];
  let audioCtx = null;
  let finalAudioTracks = [];
  if (allAudio.length === 1) {
    finalAudioTracks = allAudio;
  } else if (allAudio.length > 1) {
    audioCtx = new AudioContext();
    const dest = audioCtx.createMediaStreamDestination();
    for (const t of allAudio) {
      const srcNode = audioCtx.createMediaStreamSource(new MediaStream([t]));
      srcNode.connect(dest);
    }
    finalAudioTracks = [dest.stream.getAudioTracks()[0]];
  }

  // 视频轨：选区走 canvas 裁剪
  let finalVideoTrack = videoTrack;
  let cropVideo = null;
  let canvas = null;
  let raf = null;
  if (areaRect) {
    cropVideo = document.createElement('video');
    cropVideo.muted = true;
    cropVideo.srcObject = new MediaStream([videoTrack]);
    await cropVideo.play();
    await waitFor(() => cropVideo.videoWidth > 0, 3000);

    const videoW = cropVideo.videoWidth;
    const videoH = cropVideo.videoHeight;
    const scaleX = videoW / display.bounds.width;
    const scaleY = videoH / display.bounds.height;
    const outW = Math.max(2, Math.round((areaRect.width * scaleX) / 2) * 2);
    const outH = Math.max(2, Math.round((areaRect.height * scaleY) / 2) * 2);

    canvas = document.createElement('canvas');
    canvas.width = outW;
    canvas.height = outH;
    const ctx = canvas.getContext('2d');
    const sx = areaRect.x * scaleX;
    const sy = areaRect.y * scaleY;
    const sw = areaRect.width * scaleX;
    const sh = areaRect.height * scaleY;

    const draw = () => {
      if (!state.recording || state.recording.recorder.state === 'inactive') return;
      try {
        ctx.drawImage(cropVideo, sx, sy, sw, sh, 0, 0, outW, outH);
      } catch (e) { /* ignore */ }
      raf = requestAnimationFrame(draw);
    };
    draw();
    const cropped = canvas.captureStream(fps);
    finalVideoTrack = cropped.getVideoTracks()[0];
  }

  const stream = new MediaStream([finalVideoTrack, ...finalAudioTracks]);
  let { mime, ext } = await chooseRecordingFormat();
  // H.264 编码器有分辨率上限（常见 4096×2304），超了改用 WebM
  const vs = finalVideoTrack.getSettings ? finalVideoTrack.getSettings() : {};
  if (mime.startsWith('video/mp4') && ((vs.width || 0) > 4096 || (vs.height || 0) > 2304)) {
    const alt = pickMime(true);
    mime = alt.mime;
    ext = alt.ext;
  }
  const options = { videoBitsPerSecond: 6_000_000, audioBitsPerSecond: 128_000 };
  if (mime) options.mimeType = mime;

  let recorder;
  try {
    recorder = new MediaRecorder(stream, options);
  } catch (e) {
    // 某些环境不接受 bitrate 选项，退回默认
    recorder = new MediaRecorder(stream, mime ? { mimeType: mime } : undefined);
  }

  const chunks = [];
  recorder.ondataavailable = (e) => {
    if (e.data && e.data.size > 0) chunks.push(e.data);
  };
  recorder.onerror = (e) => {
    console.error('MediaRecorder error', e.error || e);
    if (state.phase === 'recording' || state.phase === 'stopping') {
      showBanner('error', '录制出错', e.error ? `${e.error.name}: ${e.error.message}` : '未知错误');
    }
  };
  recorder.onstop = () => {
    finishRecording({ chunks, mime, ext, sysStream, micStream, stream, audioCtx, cropVideo, raf });
  };

  state.recording = { recorder, sysStream, micStream, finalStream: stream, audioCtx, cropVideo, canvas, raf };
  state.startedAt = Date.now();
  state.lastElapsed = 0;
  recorder.start(1000);

  stopElapsedTimer();
  state.elapsedTimer = setInterval(() => {
    state.lastElapsed = (Date.now() - state.startedAt) / 1000;
    api.controlState({ elapsed: state.lastElapsed, recording: true });
    renderPhase();
  }, 250);

  api.showControl();
  api.controlState({ elapsed: 0, recording: true });
  if (audioWarn) {
    showBanner('info', '系统声音不可用', '本次录制无系统声音（麦克风不受影响）');
  }
}

function stopRecording() {
  if (state.phase !== 'recording') return;
  state.phase = 'stopping';
  renderPhase();
  api.controlState({ elapsed: state.lastElapsed, recording: true, stopping: true });
  try {
    state.recording.recorder.stop();
  } catch (e) {
    console.error(e);
    cleanupAfterFailure();
  }
}

async function finishRecording({ chunks, mime, ext, sysStream, micStream, stream, audioCtx, cropVideo, raf }) {
  stopElapsedTimer();
  if (raf) cancelAnimationFrame(raf);
  try { cropVideo && cropVideo.pause(); } catch (e) {}
  [sysStream, micStream, stream].forEach((st) => {
    if (st) st.getTracks().forEach((t) => t.stop());
  });
  if (audioCtx) {
    try { audioCtx.close(); } catch (e) {}
  }

  state.recording = null;
  state.phase = 'idle';
  api.hideControl();
  api.hideFrame();
  api.showMain();

  try {
    const blob = new Blob(chunks, { type: mime || 'video/webm' });
    const buf = await blob.arrayBuffer();
    const name = `录屏_${stamp()}.${ext}`;
    const res = await api.saveBlob(buf, name);
    showBanner('success', '录制完成', `${res.name} · ${fmtSize(res.size)}`, res.path);
    await refreshRecent();
  } catch (e) {
    showBanner('error', '保存失败', String(e.message || e));
  }
  renderPhase();
}

function stopElapsedTimer() {
  if (state.elapsedTimer) {
    clearInterval(state.elapsedTimer);
    state.elapsedTimer = null;
  }
}

// ---------- 截屏 ----------

async function takeScreenshot(kind) {
  if (state.phase !== 'idle') {
    showBanner('error', '正在录制中', '录制时不能截屏');
    return;
  }
  hideBanners();
  try {
    if (kind === 'window') {
      if (!state.pickedSource) {
        await openPicker('screenshot');
        return;
      }
      await runWindowScreenshot(state.pickedSource.id);
      return;
    }
    const shot = await api.captureScreenshot({ kind });
    if (!shot) return;
    await finalizeScreenshot(shot);
  } catch (e) {
    showBanner('error', '截屏失败', String(e.message || e));
  }
}

async function runWindowScreenshot(sourceId) {
  try {
    const shot = await api.captureScreenshot({ kind: 'window', sourceId });
    if (!shot) return;
    await finalizeScreenshot(shot);
  } catch (e) {
    showBanner('error', '截屏失败', String(e.message || e));
  }
}

async function finalizeScreenshot(shot) {
  const copy = shot.copyToClipboard !== false;
  const res = await api.savePng({
    dataUrl: shot.dataUrl,
    name: `截屏_${stamp()}`,
    copyToClipboard: copy
  });
  showBanner(
    'success',
    copy ? '截屏完成，已复制到剪贴板' : '截屏已保存',
    `${res.name} · ${fmtSize(res.size)}`,
    res.path
  );
  await refreshRecent();
}

// ---------- 自测 ----------

function selftestRecord(stream, mime) {
  return new Promise((resolve) => {
    const chunks = [];
    let rec;
    try {
      rec = new MediaRecorder(stream, { mimeType: mime });
    } catch (e) {
      api.log('SELFTEST recorder ctor error: ' + (e.message || e));
      resolve(new ArrayBuffer(0));
      return;
    }
    rec.onerror = (e) => {
      api.log('SELFTEST recorder error: ' + (e.error ? `${e.error.name} ${e.error.message}` : 'unknown'));
    };
    rec.ondataavailable = (e) => {
      if (e.data && e.data.size) chunks.push(e.data);
    };
    rec.onstop = async () => {
      const blob = new Blob(chunks, { type: mime });
      resolve(await blob.arrayBuffer());
    };
    rec.start(500);
    setTimeout(() => {
      try {
        if (rec.state !== 'inactive') rec.stop();
      } catch (e) {
        resolve(new ArrayBuffer(0));
      }
    }, 2000);
  });
}

async function runSelfTest() {
  const log = (m) => api.log('SELFTEST ' + m);
  const tmp = state.info.tmpDir;
  try {
    log(`info displays=${state.info.displays.length} platform=${state.info.platform}`);
  } catch (e) {}

  try {
    const shot = await api.captureScreenshot({ kind: 'fullscreen' });
    log(`screenshot captured ${shot.width}x${shot.height}`);
    const saved = await api.savePng({
      dataUrl: shot.dataUrl,
      name: 'cleanrec_selftest_shot.png',
      dir: tmp,
      copyToClipboard: false
    });
    log(`screenshot saved bytes=${saved.size} path=${saved.path}`);
  } catch (e) {
    log(`screenshot FAIL ${e && e.message ? e.message : e}`);
  }

  try {
    const sources = await api.listSources({ types: ['screen'], thumbWidth: 160, thumbHeight: 90 });
    log(`screen sources=${sources.length}`);
    const src = sources[0];
    const stream = await captureDesktopStream(src.id, { systemAudio: true, fps: 30 });
    log(`stream video=${stream.getVideoTracks().length} audio=${stream.getAudioTracks().length}`);

    const probe = await probeMime('video/mp4;codecs=avc1.42E01E,mp4a.40.2');
    log(`probe mp4 640x360 = ${probe}`);

    const candidates = [
      ['video/mp4;codecs=avc1.42E01E,mp4a.40.2', 'mp4'],
      ['video/webm;codecs=vp9,opus', 'webm'],
      ['video/webm;codecs=vp8,opus', 'webm']
    ];
    for (const [mime, ext] of candidates) {
      if (!MediaRecorder.isTypeSupported(mime)) {
        log(`skip unsupported ${mime}`);
        continue;
      }
      const bytes = await selftestRecord(stream, mime);
      log(`mime=${mime} bytes=${bytes.byteLength}`);
      if (bytes.byteLength > 0) {
        const saved = await api.saveBlob(bytes, `cleanrec_selftest_rec.${ext}`, tmp);
        log(`record saved bytes=${saved.size} path=${saved.path}`);
        break;
      }
    }
    stream.getTracks().forEach((t) => t.stop());
  } catch (e) {
    log(`record FAIL ${e && e.stack ? e.stack : e}`);
  }

  log('done');
  api.selftestDone();
}

init();
