"""The single-page web UI (kept in Python so packaging needs no data files)."""

PAGE = r"""<!DOCTYPE html>
<html lang="en">
<head>
<meta charset="utf-8">
<meta name="viewport" content="width=device-width, initial-scale=1">
<title>ResinLapse</title>
<style>
  :root {
    --bg: #f5f4f0; --panel: #ffffff; --line: #e2dfd7; --text: #1f1e1b; --muted: #6f6c64;
    --accent: #c2603d; --accent-text: #fff; --hover: #ebe8e0; --feed: #111;
    --sidebar-w: 320px;
  }
  @media (prefers-color-scheme: dark) {
    :root { --bg: #1c1b19; --panel: #262523; --line: #3a3835; --text: #ecebe6; --muted: #a09d94; --hover: #33312e; --feed: #000; }
  }
  * { box-sizing: border-box; }
  html, body { height: 100%; margin: 0; }
  body { background: var(--bg); color: var(--text); font: 14px/1.45 system-ui, -apple-system, "Segoe UI", Roboto, sans-serif; display: flex; flex-direction: column; }
  header { display: flex; align-items: center; gap: 12px; padding: 8px 12px 8px 16px; border-bottom: 1px solid var(--line); background: var(--panel); }
  header h1 { font-size: 15px; margin: 0; font-weight: 600; }
  .status { display: flex; align-items: center; gap: 8px; color: var(--muted); min-width: 0; flex: 1; }
  .status span.text { overflow: hidden; text-overflow: ellipsis; white-space: nowrap; }
  .dot { width: 8px; height: 8px; border-radius: 50%; background: var(--muted); flex: none; }
  .dot.capturing { background: #d33; animation: pulse 1.4s infinite; }
  .dot.working { background: #d9a400; }
  @keyframes pulse { 50% { opacity: .35; } }
  .icon-btn { width: 34px; height: 34px; border: 0; border-radius: 8px; background: transparent; color: var(--muted); cursor: pointer; display: grid; place-items: center; flex: none; }
  .icon-btn:hover { background: var(--hover); color: var(--text); }
  .icon-btn:focus-visible, button:focus-visible, select:focus-visible, a:focus-visible { outline: 2px solid var(--accent); outline-offset: 2px; }
  .layout { flex: 1; display: flex; min-height: 0; }
  main { flex: 1; min-width: 0; overflow-y: auto; padding: 16px; }
  .inner { max-width: 1000px; margin: 0 auto; }
  .controls { display: flex; flex-wrap: wrap; gap: 8px; align-items: center; margin-bottom: 12px; }
  .controls label { color: var(--muted); }
  select, button.btn { font: inherit; color: var(--text); background: var(--panel); border: 1px solid var(--line); border-radius: 8px; padding: 6px 10px; }
  select { max-width: 100%; min-width: 0; }
  button.btn { cursor: pointer; }
  button.btn:hover:not(:disabled) { background: var(--hover); }
  button.btn:disabled { opacity: .5; cursor: default; }
  button.primary { background: var(--accent); border-color: var(--accent); color: var(--accent-text); }
  button.primary:hover:not(:disabled) { background: var(--accent); filter: brightness(1.08); }
  .spacer { flex: 1; }
  .feed { position: relative; background: var(--feed); border-radius: 10px; overflow: hidden; aspect-ratio: 16 / 9; display: grid; place-items: center; }
  .feed img { width: 100%; height: 100%; object-fit: contain; display: block; }
  .feed .overlay { position: absolute; inset: 0; display: grid; place-items: center; color: #ddd; padding: 24px; text-align: center; background: rgba(0,0,0,.6); }
  .feed .overlay[hidden] { display: none; }
  h2 { font-size: 13px; font-weight: 600; margin: 24px 0 8px; color: var(--muted); text-transform: uppercase; letter-spacing: .04em; }
  table { width: 100%; border-collapse: collapse; background: var(--panel); border: 1px solid var(--line); border-radius: 10px; overflow: hidden; }
  th, td { text-align: left; padding: 8px 12px; border-bottom: 1px solid var(--line); }
  th { font-weight: 500; color: var(--muted); font-size: 12px; }
  tr:last-child td { border-bottom: 0; }
  td.num, th.num { text-align: right; white-space: nowrap; font-variant-numeric: tabular-nums; }
  td.name { word-break: break-all; }
  a { color: var(--accent); text-decoration: none; }
  a:hover { text-decoration: underline; }
  .empty { color: var(--muted); padding: 16px; text-align: center; }
  aside { width: var(--sidebar-w); flex: none; border-left: 1px solid var(--line); background: var(--panel); display: flex; flex-direction: column; min-height: 0; transition: margin-right .2s ease; }
  body.sidebar-closed aside { margin-right: calc(-1 * var(--sidebar-w)); visibility: hidden; transition: margin-right .2s ease, visibility 0s .2s; }
  .side-head { display: flex; align-items: center; gap: 8px; padding: 10px 12px; border-bottom: 1px solid var(--line); }
  .side-head strong { font-weight: 600; }
  .side-head .count { color: var(--muted); }
  .thumbs { flex: 1; overflow-y: auto; padding: 10px; display: grid; grid-template-columns: 1fr 1fr; gap: 8px; align-content: start; }
  .thumb { display: block; color: var(--muted); font-size: 11px; text-decoration: none; }
  .thumb:hover { text-decoration: none; color: var(--text); }
  .thumb img { width: 100%; aspect-ratio: 4 / 3; object-fit: cover; border-radius: 6px; background: var(--hover); display: block; }
  .thumb span { display: block; overflow: hidden; text-overflow: ellipsis; white-space: nowrap; margin-top: 2px; }
  @media (max-width: 760px) {
    aside { position: fixed; top: 51px; right: 0; bottom: 0; width: min(var(--sidebar-w), 88vw); box-shadow: -8px 0 24px rgba(0,0,0,.25); }
    body.sidebar-closed aside { margin-right: 0; transform: translateX(100%); }
  }
  @media (prefers-reduced-motion: reduce) { aside { transition: none !important; } .dot.capturing { animation: none; } }
</style>
</head>
<body>
<header>
  <h1>ResinLapse</h1>
  <div class="status"><span class="dot" id="dot"></span><span class="text" id="status">Connecting…</span></div>
  <button class="icon-btn" id="toggle" aria-controls="sidebar" aria-expanded="true" title="Close sidebar">
    <svg width="20" height="20" viewBox="0 0 20 20" fill="none" stroke="currentColor" stroke-width="1.5" aria-hidden="true">
      <rect x="2.75" y="3.75" width="14.5" height="12.5" rx="2.5"/><path d="M12.5 3.75v12.5"/>
    </svg>
  </button>
</header>
<div class="layout">
  <main>
    <div class="inner">
      <div class="controls">
        <label for="camera">Camera</label>
        <select id="camera"></select>
        <button class="btn" id="refresh" title="Look for newly connected cameras">Refresh</button>
        <span class="spacer"></span>
        <button class="btn primary" id="startstop" disabled>Start time lapse</button>
      </div>
      <div class="feed">
        <img id="feed" alt="Live camera feed">
        <div class="overlay" id="overlay" hidden></div>
      </div>
      <h2>Time-lapse videos</h2>
      <div id="videos"><div class="empty">Loading…</div></div>
    </div>
  </main>
  <aside id="sidebar" aria-label="Captured images">
    <div class="side-head">
      <strong>Images</strong><span class="count" id="imgcount"></span>
      <span class="spacer"></span>
      <select id="sort" aria-label="Sort images">
        <option value="newest">Newest to oldest</option>
        <option value="oldest">Oldest to newest</option>
        <option value="name">Name</option>
      </select>
    </div>
    <div class="thumbs" id="thumbs"></div>
  </aside>
</div>
<script>
const $ = id => document.getElementById(id);
const api = (path, body) => fetch(path, body === undefined ? {} : {
  method: 'POST', headers: {'Content-Type': 'application/json'}, body: JSON.stringify(body)
}).then(r => r.json());

/* ---- sidebar ---- */
function setSidebar(open) {
  document.body.classList.toggle('sidebar-closed', !open);
  $('toggle').setAttribute('aria-expanded', open);
  $('toggle').title = open ? 'Close sidebar' : 'Open sidebar';
  localStorage.setItem('sidebar', open ? 'open' : 'closed');
  if (open) loadImages();
}
$('toggle').onclick = () => setSidebar(document.body.classList.contains('sidebar-closed'));
const savedSidebar = localStorage.getItem('sidebar');
setSidebar(savedSidebar ? savedSidebar === 'open' : window.innerWidth > 760);

/* ---- live feed ---- */
function startFeed() { $('feed').src = '/stream.mjpg?t=' + Date.now(); }
$('feed').onerror = () => setTimeout(startFeed, 2000);
startFeed();

/* ---- state / controls ---- */
let state = null, cameraSig = '';
function renderCameras(cams, current) {
  const sig = JSON.stringify(cams);
  const sel = $('camera');
  if (sig !== cameraSig) {
    cameraSig = sig;
    sel.replaceChildren(...cams.map(c => new Option(c.name, c.id)));
    if (!cams.length) sel.add(new Option('No cameras found', ''));
  }
  if (document.activeElement !== sel) sel.value = current;
}
function renderState(s) {
  state = s;
  $('status').textContent = s.message;
  $('dot').className = 'dot' + (s.phase === 'capturing' ? ' capturing' : s.phase !== 'idle' ? ' working' : '');
  const b = $('startstop');
  b.textContent = s.phase === 'capturing' ? 'Stop and build video' : s.phase === 'idle' ? 'Start time lapse' : 'Building video…';
  b.disabled = s.phase === 'encoding' || s.phase === 'verifying';
  b.classList.toggle('primary', s.phase === 'idle');
  renderCameras(s.cameras, s.camera_id);
  const msg = s.camera_error || (s.cameras.length ? '' : 'No cameras found. Connect one and press Refresh.');
  $('overlay').hidden = !msg;
  $('overlay').textContent = msg;
}
async function poll() {
  try { renderState(await api('/api/state')); }
  catch (e) { $('status').textContent = 'Disconnected from the app.'; $('dot').className = 'dot'; }
}
$('camera').onchange = async e => { if (e.target.value) { await api('/api/camera', {id: e.target.value}); e.target.blur(); poll(); } };
$('refresh').onclick = async () => { renderState(await api('/api/state?refresh=1')); };
$('startstop').onclick = async () => {
  if (!state) return;
  const r = await api(state.phase === 'capturing' ? '/api/stop' : '/api/start', {});
  if (!r.ok) $('status').textContent = r.message;
  poll();
};

/* ---- images ---- */
let images = [];
const thumbEls = new Map();
$('sort').value = localStorage.getItem('sort') || 'newest';
$('sort').onchange = e => { localStorage.setItem('sort', e.target.value); renderImages(); };
function renderImages() {
  const mode = $('sort').value;
  const key = i => i.session + '/' + i.name;
  const list = [...images].sort(
    mode === 'name' ? (a, b) => key(a).localeCompare(key(b)) :
    mode === 'oldest' ? (a, b) => a.mtime - b.mtime || key(a).localeCompare(key(b)) :
    (a, b) => b.mtime - a.mtime || key(b).localeCompare(key(a)));
  const box = $('thumbs'), keep = new Set();
  const nodes = list.map(i => {
    const k = key(i);
    keep.add(k);
    let el = thumbEls.get(k);
    if (!el) {
      el = document.createElement('a');
      el.className = 'thumb'; el.target = '_blank'; el.rel = 'noopener';
      el.href = '/img/' + k;
      el.title = k + '\n' + new Date(i.mtime * 1000).toLocaleString();
      const img = new Image(); img.loading = 'lazy'; img.alt = i.name; img.src = '/thumb/' + k;
      const cap = document.createElement('span'); cap.textContent = i.name;
      el.append(img, cap);
      thumbEls.set(k, el);
    }
    return el;
  });
  for (const k of [...thumbEls.keys()]) if (!keep.has(k)) thumbEls.delete(k);
  if (nodes.length) box.replaceChildren(...nodes);
  else { const d = document.createElement('div'); d.className = 'empty'; d.style.gridColumn = '1 / -1';
         d.textContent = 'No images yet. Images appear here while a time lapse is recording.'; box.replaceChildren(d); }
  $('imgcount').textContent = images.length ? '(' + images.length + ')' : '';
}
let imageSig = null;
async function loadImages() {
  if (document.body.classList.contains('sidebar-closed')) return;
  try {
    const list = await api('/api/images');
    const sig = list.length + ':' + list.reduce((m, i) => Math.max(m, i.mtime), 0);
    if (sig !== imageSig) { imageSig = sig; images = list; renderImages(); }
  } catch (e) {}
}

/* ---- videos ---- */
const fmtSize = n => n >= 1e9 ? (n / 1e9).toFixed(2) + ' GB' : n >= 1e6 ? (n / 1e6).toFixed(1) + ' MB' : Math.max(1, Math.round(n / 1e3)) + ' kB';
let videoSig = null;
async function loadVideos() {
  let list;
  try { list = await api('/api/videos'); } catch (e) { return; }
  const sig = JSON.stringify(list);
  if (sig === videoSig) return;
  videoSig = sig;
  const box = $('videos');
  if (!list.length) { box.innerHTML = '<div class="empty">No videos yet. Finished time lapses are listed here.</div>'; return; }
  const table = document.createElement('table');
  table.innerHTML = '<thead><tr><th>File</th><th>Created</th><th class="num">Size</th></tr></thead>';
  const body = table.createTBody();
  for (const v of list) {
    const row = body.insertRow();
    const a = document.createElement('a');
    a.href = '/video/' + encodeURIComponent(v.name); a.textContent = v.name; a.download = v.name;
    const c = row.insertCell(); c.className = 'name'; c.append(a);
    row.insertCell().textContent = new Date(v.mtime * 1000).toLocaleString();
    const s = row.insertCell(); s.className = 'num'; s.textContent = fmtSize(v.size);
  }
  box.replaceChildren(table);
}

poll(); loadImages(); loadVideos();
setInterval(poll, 1500); setInterval(loadImages, 3000); setInterval(loadVideos, 5000);
</script>
</body>
</html>
"""
