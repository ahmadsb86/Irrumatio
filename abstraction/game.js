// The page: drawing, input and animation. Every rule lives in engine.js.
'use strict';
const G = window.Grid;
const $ = id => document.getElementById(id);
const wait = ms => new Promise(done => setTimeout(done, ms));
const NAME = { blue: 'Blue', red: 'Red' };
const KIND = { ortho: 'line', cross: 'diagonal', zone: 'zone' };
const GLYPH = {
  ortho: '<path d="M12 2v20M2 12h20"/>',
  cross: '<path d="M4 4l16 16M20 4L4 20"/>',
  zone: '<rect x="4" y="4" width="16" height="16"/><circle cx="12" cy="12" r="3"/>',
};
const glyph = type => `<svg class="glyph" viewBox="0 0 24 24">${GLYPH[type]}</svg>`;

// ============ Game state and history ============
// timeline[0] is the start; `live` is the newest entry. `at` is the one on screen.
let timeline = [], at = 0, busy = false, hover = null;
const live = () => timeline[timeline.length - 1];
const shown = () => timeline[at];
const reviewing = () => at !== timeline.length - 1;
const SAVE_KEY = 'grid-game-v1';

function store(key, value) { try { localStorage.setItem(key, value); } catch { /* private window */ } }
function load(key) { try { return localStorage.getItem(key); } catch { return null; } }

function start(rules, seats) {
  if (busy) return;
  opponent.newGame(seats);
  timeline = [G.newGame(rules)];
  at = 0;
  clearPlans();
  buildBoard();
  store(SAVE_KEY, JSON.stringify(live()));
  draw();
  opponent.wake();
}
function push(state) {
  timeline.push(state);
  at = timeline.length - 1;
  store(SAVE_KEY, JSON.stringify(state));
}
function canUndo() {
  const prev = timeline[timeline.length - 2];
  return !busy && !reviewing() && opponent.myTurn() && !!prev && prev.turnNumber === live().turnNumber && !live().winner;
}
function undo() {
  if (!canUndo()) return;
  timeline.pop();
  at = timeline.length - 1;
  store(SAVE_KEY, JSON.stringify(live()));
  draw();
}
function review(to) {
  if (busy || to < 0 || to >= timeline.length) return;
  at = to;
  draw();
  opponent.wake();
}

// ============ Playing an action ============
async function play(action, byBot) {
  if (busy || (!byBot && !opponent.myTurn()) || reviewing() || !G.isLegal(live(), action)) return false;
  const before = live();
  const { state, events } = G.apply(before, action);
  clearPlans();
  const duel = events.find(e => e.type === 'duel'), score = events.find(e => e.type === 'score');
  const repeat = events.some(e => e.type === 'repeat');
  sound(action.type);
  if (duel || score || repeat) busy = true;
  if ((duel || score) && action.type !== 'end') {
    // Show the player arriving before showing what it led to.
    const arrive = G.clone(before);
    const target = action.type === 'hop' ? before.pieces.find(p => p.id === action.to) : null;
    const me = arrive.players[before.turn];
    me.row = target ? target.row : me.row + G.DIRS[action.dir][0];
    me.col = target ? target.col : me.col + G.DIRS[action.dir][1];
    arrive.moves -= target ? 1 : G.stepCost(before, before.turn, me.row, me.col);
    draw(arrive);
    await wait(260);
    if (duel) await showDuel(duel);
  }
  if (repeat) await showBanner('', 'Same position too often: both go home');
  if (score) await showScore(score, state);
  busy = false;
  push(state);
  draw();
  if (state.winner) showWinner(state);
  opponent.wake();
  return true;
}
async function follow(path) {
  for (const action of path) {
    if (!await play(action)) return;
    if (path.length > 1) await wait(110);
  }
}

