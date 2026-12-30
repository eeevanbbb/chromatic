'use strict';
{
const { Engine, Bodies, Body, Composite, Events } = Matter;
const $ = id => document.getElementById(id);
const canvas = $('c'), ctx = canvas.getContext('2d', { alpha: false });
const calm = matchMedia('(prefers-reduced-motion:reduce)').matches;
const touch = matchMedia('(pointer:coarse)').matches;

// ---------- Settings ----------
const DEFAULTS = { voice: 1, size: 'm', bounce: 0.72, weight: 0.8, rain: false, rainRate: 0.4, enhanced: true, pause: false, v: 2 };
const cfg = { ...DEFAULTS };
try {
  const old = JSON.parse(localStorage.getItem('chromatic') || '{}');
  if (old.v !== 2) { delete old.enhanced; old.v = 2; }   // saved before enhanced sound became the default
  Object.assign(cfg, old);
} catch {}
const save = () => { markReset(); try { localStorage.setItem('chromatic', JSON.stringify(cfg)); } catch {} };
function markReset() { $('reset').disabled = Object.keys(DEFAULTS).every(k => cfg[k] === DEFAULTS[k]); }

// ---------- Notes: hue = pitch class, C to B ----------
const HUES = ['#ff4d5e', '#ff7a45', '#ffa53a', '#ffd23f', '#c6e84a', '#6fe05a',
              '#34dca0', '#2fd6e0', '#3fa9ff', '#6a7dff', '#a968ff', '#f45fd0'];

// Twelve-tone row: no note repeats until all twelve have sounded.
let row = [], last = -1;
const heard = [];
const notes = [];                                // recent notes, for debugging
function nextNote() {
  if (!row.length) {
    row = [...Array(12).keys()];
    for (let i = 11; i > 0; i--) { const j = Math.random() * (i + 1) | 0; [row[i], row[j]] = [row[j], row[i]]; }
    if (row[11] === last) row.reverse();
  }
  return last = row.pop();
}

// ---------- Sound ----------
// Each set is 27 chromatic samples from the original app. LOW is the MIDI note of the first.
const LOW = { 1: 71, 2: 59, 3: 71 };
const sets = {};
let ac, master, wet, comp;
const ringing = new Set();

// The busier it gets, the harder a hit must be to sound, so avalanches stay musical.
let crowd = 0, crowdAt = 0;
function mayRing(force) {
  crowd *= Math.exp((crowdAt - clock) / 500); crowdAt = clock;
  if (force < 0.07 + Math.max(0, crowd - 2.5) * 0.09) return false;
  crowd++; return true;
}

function initAudio() {
  // iOS: play even when the ring switch is set to silent
  try { if (navigator.audioSession) navigator.audioSession.type = 'playback'; } catch {}
  ac = new (window.AudioContext || window.webkitAudioContext)({ latencyHint: 'interactive' });
  comp = ac.createDynamicsCompressor(); setMix();
  comp.attack.value = 0.004; comp.release.value = 0.25;
  comp.connect(ac.destination);
  master = ac.createGain(); master.gain.value = 0.8; master.connect(comp);
  const verb = ac.createConvolver(), n = ac.sampleRate * 3.4 | 0, ir = ac.createBuffer(2, n, ac.sampleRate);
  for (let ch = 0; ch < 2; ch++) {
    const d = ir.getChannelData(ch); let lp = 0;
    for (let i = 0; i < n; i++) {
      const t = i / n;
      lp += (Math.random() * 2 - 1 - lp) * (0.55 - 0.45 * t);   // the tail darkens as it fades
      d[i] = lp * (1 - t) ** 3.2;
    }
  }
  verb.buffer = ir;
  wet = ac.createGain(); wet.gain.value = 0.5; wet.connect(verb); verb.connect(comp);
  loadSet(cfg.voice || 1);
}

// Enhanced sound squeezes less, so quiet hits stay quiet and big ones stay big
function setMix() { if (comp) { comp.threshold.value = cfg.enhanced ? -9 : -16; comp.ratio.value = cfg.enhanced ? 3 : 5; } }

// Enhanced sound places hits around the listener. HRTF panners are costly, so notes
// share a fixed grid of them (9 across, 3 high), each made the first time it is needed.
const spots = {};
function spot(x, y) {
  const i = Math.round(Math.max(0, Math.min(1, x / W)) * 8), j = Math.round(Math.max(0, Math.min(1, y / H)) * 2);
  if (spots[i + ',' + j]) return spots[i + ',' + j];
  const p = ac.createPanner(), az = (i / 4 - 1) * 1.3, up = (1 - j) * 0.7;   // up to 75 degrees to each side
  p.panningModel = 'HRTF'; p.rolloffFactor = 0;
  const at = [Math.sin(az) * Math.cos(up), Math.sin(up), -Math.cos(az) * Math.cos(up)];
  if (p.positionX) { p.positionX.value = at[0]; p.positionY.value = at[1]; p.positionZ.value = at[2]; } else p.setPosition(...at);
  p.connect(master); p.connect(wet);
  return spots[i + ',' + j] = p;
}

function loadSet(v) {
  if (sets[v]) return;
  const set = sets[v] = [];
  for (let i = 0; i < 27; i++) fetch(`sounds/${v}-${i}.m4a`).then(r => r.arrayBuffer())
    .then(b => new Promise((ok, no) => ac.decodeAudioData(b, ok, no)))
    .then(buf => {
      const d = buf.getChannelData(0); let pk = 0, on = 0;
      for (let k = 0; k < d.length; k++) pk = Math.max(pk, Math.abs(d[k]));
      while (on < d.length && Math.abs(d[on]) < pk * 0.04) on++;  // skip silence so hits are tight
      set[i] = { buf, at: Math.max(0, on / buf.sampleRate - 0.002), gain: 0.5 / (pk || 1) };
    }).catch(e => console.warn('sound', v, i, e));
}

function play(pc, brick, force, x, y) {
  if (!ac || ac.state !== 'running' || !cfg.voice) return;
  const now = ac.currentTime;
  const rich = cfg.enhanced, light = rich && force < 0.15;
  const midi = pc + brick.octave, set = sets[cfg.voice], low = LOW[cfg.voice];
  let i = midi - low, shift = 0;
  while (i < 0) { i += 12; shift--; }
  while (i > 26) { i -= 12; shift++; }
  const s = set && set[i]; if (!s) return;
  const top = s.gain * (rich ? 0.02 + 0.75 * force ** 1.5 : 0.06 + 0.5 * force ** 1.3);
  if (ringing.size >= (rich ? 90 : 60)) {          // full: the most faded note gives up its place
    let low, min = Infinity;
    for (const n of ringing) { const l = n.top * Math.exp((n.at - now) / 0.45); if (l < min) { min = l; low = n; } }
    if (min > top) return;
    ringing.delete(low); low.g.gain.cancelScheduledValues(now); low.g.gain.setTargetAtTime(0, now, 0.012);
    low.src.stop(now + 0.07);
  }
  const src = ac.createBufferSource(), g = ac.createGain(), f = ac.createBiquadFilter();
  src.buffer = s.buf; src.playbackRate.value = 2 ** shift;
  f.type = 'lowpass'; f.frequency.value = 900 + 9000 * force;      // soft hits are darker
  g.gain.value = top;
  if (rich) {
    f.frequency.value = (700 + 11000 * force) * (1.25 - 0.5 * y / H);  // higher up is a little brighter
    if (light) { g.gain.setValueAtTime(top, now + 0.02); g.gain.exponentialRampToValueAtTime(top * 0.01, now + 0.9); }
  }
  src.connect(f); f.connect(g);
  let out = g;
  if (rich) { g.connect(spot(x, y)); }
  else if (ac.createStereoPanner) { out = ac.createStereoPanner(); out.pan.value = Math.max(-1, Math.min(1, x / W * 2 - 1)) * 0.7; g.connect(out); }
  if (!rich) { out.connect(master); out.connect(wet); }
  const note = { src, g, top, at: now };
  ringing.add(note);
  src.onended = () => { ringing.delete(note); out.disconnect(); };
  src.start(now + (rich ? 0 : Math.random() * 0.012), s.at);
  if (light) src.stop(now + 0.95);
}

// ---------- World ----------
const engine = Engine.create({ positionIterations: 6, velocityIterations: 5 });
engine.gravity.scale = 0.001;
const world = engine.world;
let W = 0, H = 0, dpr = 1, walls = [], bricks = [], lines = [], rings = [];
const MAX = 130, WALL = 200, THICK = 8;

function resize() {
  const w = innerWidth, h = innerHeight; if (!w || !h) return;
  const sx = W ? w / W : 1, sy = H ? h / H : 1;
  W = w; H = h; dpr = Math.min(devicePixelRatio || 1, 2);
  canvas.width = Math.round(W * dpr); canvas.height = Math.round(H * dpr);
  Composite.remove(world, walls);
  const o = { isStatic: true, friction: 0.05, restitution: 0 }, t = WALL;
  walls = [Bodies.rectangle(W / 2, H + t / 2, W + 2 * t, t, o), Bodies.rectangle(W / 2, -t / 2, W + 2 * t, t, o),
           Bodies.rectangle(-t / 2, H / 2, t, H + 2 * t, o), Bodies.rectangle(W + t / 2, H / 2, t, H + 2 * t, o)];
  Composite.add(world, walls);
  if (sx !== 1 || sy !== 1) {
    for (const b of bricks) { Body.setPosition(b, { x: b.position.x * sx, y: b.position.y * sy }); b.trail.length = 0; }
    for (const l of lines) {
      Composite.remove(world, l.segs); l.segs = [];
      l.pts.forEach(p => { p.x *= sx; p.y *= sy; });
      for (let i = 1; i < l.pts.length; i++) addSeg(l, l.pts[i - 1], l.pts[i]);
    }
  }
}

function addBrick(x, y, vx = 0, vy = 0, angle = Math.random() * 6.28) {
  const unit = Math.max(0.85, Math.min(1.35, Math.sqrt(W * H) / 720));
  const r = Math.random();
  const k = cfg.size === 's' ? 0.7 + r * 0.25 : cfg.size === 'l' ? 1.55 + r * 0.5 : 0.7 + r * r * 1.3;
  const w = 32 * k * unit, h = 15 * k * unit;
  x = Math.max(w / 2, Math.min(W - w / 2, x)); y = Math.max(w / 2, Math.min(H - w / 2, y));
  const b = Bodies.rectangle(x, y, w, h, { restitution: 0.3 + cfg.bounce * 0.65, friction: 0.05, frictionStatic: 0.1, frictionAir: 0.0025, density: 0.001, angle });
  Object.assign(b, { w, h, pc: Math.random() * 12 | 0, octave: k < 1.05 ? 84 : k < 1.55 ? 72 : 60, flash: 0.6, born: clock, hitAt: 0, fade: 0, trail: [] });
  Body.setVelocity(b, { x: vx, y: vy });
  Body.setAngularVelocity(b, (Math.random() - 0.5) * 0.08);
  bricks.push(b); Composite.add(world, b);
  let live = 0;
  for (const q of bricks) if (!q.fade) live++;
  for (const q of bricks) { if (live <= MAX) break; if (!q.fade) { q.fade = 1; live--; } }
}

// ---------- Collisions: a new note, and the brick takes its color ----------
Events.on(engine, 'collisionStart', e => {
  for (const p of e.pairs) {
    const a = p.bodyA, b = p.bodyB, n = p.collision.normal;
    const v = Math.abs((a.velocity.x - b.velocity.x) * n.x + (a.velocity.y - b.velocity.y) * n.y);
    if (cfg.enhanced && started && v > 0.35) touchSound(a, b, p, v);
    if (v < 0.9) continue;
    const free = [a, b].filter(q => q.w && clock - q.hitAt > 90);
    if (!free.length) continue;
    const m = free.length > 1 && free[1].speed > free[0].speed ? free[1] : free[0];
    const force = Math.min(1, v / 14), at = p.collision.supports[0] || m.position;
    m.flash = Math.max(m.flash, force * 0.4);
    if (!mayRing(force)) continue;
    m.hitAt = clock; m.pc = nextNote();
    m.flash = Math.max(m.flash, 0.35 + force * 0.65);
    const other = m === a ? b : a;
    if (other.w) other.flash = Math.max(other.flash, force * 0.4);
    if (other.line) { other.glow = Math.max(other.glow, 0.4 + force * 0.6); other.pc = m.pc; }
    if (!calm && force > 0.12 && rings.length < 60) rings.push({ x: at.x, y: at.y, t: 0, f: force, pc: m.pc });
    if (started) { notes.push(m.pc); if (notes.length > 240) notes.shift(); if (!cfg.enhanced) play(m.pc, m, force, at.x, at.y); }
  }
});

// Enhanced sound: every contact is heard, as loud as speed and weight make it. Light
// touches repeat the brick's own note; hits that change its color play the new one.
let touches = [];
function touchSound(a, b, p, v) {
  const both = a.w && b.w, m = both ? (b.speed > a.speed ? b : a) : a.w ? a : b;
  if (!m.w || clock - (m.touchAt ?? -1e9) < 55) return;
  m.touchAt = clock;
  const area = both ? Math.min(a.w * a.h, b.w * b.h) : m.w * m.h, at = p.collision.supports[0] || m.position;
  touches.push({ m, x: at.x, y: at.y, force: Math.min(1, v / 16 * Math.sqrt(area / 700)) });
}
Events.on(engine, 'afterUpdate', () => {           // by now colors are settled, so the note matches
  if (!touches.length) return;
  touches.sort((a, b) => b.force - a.force);       // biggest first, in case voices run out
  for (const t of touches) { heard.push(+t.force.toFixed(3)); if (heard.length > 400) heard.shift(); play(t.m.pc, t.m, t.force, t.x, t.y); }
  touches = [];
});

// ---------- Lines ----------
function addSeg(l, p, q) {
  const dx = q.x - p.x, dy = q.y - p.y;
  const s = Bodies.rectangle((p.x + q.x) / 2, (p.y + q.y) / 2, Math.hypot(dx, dy) + THICK * 0.6, THICK, { isStatic: true, angle: Math.atan2(dy, dx), friction: 0.05 });
  Object.assign(s, { line: true, glow: 0, pc: 0, p, q });
  l.segs.push(s); Composite.add(world, s);
}
function dropLine(l) { Composite.remove(world, l.segs); l.dying = 1; }

// ---------- Gravity: phone tilt, the dial, or arrow keys ----------
const g = { x: 0, y: 1 }, aim = { x: 0, y: 1 };
let sensor = false;
function onTilt(e) {
  if (e.beta == null || e.gamma == null || (!touch && !e.beta && !e.gamma)) return;
  if (!sensor) { sensor = true; dial.hidden = true; }   // the phone itself is the control now
  const B = e.beta * Math.PI / 180, G = e.gamma * Math.PI / 180;
  const x = Math.cos(B) * Math.sin(G), y = Math.sin(B);
  const a = ((screen.orientation && screen.orientation.angle) ?? window.orientation ?? 0) * Math.PI / 180;
  aim.x = x * Math.cos(a) + y * Math.sin(a);
  aim.y = -x * Math.sin(a) + y * Math.cos(a);
}
let shookAt = 0;
function onMotion(e) {
  const a = e.acceleration; if (!a || a.x == null) return;
  const m = Math.hypot(a.x, a.y, a.z || 0);
  if (m > 17 && clock - shookAt > 160) { shookAt = clock; kick(Math.min(16, m * 0.5)); }
}
function kick(s) {
  for (const b of bricks) {
    const t = Math.random() * 6.28;
    Body.setVelocity(b, { x: b.velocity.x + Math.cos(t) * s * Math.random(), y: b.velocity.y + Math.sin(t) * s * Math.random() });
  }
}
// iOS shows its permission prompt only when asked during a tap
async function askMotion() {
  const ok = await Promise.all([window.DeviceOrientationEvent, window.DeviceMotionEvent].map(E =>
    E && E.requestPermission ? E.requestPermission().catch(() => 'denied') : 'granted'));
  if (ok[0] === 'granted') addEventListener('deviceorientation', onTilt);
  if (ok[1] === 'granted') addEventListener('devicemotion', onMotion);
}

const dial = $('dial'), dot = dial.firstElementChild;
function setDial(e) {
  const r = dial.getBoundingClientRect(), x = (e.clientX - r.left - r.width / 2) / 18, y = (e.clientY - r.top - r.height / 2) / 18, m = Math.max(1, Math.hypot(x, y));
  aim.x = x / m; aim.y = y / m;
}
dial.addEventListener('pointerdown', e => { if (!sensor) { dial.setPointerCapture(e.pointerId); setDial(e); } });
dial.addEventListener('pointermove', e => { if (!sensor && dial.hasPointerCapture(e.pointerId)) setDial(e); });

// ---------- Touch ----------
const fingers = new Map();
let drawing = false, started = false, clock = 0, busyAt = -1e9;

canvas.addEventListener('pointerdown', e => {
  if (!started || e.button > 0) return;
  wake(); closePanel(); hint('');
  canvas.setPointerCapture(e.pointerId);
  const f = { x: e.clientX, y: e.clientY, lx: e.clientX, ly: e.clientY, vx: 0, vy: 0, t: e.timeStamp, last: clock };
  if (drawing) { f.line = { pts: [{ x: f.x, y: f.y }], segs: [], dying: 0 }; lines.push(f.line); }
  else addBrick(f.x, f.y);
  fingers.set(e.pointerId, f);
  $('bar').classList.add('dim', 'busy');
});
canvas.addEventListener('pointermove', e => {
  const f = fingers.get(e.pointerId); if (!f) return;
  const list = e.getCoalescedEvents ? e.getCoalescedEvents() : [];
  for (const q of list.length ? list : [e]) {
    const x = q.clientX, y = q.clientY, dt = Math.max(1, q.timeStamp - f.t);
    f.vx += ((x - f.x) / dt * 16.7 - f.vx) * 0.3; f.vy += ((y - f.y) / dt * 16.7 - f.vy) * 0.3;
    f.x = x; f.y = y; f.t = q.timeStamp;
    const d = Math.hypot(x - f.lx, y - f.ly);
    if (f.line) {
      if (d > 9) { const p = { x, y }, pts = f.line.pts; if (!f.line.dying) { addSeg(f.line, pts[pts.length - 1], p); pts.push(p); } f.lx = x; f.ly = y; }
    } else {
      const gap = 40, n = Math.min(12, d / gap | 0), a = Math.atan2(y - f.ly, x - f.lx);
      for (let i = 0; i < n; i++) {
        f.lx += Math.cos(a) * gap; f.ly += Math.sin(a) * gap;
        addBrick(f.lx, f.ly, clamp(f.vx * 0.25, 7), clamp(f.vy * 0.25, 7), a + (Math.random() - 0.5) * 0.5);
        f.last = clock;
      }
    }
  }
});
function lift(e) {
  const f = fingers.get(e.pointerId); if (!f) return;
  fingers.delete(e.pointerId);
  if (f.line && !f.line.segs.length) {            // a tap leaves a peg
    const p = f.line.pts[0], q = { x: p.x + 0.1, y: p.y }; addSeg(f.line, p, q); f.line.pts.push(q);
  }
  busyAt = clock;
  if (!fingers.size) $('bar').classList.remove('busy');
}
canvas.addEventListener('pointerup', lift);
canvas.addEventListener('pointercancel', lift);
const clamp = (v, m) => Math.max(-m, Math.min(m, v));
for (const t of ['gesturestart', 'contextmenu', 'dblclick']) document.addEventListener(t, e => e.preventDefault());

// ---------- Controls ----------
function setDraw(on) {
  drawing = on; $('draw').setAttribute('aria-pressed', on); $('undo').hidden = !on;
  $('clear').setAttribute('aria-label', on ? 'Clear lines' : 'Clear bricks');
  hint(on ? 'Draw lines for the bricks to hit' : '', 2600);
}
function clearAll() {
  if (drawing) { lines.forEach(l => l.dying || dropLine(l)); return; }
  const d = Math.hypot(g.x, g.y) > 0.2 ? g : { x: 0, y: 1 };
  for (const b of bricks) {                        // bricks fall out through the floor
    b.collisionFilter.mask = 0; b.fade = 1; b.falling = 0.4 + Math.random() * 0.9;
    Body.setVelocity(b, { x: b.velocity.x * 0.3 + d.x + Math.random() * 2 - 1, y: b.velocity.y * 0.3 + d.y + Math.random() * 2 - 1 });
  }
}
function undo() { const l = lines.filter(l => !l.dying).pop(); if (l) dropLine(l); }
$('draw').onclick = () => { closePanel(); setDraw(!drawing); };
$('undo').onclick = undo;
$('clear').onclick = clearAll;
$('more').onclick = () => { hint(''); showHelp(false); const open = $('panel').hidden; $('panel').hidden = !open; $('more').setAttribute('aria-expanded', open); };
// Help lists keys where there is a keyboard, and gestures on touch screens
const TIPS = touch
  ? [['Drag', 'Make bricks'], ['Hold still', 'Pour a stream'], ['Tilt', 'Turn gravity'], ['Shake', 'Scatter the bricks'], ['Tap while drawing', 'Leave a peg']]
  : [['D', 'Draw lines'], ['Z', 'Undo last line'], ['Delete', 'Clear bricks (or lines)'], ['R', 'Rain'], ['E', 'Enhanced sound'], ['S', 'Shake'], ['Arrows', 'Turn gravity'], ['?', 'Show this list']];
$('infoName').textContent = $('helpName').textContent = touch ? 'Gestures' : 'Keyboard shortcuts';
$('tips').innerHTML = TIPS.map(([k, v]) => `<div><dt>${touch ? k : `<kbd>${k}</kbd>`}</dt><dd>${v}</dd></div>`).join('');
function showHelp(on) { $('help').hidden = !on; $('settings').hidden = on; $('panel').scrollTop = 0; }
$('info').onclick = () => { showHelp(true); $('back').focus({ focusVisible: false }); };
$('back').onclick = () => { showHelp(false); $('info').focus({ focusVisible: false }); };
function closePanel() { showHelp(false); $('panel').hidden = true; $('more').setAttribute('aria-expanded', false); }

function sync() {
  markReset();
  for (const k of ['voice', 'size']) for (const b of $(k).children) b.setAttribute('aria-pressed', b.dataset.v === String(cfg[k]));
  $('bounce').value = cfg.bounce; $('weight').value = cfg.weight; $('rain').checked = cfg.rain; $('rainRate').value = cfg.rainRate; $('rainRow').hidden = !cfg.rain; $('enhanced').checked = cfg.enhanced; $('pause').checked = cfg.pause;
}
$('voice').onclick = e => { const v = e.target.dataset.v; if (v == null) return; cfg.voice = +v; if (ac && cfg.voice) loadSet(cfg.voice); sync(); save(); };
$('size').onclick = e => { const v = e.target.dataset.v; if (!v) return; cfg.size = v; sync(); save(); };
function setBounce(v) { cfg.bounce = v; for (const b of bricks) b.restitution = 0.3 + v * 0.65; }
$('bounce').oninput = e => { setBounce(+e.target.value); save(); };
$('reset').onclick = () => {                       // settings only: bricks and lines stay
  Object.assign(cfg, DEFAULTS); setBounce(cfg.bounce); setMix();
  if (ac) loadSet(cfg.voice);
  sync(); save();
};
$('weight').oninput = e => { cfg.weight = +e.target.value; save(); };
function setEnhanced(on) { cfg.enhanced = on; $('enhanced').checked = on; setMix(); save(); }
$('enhanced').onchange = e => setEnhanced(e.target.checked);
$('pause').onchange = e => { cfg.pause = e.target.checked; save(); };
function setRain(on) { cfg.rain = on; $('rain').checked = on; $('rainRow').hidden = !on; save(); }
const rainGap = () => 1500 * 0.04 ** cfg.rainRate;    // a brick every 1.5 s up to 17 a second
$('rainRate').oninput = e => { cfg.rainRate = +e.target.value; drip = Math.min(drip, rainGap()); save(); };
$('rain').onchange = e => setRain(e.target.checked);

const keys = { ArrowUp: [0, -1], ArrowDown: [0, 1], ArrowLeft: [-1, 0], ArrowRight: [1, 0] };
addEventListener('keydown', e => {
  if (!started || e.metaKey || e.ctrlKey || e.altKey) return;
  const k = keys[e.key], key = e.key.toLowerCase();
  if (k && e.target.type === 'range') return;      // arrows move a focused slider
  if (k) { [aim.x, aim.y] = k; e.preventDefault(); }
  else if (e.repeat) return;
  else if (key === 'd') setDraw(!drawing);
  else if (key === 'r') { setRain(!cfg.rain); hint(cfg.rain ? 'Rain on' : 'Rain off', 1200); }
  else if (key === 'e') { setEnhanced(!cfg.enhanced); hint(cfg.enhanced ? 'Enhanced sound on' : 'Enhanced sound off', 1200); }
  else if (key === 'delete' || key === 'backspace' || key === 'c') { e.preventDefault(); clearAll(); }
  else if (key === '?') {
    const open = !$('panel').hidden && !$('help').hidden;
    if (open) closePanel(); else { if ($('panel').hidden) $('more').click(); showHelp(true); }
  }
  else if (key === 'z') undo();
  else if (key === 's') kick(12);
  else if (key === 'escape') closePanel();
});

let hintT;
function hint(s, ms) {
  clearTimeout(hintT); if (s) $('hint').textContent = s;
  $('hint').classList.toggle('on', !!s);
  if (s && ms) hintT = setTimeout(() => hint(''), ms);
}

// ---------- Start ----------
if (!touch) document.querySelector('.go').textContent = 'Click to play';
if (!touch) $('howTilt').textContent = 'Arrow keys turn gravity.';
$('start').onclick = () => {
  if (started) return;
  started = true; row = [];
  askMotion();                                     // must run before anything async
  initAudio(); wake();
  aim.x = 0; aim.y = 1;
  $('start').classList.add('off'); $('start').disabled = true; $('bar').hidden = false;
  setTimeout(() => { $('start').hidden = true; if (!fingers.size) hint('Drag anywhere', 5000); }, 900);
  keepAwake();
};
function wake() { if (ac && ac.state !== 'running') ac.resume().catch(() => {}); }
function keepAwake() { if (navigator.wakeLock) navigator.wakeLock.request('screen').catch(() => {}); }
addEventListener('pointerup', () => started && wake());
document.addEventListener('visibilitychange', () => {
  if (!started) return;
  if (document.hidden) {
    fingers.clear(); $('bar').classList.remove('busy');
    if (cfg.pause) { if (ac) ac.suspend().catch(() => {}); } else runHidden(true);
  } else {
    runHidden(false); wake(); keepAwake();
    rings = [];                                    // drop effects that piled up unseen
    for (const b of bricks) { b.flash = 0; b.trail.length = 0; }
    for (const l of lines) for (const s of l.segs) s.glow = 0;
  }
});

// ---------- Drawing ----------
const glows = HUES.map(h => {
  const c = document.createElement('canvas'); c.width = c.height = 128;
  const x = c.getContext('2d'), r = x.createRadialGradient(64, 64, 0, 64, 64, 64);
  r.addColorStop(0, h + '88'); r.addColorStop(0.35, h + '33'); r.addColorStop(1, h + '00');
  x.fillStyle = r; x.fillRect(0, 0, 128, 128); return c;
});
function box(x, y, a, w, h, r) {
  const c = Math.cos(a) * dpr, s = Math.sin(a) * dpr;
  ctx.setTransform(c, s, -s, c, x * dpr, y * dpr);
  if (ctx.roundRect && r) { ctx.beginPath(); ctx.roundRect(-w / 2, -h / 2, w, h, r); ctx.fill(); } else ctx.fillRect(-w / 2, -h / 2, w, h);
}

// A smooth ribbon that narrows and fades behind a moving brick
function tail(b, al) {
  const t = b.trail, p = b.position, o = t[0], dx = p.x - o.x, dy = p.y - o.y, d = Math.hypot(dx, dy);
  if (d < 6) return;
  const n = t.length, L = [], R = [], ca = Math.cos(b.angle), sa = Math.sin(b.angle);
  for (let i = 0; i < n; i++) {
    const q = t[i], z = i < n - 1 ? t[i + 1] : p, k = i ? t[i - 1] : q;
    let ux = z.x - k.x, uy = z.y - k.y; const m = Math.hypot(ux, uy) || 1; ux /= m; uy /= m;
    const half = (Math.abs(-uy * ca + ux * sa) * b.w + Math.abs(uy * sa + ux * ca) * b.h) / 2 * (0.25 + 0.7 * i / n);
    L.push([q.x - uy * half, q.y + ux * half]); R.push([q.x + uy * half, q.y - ux * half]);
  }
  ctx.setTransform(dpr, 0, 0, dpr, 0, 0);
  const f = ctx.createLinearGradient(o.x, o.y, p.x, p.y), c = HUES[b.pc];
  f.addColorStop(0, c + '00'); f.addColorStop(1, c + '80');
  ctx.globalAlpha = al; ctx.fillStyle = f; ctx.beginPath();
  L.concat(R.reverse()).forEach((q, i) => i ? ctx.lineTo(q[0], q[1]) : ctx.moveTo(q[0], q[1]));
  ctx.fill(); ctx.fillStyle = c;
}

function render(dt) {
  ctx.setTransform(dpr, 0, 0, dpr, 0, 0);
  ctx.globalCompositeOperation = 'source-over'; ctx.globalAlpha = 1;
  ctx.fillStyle = '#000'; ctx.fillRect(0, 0, W, H);

  // lines, lit by whatever hits them
  ctx.lineCap = ctx.lineJoin = 'round';
  for (const l of lines) {
    if (l.dying) l.dying -= dt / 800;
    const al = l.dying ? Math.max(0, l.dying) : 1;
    ctx.globalAlpha = al * 0.5; ctx.strokeStyle = '#fff'; ctx.lineWidth = 5;
    ctx.beginPath(); l.pts.forEach((p, i) => i ? ctx.lineTo(p.x, p.y) : ctx.moveTo(p.x, p.y)); ctx.stroke();
    for (const s of l.segs) if (s.glow > 0.01) {
      ctx.globalAlpha = al * s.glow; ctx.strokeStyle = HUES[s.pc]; ctx.lineWidth = 5 + s.glow * 4;
      ctx.beginPath(); ctx.moveTo(s.p.x, s.p.y); ctx.lineTo(s.q.x, s.q.y); ctx.stroke();
      s.glow *= Math.exp(-dt / 380);
    }
  }
  lines = lines.filter(l => !l.dying || l.dying > 0);

  // light
  ctx.globalCompositeOperation = 'lighter';
  for (const b of bricks) {
    const r = b.w * (1.3 + b.flash * 2);
    ctx.globalAlpha = (0.3 + b.flash * 0.7) * (b.fade || 1);
    ctx.drawImage(glows[b.pc], b.position.x - r, b.position.y - r, r * 2, r * 2);
  }
  for (const r of rings) {
    r.t += dt / (500 + r.f * 500);
    const k = 1 - (1 - Math.min(1, r.t)) ** 3;
    ctx.globalAlpha = Math.max(0, 1 - r.t) ** 2 * 0.7; ctx.strokeStyle = HUES[r.pc]; ctx.lineWidth = 1.5;
    ctx.beginPath(); ctx.arc(r.x, r.y, 6 + k * (24 + r.f * 90), 0, 6.2832); ctx.stroke();
  }
  rings = rings.filter(r => r.t < 1);
  ctx.globalCompositeOperation = 'source-over';

  for (const b of bricks) {
    const { x, y } = b.position, al = b.fade || 1, t = b.trail;
    ctx.fillStyle = HUES[b.pc];
    t.push({ x, y }); if (t.length > 12) t.shift();
    if (!calm && b.speed > 1.5 && t.length > 2) tail(b, al);
    const pop = Math.min(1, (clock - b.born) / 160), s = 0.4 + 0.6 * pop + b.flash * 0.1;
    ctx.globalAlpha = al; box(x, y, b.angle, b.w * s, b.h * s, 3);
    if (b.flash > 0.02) { ctx.globalAlpha = al * b.flash * 0.75; ctx.fillStyle = '#fff'; box(x, y, b.angle, b.w * s, b.h * s, 3); }
    b.flash *= Math.exp(-dt / 190);
  }
  dot.style.transform = `translate(${g.x * 12}px,${g.y * 12}px)`;
}

// ---------- Loop ----------
const STEP = 1000 / 120, TOP = 19;               // speed limit stops bricks passing through lines
let prev = performance.now(), acc = 0, drip = 0;
// Hidden tabs get no animation frames and slow timers, but a worker's timer keeps time.
let ticker;
function runHidden(on) {
  if (ticker) { ticker.terminate(); ticker = null; }
  if (!on) return;
  ticker = new Worker(URL.createObjectURL(new Blob(['setInterval(() => postMessage(0), 16)'], { type: 'text/javascript' })));
  ticker.onmessage = () => { if (document.hidden) advance(performance.now()); };
}
function frame(now) {
  render(advance(now));
  requestAnimationFrame(frame);
}
function advance(now) {
  const dt = Math.max(0, Math.min(50, now - prev)); prev = now; acc += dt; clock += dt;

  if (!started) { aim.x = Math.sin(clock / 2600) * 0.45; aim.y = 0.75; }
  const ease = 1 - Math.exp(-dt / 70);
  g.x += (aim.x - g.x) * ease; g.y += (aim.y - g.y) * ease;
  const w = started ? cfg.weight : 0.5;
  engine.gravity.x = g.x * w; engine.gravity.y = g.y * w;

  drip -= dt;
  if (drip < 0 && (!started || (cfg.rain && !fingers.size))) {
    drip = started ? rainGap() : 260;
    const m = Math.hypot(g.x, g.y) || 1, nx = -g.x / m, ny = -g.y / m;   // enter from the uphill side
    const side = Math.random() - 0.5;
    if (bricks.length < 60 || started) addBrick(W / 2 + nx * W / 2 + ny * side * W * 0.9, H / 2 + ny * H / 2 - nx * side * H * 0.9);
  }
  for (const f of fingers.values()) if (!f.line && clock - f.last > 150) {  // holding still pours a stream
    f.last = clock; f.lx = f.x; f.ly = f.y;
    addBrick(f.x + Math.random() * 16 - 8, f.y + Math.random() * 16 - 8, Math.random() * 4 - 2, Math.random() * 4 - 2);
  }

  let n = 0;
  while (acc >= STEP && n++ < 5) {
    const m = Math.hypot(g.x, g.y), dx = m > 0.2 ? g.x / m : 0, dy = m > 0.2 ? g.y / m : 1;
    for (const b of bricks) {
      if (b.falling) {                             // let go slowly, then gather speed
        b.falling = Math.min(14, b.falling * 1.011);
        Body.setVelocity(b, { x: b.velocity.x + (dx * b.falling - b.velocity.x) * 0.12, y: b.velocity.y + (dy * b.falling - b.velocity.y) * 0.12 });
      }
      if (b.speed > TOP) Body.setSpeed(b, TOP);
    }
    Engine.update(engine, STEP); acc -= STEP;
  }
  if (acc > STEP) acc = 0;

  let gone = false;
  for (const b of bricks) {
    if (b.fade && !b.falling) b.fade -= dt / 700;
    const p = b.position, off = b.falling && (p.x < -150 || p.y < -150 || p.x > W + 150 || p.y > H + 150);
    if (off || b.fade < 0 || !(Math.abs(p.x - W / 2) < W + 300 && Math.abs(p.y - H / 2) < H + 300)) { b.dead = gone = true; Composite.remove(world, b); }
  }
  if (gone) bricks = bricks.filter(b => !b.dead);
  if (!fingers.size && clock - busyAt > 700) $('bar').classList.remove('dim');
  return dt;
}

addEventListener('resize', resize);
resize(); sync();
requestAnimationFrame(frame);
window.__chromatic = { get state() { return { notes, heard, bricks: bricks.length, lines: lines.length, audio: ac && ac.state, voices: ringing.size, loaded: (sets[cfg.voice] || []).filter(Boolean).length, g: { ...g }, sensor,
  escaped: bricks.filter(b => !b.fade && (b.position.x < 0 || b.position.y < 0 || b.position.x > W || b.position.y > H)).length }; } };
}