async function showDuel(e) {
  const box = $('duel');
  box.innerHTML = `<h2>Duel</h2><div class="pair"><div class="fighter blue"></div>vs<div class="fighter red"></div></div><p></p>`;
  box.hidden = false;
  let skip = false;
  const onSkip = () => { skip = true; };
  box.addEventListener('click', onSkip);
  const f = { blue: box.querySelector('.fighter.blue'), red: box.querySelector('.fighter.red') };
  const light = t => { f[t].classList.add('lit'); f[G.other(t)].classList.remove('lit'); };
  // Fifteen flips that slow down and land on the winner.
  for (let i = 14; i >= 0 && !skip; i--) {
    light(i % 2 ? G.other(e.winner) : e.winner);
    beep(280 + (i % 2) * 60, .03, .04);
    await wait(50 + (14 - i) ** 2 * 1.1);
  }
  light(e.winner);
  f[e.winner].classList.add('won');
  box.querySelector('p').textContent = `${NAME[e.winner]} wins. ${NAME[G.other(e.winner)]} is sent home.`;
  sound('duel');
  await wait(1200);
  box.removeEventListener('click', onSkip);
  box.hidden = true;
}
async function showScore(e, state) {
  sound('score');
  await showBanner(e.team, `${NAME[e.team]} scores  ${state.score.blue} – ${state.score.red}`);
}
async function showBanner(team, text) {
  const b = $('banner');
  b.className = team + ' show';
  b.textContent = text;
  await wait(1300);
  b.classList.remove('show');
}
function showWinner(s) {
  $('over-title').textContent = `${NAME[s.winner]} wins`;
  $('over-text').textContent = `${s.score.blue} – ${s.score.red} after ${s.turnNumber} turns.`;
  $('over').showModal();
}

// ============ Drawing ============
let cells = [];
const tokens = new Map();

function buildBoard() {
  const n = live().rules.size, board = $('board');
  $('board-grid').style.setProperty('--n', n);
  board.innerHTML = '';
  $('tokens').innerHTML = '';
  tokens.clear();
  cells = [];
  for (let r = 0; r < n; r++) {
    cells.push([]);
    for (let c = 0; c < n; c++) {
      const el = document.createElement('div');
      el.dataset.row = r;
      el.dataset.col = c;
      board.appendChild(el);
      cells[r].push(el);
    }
  }
  $('lines').setAttribute('viewBox', `0 0 ${n} ${n}`);
  fit();
}
function fit() {
  const n = live().rules.size, narrow = innerWidth <= 860;
  const panel = document.body.classList.contains('fs') || narrow ? 0 : 284;
  const room = Math.min(innerWidth - panel - 56, narrow ? Infinity : innerHeight - 140);
  document.documentElement.style.setProperty('--cell', Math.max(24, Math.min(76, Math.floor(room / n))) + 'px');
}

function token(key, className, html) {
  let el = tokens.get(key);
  if (!el) {
    el = document.createElement('div');
    el.innerHTML = html;
    tokens.set(key, el);
    $('tokens').appendChild(el);
  }
  el.className = 'token ' + className;
  return el;
}
function put(el, tile) {
  el.style.setProperty('--r', tile.row);
  el.style.setProperty('--c', tile.col);
}

function draw(override) {
  const s = override || shown();
  const active = !busy && !reviewing() && !s.winner && opponent.myTurn();
  const me = s.players[s.turn], load = G.carried(s, s.turn);
  const reach = active ? G.reachable(s) : new Map();
  const hops = active && s.moves > 0 ? G.hopTargets(s, s.turn) : [];
  const n = s.rules.size;

  document.body.classList.toggle('turn-blue', s.turn === 'blue');
  document.body.classList.toggle('turn-red', s.turn === 'red');

  for (let r = 0; r < n; r++) for (let c = 0; c < n; c++) {
    const blue = G.isHeld(s, 'blue', r, c), red = G.isHeld(s, 'red', r, c), to = reach.get(r + ',' + c);
    const el = cells[r][c];
    el.className = ['cell', (r + c) % 2 && 'dark',
      blue && red ? 'hl-both' : blue ? 'hl-blue' : red && 'hl-red',
      r === 0 && 'goal-blue', r === n - 1 && 'goal-red',
      to && 'can', to && to.duel && 'duel', to && to.score && 'score',
      active && load && s.moves > 0 && G.canPlaceAt(s, load, r, c) && 'placeable',
      plans.tiles.has(r + ',' + c) && 'plan'].filter(Boolean).join(' ');
    el.dataset.cost = to && !G.pieceAt(s, r, c) ? to.cost : '';
  }

  for (const p of s.pieces) {
    const el = token(p.id, `piece ${p.team}${p.heldBy ? ' held' : ''}`, `<div class="body">${glyph(p.type)}</div>`);
    put(el, p.heldBy ? s.players[p.heldBy] : p);
    const i = hops.findIndex(h => h.id === p.id), old = el.querySelector('.hop');
    if (old) old.remove();
    if (i >= 0) el.insertAdjacentHTML('beforeend', `<span class="hop">${i + 1}</span>`);
  }
  for (const team of G.TEAMS) {
    const tile = s.players[team], mine = s.turn === team && !s.winner;
    const el = token(team, `player ${team}${mine ? ' active' : ''}${G.pieceAt(s, tile.row, tile.col) ? ' on-piece' : ''}`, '<div class="disc"></div>');
    el.firstChild.textContent = mine ? s.moves : '';
    put(el, tile);
  }

  drawLines(s, hops);
  drawPanel(s, active, load, hops);
  drawBots();
}

function svgLine(a, b, className) {
  // Stop short of the pieces at both ends.
  const dx = b.col - a.col, dy = b.row - a.row, k = .37 / Math.max(Math.abs(dx), Math.abs(dy));
  return `<line class="${className}" x1="${a.col + .5 + dx * k}" y1="${a.row + .5 + dy * k}" x2="${b.col + .5 - dx * k}" y2="${b.row + .5 - dy * k}"/>`;
}
function drawLines(s, hops) {
  const now = G.resolveLinks(s), me = s.players[s.turn];
  const here = G.pieceAt(s, me.row, me.col), usable = new Set(hops.map(h => h.id));
  let html = now.cut.map(l => svgLine(l.a, l.b, `link cut ${l.team}`)).join('');

  // While carrying, show what placing here (or on the hovered tile) would do.
  let preview = null;
  if (!busy && !reviewing() && !s.winner && opponent.myTurn()) {
    preview = (hover && G.previewPlace(s, hover.row, hover.col)) || G.previewPlace(s, me.row, me.col);
  }
  const stays = preview && new Set(preview.live.map(l => l.key));
  for (const l of now.live) {
    const use = here && (l.a.id === here.id && usable.has(l.b.id) || l.b.id === here.id && usable.has(l.a.id));
    const lost = stays && !stays.has(l.key);
    html += svgLine(l.a, l.b, `link ${l.team}${use ? ' usable' : ''}${lost ? ' would-cut' : ''}`);
  }
  if (preview) {
    const had = new Set(now.live.map(l => l.key));
    for (const l of preview.live) if (!had.has(l.key)) html += svgLine(l.a, l.b, `link would-form ${l.team}`);
  }
  $('lines').innerHTML = html + plans.arrows.map(a => arrow(a, 'arrow')).join('') +
    (plans.preview ? arrow(plans.preview, 'arrow preview') : '');
}

function drawPanel(s, active, load, hops) {
  for (const team of G.TEAMS) {
    const side = $('side-' + team);
    side.classList.toggle('active', s.turn === team);
    side.querySelector('.name').title = opponent.seatName(team);
    side.querySelector('.num').textContent = s.score[team];
    side.querySelector('.pips').innerHTML = Array.from({ length: s.rules.pointsToWin },
      (_, i) => `<i class="${i < s.score[team] ? 'on' : ''}"></i>`).join('');
  }
  $('status').textContent = `first to ${s.rules.pointsToWin}`;
  $('turnbox').className = 'turnbox ' + (s.winner || s.turn);
  $('who').textContent = s.winner ? `${NAME[s.winner]} wins` : `${NAME[s.turn]} to move`;
  $('moves').innerHTML = Array.from({ length: s.rules.movesPerTurn }, (_, i) => `<i class="${i < s.moves ? 'on' : ''}"></i>`).join('') +
    `<span>${s.moves} left</span>`;
  $('hand').textContent = load ? `Carrying a ${KIND[load.type]} piece.` : 'Hands free.';

  const legal = active ? G.legalActions(s) : [], can = t => legal.some(a => a.type === t);
  const back = load && load.row === s.players[s.turn].row && load.col === s.players[s.turn].col;
  $('carry-btn').firstElementChild.textContent = !load ? 'Pick up' : back ? 'Put back' : 'Place piece';
  $('carry-btn').disabled = !can('pickup') && !can('place');
  $('undo-btn').disabled = !canUndo();
  $('end-btn').disabled = !active;
  $('end-btn').classList.toggle('ready', active && s.moves === 0);
  $('review-label').textContent = reviewing() ? `turn ${s.turnNumber} of ${live().turnNumber}` : `turn ${s.turnNumber}`;
  $('back-btn').disabled = busy || at === 0;
  $('fwd-btn').disabled = busy || !reviewing();

  let text = '';
  if (!reviewing() && !s.winner && !opponent.myTurn()) text = opponent.paused ? 'Paused.' : `${NAME[s.turn]} (${opponent.seatName(s.turn)}) is playing.`;
  else if (reviewing()) text = 'Looking back. Press ] until the end to keep playing.';
  else if (active) {
    if (s.moves === 0) text = 'No moves left. Press Enter to end your turn.';
    else if (load && can('place') && !back) text = 'Press Space to place the piece here. Gold lines show what would link.';
    else if (load) text = 'Carry the piece to a tile with a gold corner.';
    else if (hops.length) text = 'This piece is a portal. Press a number to teleport.';
    else if (can('pickup')) text = 'Press Space to pick this piece up.';
    else text = `${NAME[s.turn]} scores on the ${s.turn === 'blue' ? 'top' : 'bottom'} row.`;
  }
  hint(text);
}
function hint(text, warn) {
  $('hint').textContent = text;
  $('hint').className = 'hint' + (warn ? ' warn' : '');
}
function refuse(text) { hint(text, true); beep(120, .08, .06); }

// ============ Input ============
function step(dir) {
  const s = live(), me = s.players[s.turn];
  if (busy || reviewing() || s.winner || !opponent.myTurn()) return;
  const r = me.row + G.DIRS[dir][0], c = me.col + G.DIRS[dir][1];
  if (r < 0 || c < 0 || r >= s.rules.size || c >= s.rules.size) return;
  if (G.isLegal(s, { type: 'step', dir })) { play({ type: 'step', dir }); return; }
  const cost = G.stepCost(s, s.turn, r, c);
  cells[r][c].classList.add('no');
  setTimeout(() => cells[r][c] && cells[r][c].classList.remove('no'), 280);
  refuse(s.moves === 0 ? 'No moves left. Press Enter to end your turn, or Z to undo.'
    : cost > 9 ? 'You can only walk on ground your team holds.'
    : `That tile costs ${cost} moves because ${s.rules.walk === 'enemy-rough' ? 'your opponent holds it' : 'your team doesn\'t hold it'}.`);
}
function carry() {
  const s = live(), me = s.players[s.turn], load = G.carried(s, s.turn);
  if (busy || reviewing() || s.winner || !opponent.myTurn()) return;
  const type = load ? 'place' : 'pickup';
  if (G.isLegal(s, { type })) { play({ type }); return; }
  if (!load) refuse('Stand on one of your own pieces to pick it up.');
  else if (G.pieceAt(s, me.row, me.col)) refuse('There is already a piece on this tile.');
  else if (me.row === G.goalRow(s.rules, s.turn)) refuse('You can\'t place a piece on the row you score in.');
  else if (!G.canPlaceAt(s, load, me.row, me.col)) refuse('You can only place on ground your team already holds.');
  else refuse('Placing costs 1 move and you have none left.');
}
function hopNumber(i) {
  const s = live();
  if (busy || reviewing() || s.winner || s.moves < 1 || !opponent.myTurn()) return;
  const target = G.hopTargets(s, s.turn)[i];
  if (target) play({ type: 'hop', to: target.id });
}
const endTurn = () => play({ type: 'end' });

const KEYS = {
  w: () => step('up'), a: () => step('left'), s: () => step('down'), d: () => step('right'),
  arrowup: () => step('up'), arrowleft: () => step('left'), arrowdown: () => step('down'), arrowright: () => step('right'),
  ' ': carry, enter: endTurn, z: undo, backspace: undo, f: toggleBoardOnly,
  '[': () => review(at - 1), ']': () => review(at + 1), h: () => openHelp(),
};
document.addEventListener('keydown', e => {
  if (document.querySelector('dialog[open]')) return;
  if (e.ctrlKey || e.metaKey || e.altKey) return;
  if (busy) { if (!$('duel').hidden) $('duel').click(); e.preventDefault(); return; }
  const key = e.key.toLowerCase();
  if (key === 'escape') { if (document.body.classList.contains('fs')) toggleBoardOnly(); return; }
  if ((key === 'enter' || key === ' ') && e.target.closest('button')) return; // a tabbed-to button
  const run = KEYS[key] || (/^[1-9]$/.test(key) ? () => hopNumber(key - 1) : null);
  if (!run) return;
  e.preventDefault();
  if (e.repeat && (key === 'enter' || key === ' ')) return;
  run();
});

const tileOf = e => {
  const box = $('board').getBoundingClientRect(), n = live().rules.size;
  const row = Math.floor((e.clientY - box.top) / box.height * n), col = Math.floor((e.clientX - box.left) / box.width * n);
  return row >= 0 && col >= 0 && row < n && col < n ? { row, col } : null;
};
$('board').addEventListener('click', e => {
  const t = tileOf(e);
  if (!t || busy || reviewing() || !opponent.myTurn()) return;
  const s = live(), me = s.players[s.turn];
  if (plans.arrows.length || plans.tiles.size) { clearPlans(); draw(); }
  if (t.row === me.row && t.col === me.col) { carry(); return; }
  const to = G.reachable(s).get(t.row + ',' + t.col);
  if (to) follow(to.path);
});
$('board').addEventListener('mousemove', e => {
  const t = tileOf(e);
  if (busy || reviewing() || !opponent.myTurn() || (t && hover && t.row === hover.row && t.col === hover.col)) return;
  hover = t;
  const s = live(), to = t && G.reachable(s).get(t.row + ',' + t.col);
  document.querySelectorAll('.cell.route').forEach(el => el.classList.remove('route'));
  if (to) {
    let p = s;
    for (const a of to.path.slice(0, -1)) {
      p = G.apply(p, a).state;
      cells[p.players[s.turn].row][p.players[s.turn].col].classList.add('route');
    }
  }
  drawLines(s, s.moves > 0 ? G.hopTargets(s, s.turn) : []);
});
$('board').addEventListener('mouseleave', () => { hover = null; if (!busy) draw(); });

// ============ Planning marks (right-click a tile, right-drag an arrow) ============
const plans = { tiles: new Set(), arrows: [], preview: null, from: null };
function clearPlans() { plans.tiles.clear(); plans.arrows = []; plans.preview = plans.from = null; }
const sameTile = (a, b) => a.row === b.row && a.col === b.col;

function arrow({ from, to }, className) {
  const dx = to.col - from.col, dy = to.row - from.row, len = Math.hypot(dx, dy), x = dx / len, y = dy / len;
  const tip = [to.col + .5 - x * .15, to.row + .5 - y * .15], base = [tip[0] - x * .42, tip[1] - y * .42];
  return `<g class="${className}"><line x1="${from.col + .5 + x * .15}" y1="${from.row + .5 + y * .15}" x2="${base[0]}" y2="${base[1]}"/>` +
    `<polygon stroke="none" points="${tip} ${base[0] - y * .22},${base[1] + x * .22} ${base[0] + y * .22},${base[1] - x * .22}"/></g>`;
}
// Shift snaps an arrow to the nearest 45 degrees.
function arrowEnd(from, to, snap) {
  if (!snap || sameTile(from, to)) return to;
  const dr = to.row - from.row, dc = to.col - from.col, n = live().rules.size;
  const turn = Math.round(Math.atan2(dr, dc) / (Math.PI / 4)) * Math.PI / 4;
  const ur = Math.round(Math.sin(turn)), uc = Math.round(Math.cos(turn));
  let len = Math.max(Math.abs(dr), Math.abs(dc));
  const inside = k => [from.row + ur * k, from.col + uc * k].every(v => v >= 0 && v < n);
  while (len > 0 && !inside(len)) len--;
  return { row: from.row + ur * len, col: from.col + uc * len };
}
$('board-grid').addEventListener('contextmenu', e => e.preventDefault());
$('board').addEventListener('mousedown', e => { if (e.button === 2) plans.from = tileOf(e); });
document.addEventListener('mousemove', e => {
  if (!plans.from || busy) return;
  const t = tileOf(e), to = t && arrowEnd(plans.from, t, e.shiftKey);
  plans.preview = to && !sameTile(plans.from, to) ? { from: plans.from, to } : null;
  drawLines(shown(), []);
});
document.addEventListener('mouseup', e => {
  if (e.button !== 2 || !plans.from) return;
  const from = plans.from, t = tileOf(e), to = t && arrowEnd(from, t, e.shiftKey);
  plans.from = plans.preview = null;
  if (to && sameTile(from, to)) {
    const key = from.row + ',' + from.col;
    if (!plans.tiles.delete(key)) plans.tiles.add(key);
  } else if (to) {
    const i = plans.arrows.findIndex(a => sameTile(a.from, from) && sameTile(a.to, to));
    if (i >= 0) plans.arrows.splice(i, 1);
    else plans.arrows.push({ from, to });
  }
  if (!busy) draw();
});

// ============ Sound ============
let audio = null, muted = load('grid-muted') === '1';
function beep(freq, length, volume, delay = 0) {
  if (muted) return;
  audio = audio || new AudioContext();
  const t = audio.currentTime + delay, osc = audio.createOscillator(), gain = audio.createGain();
  osc.type = 'triangle';
  osc.frequency.value = freq;
  gain.gain.setValueAtTime(volume, t);
  gain.gain.exponentialRampToValueAtTime(.0001, t + length);
  osc.connect(gain).connect(audio.destination);
  osc.start(t);
  osc.stop(t + length);
}
function sound(name) {
  const notes = { step: [[220, .06]], hop: [[440, .08], [660, .12]], pickup: [[330, .07]], place: [[200, .12]],
    end: [[180, .05]], duel: [[330, .1], [495, .25]], score: [[392, .12], [494, .12], [587, .3]] }[name] || [];
  notes.forEach(([f, len], i) => beep(f, len, .08, i * .08));
}
function drawSound() { $('sound-btn').textContent = muted ? 'Sound off' : 'Sound on'; }

// ============ Panel buttons and dialogs ============
function toggleBoardOnly() { document.body.classList.toggle('fs'); fit(); }
function openHelp() {
  const r = live().rules, rough = { rough: 'ground your team doesn\'t hold', 'enemy-rough': 'ground your opponent holds' }[r.walk];
  document.querySelector('[data-rule=movesPerTurn]').textContent = r.movesPerTurn;
  $('costs').innerHTML = [
    [r.walk === 'held' ? 'Step onto ground your team holds (nothing else is walkable)' : r.walk === 'free' ? 'Step in one of 4 directions' : 'Step onto your own ground', '1'],
    rough && [`Step onto ${rough}`, '2'],
    ['Teleport along a link', '1'], ['Place the piece you carry', '1'], ['Pick up a piece, or put it back', 'free'],
  ].filter(Boolean).map(([a, b]) => `<tr><td>${a}</td><td>${b}</td></tr>`).join('');
  $('types').innerHTML = `<div>${glyph('ortho')}<b>Line</b> holds its row and column</div>` +
    `<div>${glyph('cross')}<b>Diagonal</b> holds both diagonals</div><div>${glyph('zone')}<b>Zone</b> holds the 8 tiles around it</div>`;
  $('cut-text').textContent = {
    'new-wins': 'If your link crosses an opponent\'s link, the newer one cuts the older one. A link is as new as the last piece placed on it. A cut link comes back if whatever cut it goes away.',
    block: 'A new link can\'t form across an opponent\'s older one.', shorter: 'If two opposing links cross, the shorter one survives.',
    annihilate: 'If two opposing links cross, both vanish.' }[r.cutMode] || 'Links may cross freely.';
  $('repeat-text').textContent = !r.repeatLimit ? 'Positions may repeat forever.' : `If the same position comes up ${r.repeatLimit} times, ` +
    (r.repeatPenalty ? 'whoever repeated it last gives away a point and both players go home.' : 'both players go home and nobody scores.');
  $('restrict-text').textContent = r.restrict ? ' that your team already holds' : '';
  $('edge-text').textContent = r.groundEdge ? ` A player who is the only one holding the tile gets ${Math.round(r.groundEdge * 100)}% better odds.` : '';
  $('duel-text').textContent = r.duelChance === .5 ? '50/50 chance' : `${Math.round(r.duelChance * 100)}% chance for the attacker`;
  $('help').showModal();
}
function openSetup() {
  const r = live().rules, form = $('setup-form');
  for (const el of form.querySelectorAll('select')) el.value = el.dataset.seat ? opponent.seats[el.dataset.seat] : String(r[el.name] ?? '');
  $('setup').returnValue = '';
  $('setup').showModal();
}
$('setup').addEventListener('close', () => {
  if ($('setup').returnValue !== 'start') return;
  const rules = {}, seats = {};
  for (const [name, v] of new FormData($('setup-form'))) {
    if (name.startsWith('seat-')) { seats[name.slice(5)] = v; continue; }
    rules[name] = v === '' ? null : v === 'true' ? true : v === 'false' ? false : /^[\d.]+$/.test(v) ? Number(v) : v;
  }
  start(rules, seats);
});
$('over').addEventListener('close', () => { if ($('over').returnValue === 'again') start(live().rules); });

const click = (id, fn) => $(id).addEventListener('click', () => { $(id).blur(); fn(); });
click('carry-btn', carry);
click('undo-btn', undo);
click('end-btn', endTurn);
click('back-btn', () => review(at - 1));
click('fwd-btn', () => review(at + 1));
click('help-btn', openHelp);
click('new-btn', () => { if (!busy) openSetup(); });
click('fs-btn', toggleBoardOnly);
click('sound-btn', () => { muted = !muted; store('grid-muted', muted ? '1' : '0'); drawSound(); });
click('pause-btn', () => { opponent.paused = !opponent.paused; draw(); opponent.wake(); });
click('step-btn', () => opponent.wake(true));
addEventListener('resize', fit);

// ============ Boot ============
drawSound();
opponent.load();
let saved = null;
try { saved = JSON.parse(load(SAVE_KEY)); } catch { /* unreadable save: start fresh */ }
if (saved && saved.rules && !saved.winner) {
  timeline = [saved];
  buildBoard();
  draw();
  opponent.wake();
} else {
  start();
  openHelp();
}
