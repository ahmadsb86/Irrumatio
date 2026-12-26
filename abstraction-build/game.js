// The page: input, turns, computer players and history. Rules live in the engines.
'use strict';
const wait = ms => new Promise(done => setTimeout(done, ms));
const LEVELS = { // futures looked at per action
  easy: { name: 'Easy bot', visits: 60 }, medium: { name: 'Medium bot', visits: 600 },
  hard: { name: 'Hard bot', visits: 6000 }, max: { name: 'Strongest bot', visits: 40000 },
};
const TOOLS = { step: 'Move', floor: 'Floor', rampUp: 'Ramp up', rampDown: 'Ramp down', break: 'Break', leap: 'Leap', beam: 'Beam', pillar: 'Pillar' };
const SAVE = 'build-setup-v1';
const store = (k, v) => { try { localStorage.setItem(k, v); } catch { /* private window */ } };
const recall = k => { try { return JSON.parse(localStorage.getItem(k)); } catch { return null; } };

let mode = MODES[0], G = mode.G, seats = ['human', 'medium'], rules = {};
let timeline = [], at = 0, busy = false, tool = 'step', paused = false, game = 0, chance = null, bots = [null, null], thinking = false;
const live = () => timeline[timeline.length - 1], shown = () => timeline[at], reviewing = () => at !== timeline.length - 1;
const isBot = t => seats[t] !== 'human', seatName = t => (isBot(t) ? LEVELS[seats[t]].name : 'Human');
const myTurn = () => !busy && !reviewing() && live().winner < 0 && !isBot(live().turn);

function start(setup) {
  mode = MODES.find(m => m.id === setup.mode) || MODES[0];
  G = mode.G; seats = setup.seats; rules = setup.points ? { pointsToWin: +setup.points } : {};
  store(SAVE, JSON.stringify(setup));
  game++; busy = false; paused = false; chance = null; bots = [null, null]; tool = 'step';
  timeline = [G.newGame(rules)]; at = 0;
  $('board').innerHTML = ''; $('duel').hidden = true;
  buildTools();
  draw();
  wake();
}

// ============ Playing ============
async function play(a) {
  if (busy || live().winner >= 0) return false;
  const now = game, before = live(), s = G.clone(before), p = G.chance(before, a);
  const won = p < 0 || Math.random() < p;
  s.log = [];
  G.apply(s, a, won);
  const events = s.log;
  s.log = null;
  s.last = a;
  busy = true;
  tool = 'step';
  if (p >= 0) {
    const arrive = G.clone(before);
    arrive.pos[before.turn] = landing(before, a);
    { view.players(G, arrive); await wait(260); }
    await showDuel(before.turn, won, p);
  }
  if (now !== game) return false;
  timeline.push(s); at = timeline.length - 1;
  const point = events.find(e => e.type === 'point'), fall = events.find(e => e.type === 'fall');
  if (fall) await banner(TEAM[fall.team], `${NAME[fall.team]} falls`);
  if (now !== game) return false;
  if (point) await banner(TEAM[point.team], `${NAME[point.team]} scores  ${s.score[0]} – ${s.score[1]}`);
  if (now !== game) return false;
  busy = false;
  draw();
  if (s.winner >= 0) {
    $('over-title').textContent = `${NAME[s.winner]} wins`;
    $('over-text').textContent = `${s.score[0]} – ${s.score[1]} after ${s.turnNo} turns.`;
    $('over').showModal();
  }
  wake();
  return true;
}
async function showDuel(t, won, p) {
  const box = $('duel'), winner = won ? t : 1 - t;
  box.innerHTML = `<h2>Duel</h2><p>${NAME[t]} attacks with a ${Math.round(p * 100)}% chance</p><div class="pair"><div class="fighter blue"></div>vs<div class="fighter red"></div></div>`;
  box.hidden = false;
  const f = box.querySelectorAll('.fighter');
  if (p > 0 && p < 1) for (let i = 9; i >= 0; i--) {
    const lit = i % 2 ? 1 - winner : winner;
    f[lit].classList.add('lit'); f[1 - lit].classList.remove('lit');
    await wait(50 + (9 - i) ** 2 * 1.6);
  }
  f[winner].classList.add('lit', 'won'); f[1 - winner].classList.remove('lit');
  await wait(750);
  box.hidden = true;
}
async function banner(team, text) {
  const b = $('banner');
  b.className = team + ' show'; b.textContent = text;
  draw(true);
  await wait(1000);
  b.classList.remove('show');
}

// ============ Computer players ============
async function wake(once) {
  if (thinking || busy || reviewing() || live().winner >= 0 || !isBot(live().turn) || (paused && !once)) return;
  thinking = true;
  const now = game, s = live(), t = s.turn, pace = +$('bot-speed').value, began = performance.now();
  drawBots();
  bots[t] = bots[t] || window.BuildBot.makeBot(G, rules, { opening: 4, jitter: 0.15 });
  const search = bots[t].think(s), goal = LEVELS[seats[t]].visits;
  // Think in slices of a few milliseconds so the page keeps drawing.
  while (search.top.n < goal && now === game) {
    const until = performance.now() + 14;
    while (search.top.n < goal && performance.now() < until) search.visits(20);
    await wait(0);
  }
  await wait(Math.max(0, pace - (performance.now() - began)));
  thinking = false;
  if (now !== game) { wake(); return; }
  if (reviewing() || live() !== s) return;
  chance = search.blueChance();
  await play(search.best().a);
}
function drawBots() {
  const any = isBot(0) || isBot(1);
  $('bot-box').hidden = !any;
  $('bot-chance').hidden = chance === null;
  const pct = Math.round((chance || 0) * 100);
  $('bot-bar').style.width = pct + '%';
  $('bot-text').textContent = `Bot's estimate: Blue ${pct}%, Red ${100 - pct}%`;
  $('bot-controls').hidden = !(isBot(0) && isBot(1));
  $('pause-btn').textContent = paused ? 'Resume' : 'Pause';
  $('step-btn').disabled = !paused;
}

// ============ Drawing ============
const extraTools = () => G.ACTION_NAMES.map((name, i) => ({ name, i })).filter(x => x.i !== 5 && x.name && x.name !== 'run' && G.ACTION_NAMES.indexOf(x.name) === x.i);
// The cell an action is about: next to you, or two away for leaps and long breaks.
const landing = (s, a) => {
  const c = s.pos[s.turn], type = a >> 2, d = a & 3;
  return type === G.RUN && G.runTo ? G.runTo(s, s.turn, c, d) : type === G.LEAP && G.leapTo ? G.leapTo(s, c, d) : type === G.FAR && G.farPiece ? G.farPiece(s, c, d) : s.g.near[c * 4 + d];
};
// Did going from s to y score or take a flag for whoever moved?
const scores = (s, y) => y.score[s.turn] > s.score[s.turn] || !!(y.held && y.held[s.turn] > s.held[s.turn]);
const toolLabel = name => (mode.info.actions && mode.info.actions[name]) || TOOLS[name] || name;
function buildTools() {
  $('tools').innerHTML = extraTools().map((x, k) => `<button class="btn small tool" data-tool="${x.name}"><span>${toolLabel(x.name)}</span><kbd>${k + 1}</kbd></button>`).join('');
}
function pickTool(name) {
  if (!myTurn()) return;
  const list = options(name);
  if (!list.length) { hint(`${toolLabel(name)}: nothing to do from here.`, true); return; }
  if (name === 'pillar' || (mode.info.instant && mode.info.instant.includes(name))) { play(list[0]); return; }
  tool = tool === name ? 'step' : name;
  draw();
}
const options = name => G.legal(live()).filter(a => a !== G.END && G.ACTION_NAMES[a >> 2] === name);

// Cells reachable by walking on this turn, with the way there. Stops at duels and points.
function walks(s) {
  const found = new Map(), queue = [[s, []]];
  while (queue.length) {
    const [x, path] = queue.shift();
    for (const a of G.legal(x)) {
      if (a >= 4 && a >> 2 !== G.RUN) continue;
      const n = landing(x, a);
      if (n === s.pos[s.turn] || found.has(n)) continue;
      const duel = G.chance(x, a), way = path.concat(a);
      const y = G.clone(x);
      G.apply(y, a, true);
      found.set(n, { path: way, duel, score: scores(s, y) });
      if (duel < 0) { if (y.turn === s.turn && y.winner < 0 && y.score[0] === s.score[0] && y.score[1] === s.score[1]) queue.push([y, way]); }
    }
  }
  return found;
}
function targetsNow() {
  const out = new Map(), s = live();
  if (!myTurn()) return out;
  if (tool === 'step') {
    for (const [c, w] of walks(s)) out.set(c, { path: w.path, className: w.duel >= 0 ? 'duel' : w.score ? 'goal' : 'walk', label: w.duel >= 0 ? Math.round(w.duel * 100) + '%' : '' });
    return out;
  }
  for (const a of options(tool)) {
    const n = landing(s, a), y = G.clone(s), p = G.chance(s, a);
    G.apply(y, a, true);
    if (G.BEAM && a >> 2 === G.BEAM) { // a beam is several cells: click any of them
      for (let c = 0; c < s.g.N; c++) if (y.kind[c] && !s.kind[c]) out.set(c, { path: [a], className: 'build', ghost: [y.kind[c], y.ht[c]], label: '' });
      continue;
    }
    const className = tool === 'break' ? 'break' : tool === 'leap' ? (p >= 0 ? 'duel' : scores(s, y) ? 'goal' : 'walk') : 'build';
    out.set(n, { path: [a], className, ghost: className === 'build' ? [y.kind[n], y.ht[n]] : null, label: p >= 0 ? Math.round(p * 100) + '%' : '' });
  }
  return out;
}
let targets = new Map();
function draw(still) {
  const s = shown();
  targets = still ? new Map() : targetsNow();
  document.body.classList.toggle('turn-blue', s.turn === 0);
  document.body.classList.toggle('turn-red', s.turn === 1);
  view.board(G, s, targets);
  for (const t of [0, 1]) {
    const side = $('side-' + t);
    side.classList.toggle('active', s.turn === t);
    side.querySelector('.num').textContent = s.score[t];
    side.querySelector('.pips').innerHTML = Array.from({ length: s.R.pointsToWin }, (_, i) => `<i class="${i < s.score[t] ? 'on' : ''}"></i>`).join('');
    side.title = seatName(t);
  }
  $('status').textContent = `${mode.info.name}${s.R.clock ? ` · ${Math.max(0, s.R.clock - s.clock)} turns left` : ''}`;
  $('turnbox').className = 'turnbox ' + TEAM[s.winner >= 0 ? s.winner : s.turn];
  $('who').textContent = s.winner >= 0 ? `${NAME[s.winner]} wins` : `${NAME[s.turn]} to move`;
  $('moves').innerHTML = Array.from({ length: Math.max(s.R.actions, s.left) }, (_, i) => `<i class="${i < s.left ? 'on' : ''}"></i>`).join('') + `<span>${s.left} left</span>`;
  $('stock').innerHTML = `Build points: <b class="blue">${s.stock[0]}</b> / <b class="red">${s.stock[1]}</b>`;
  const mine = myTurn();
  document.querySelectorAll('.tool').forEach(b => {
    b.classList.toggle('on', b.dataset.tool === tool && mine);
    b.disabled = !mine || !options(b.dataset.tool).length;
  });
  $('end-btn').disabled = !mine;
  $('undo-btn').disabled = busy || takeBackTo() < 0;
  $('review-label').textContent = reviewing() ? `turn ${s.turnNo} of ${live().turnNo}` : `turn ${s.turnNo}`;
  $('back-btn').disabled = busy || at === 0;
  $('fwd-btn').disabled = busy || !reviewing();
  $('goal').textContent = mode.info.goal && !mode.info.hintGoal ? mode.info.goal(s) : '';
  hint(reviewing() ? 'Looking back. Press ] until the end to keep playing.' : s.winner >= 0 ? '' : !mine ? (busy ? '' : paused ? 'Paused.' : `${NAME[s.turn]} (${seatName(s.turn)}) is thinking.`)
    : tool === 'step' ? `${mode.info.hintGoal ? mode.info.goal(s) : `${NAME[s.turn]} scores at the ${s.turn ? 'bottom' : 'top'}.`} Click a tile to move there, or an empty one beside you to build a floor.`
      : `${toolLabel(tool)}: choose a direction. Escape to cancel.`);
  drawBots();
}
function hint(text, warn) { $('hint').textContent = text; $('hint').className = 'hint' + (warn ? ' warn' : ''); }

// ============ Input ============
function direction(d) {
  if (!myTurn()) return;
  const a = options(tool).find(x => (x & 3) === d);
  if (a !== undefined) { play(a); return; }
  const s = live(), n = s.g.near[s.pos[s.turn] * 4 + d];
  hint(tool !== 'step' ? `You can't use ${toolLabel(tool).toLowerCase()} there.` : n < 0 ? 'That is the edge of the board.'
    : !s.kind[n] ? 'Nothing to stand on there. Build a floor or a ramp first.' : 'You can\'t step there. If it is higher than you, you need a ramp up to it.', true);
}
async function follow(path) { for (const a of path) { if (!G.legal(live()).includes(a) || !await play(a)) return; if (path.length > 1) await wait(120); } }
$('board').addEventListener('click', e => {
  const el = e.target.closest('[data-cell]');
  if (!el || !myTurn()) return;
  const c = +el.dataset.cell, t = targets.get(c), s = live();
  if (t) { follow(t.path); return; }
  if (tool !== 'step') { tool = 'step'; draw(); return; }
  for (let d = 0; d < 4; d++) if (s.g.near[s.pos[s.turn] * 4 + d] === c && !s.kind[c]) {
    const a = G.BUILD_FLOOR * 4 + d;
    if (G.legal(s).includes(a)) play(a); else hint('You can\'t build a floor there.', true);
  }
});
$('tools').addEventListener('click', e => { const b = e.target.closest('.tool'); if (b) { b.blur(); pickTool(b.dataset.tool); } });
// The position before your last action, skipping back over the bot's reply.
function takeBackTo() {
  if (reviewing()) return -1;
  for (let i = timeline.length - 2; i >= 0; i--) if (!isBot(timeline[i].turn)) return i;
  return -1;
}
function takeBack() {
  const i = takeBackTo();
  if (busy || i < 0) return;
  game++; thinking = false;
  timeline.length = i + 1; at = i; tool = 'step';
  draw();
}
function review(to) { if (busy || to < 0 || to >= timeline.length) return; at = to; draw(); wake(); }
const endTurn = () => { if (myTurn()) play(G.END); };
const KEYS = { w: () => direction(0), arrowup: () => direction(0), d: () => direction(1), arrowright: () => direction(1), s: () => direction(2), arrowdown: () => direction(2),
  a: () => direction(3), arrowleft: () => direction(3), enter: endTurn, z: takeBack, backspace: takeBack, '[': () => review(at - 1), ']': () => review(at + 1),
  escape: () => { tool = 'step'; draw(); } };
document.addEventListener('keydown', e => {
  if (document.querySelector('dialog[open]') || e.ctrlKey || e.metaKey || e.altKey) return;
  const key = e.key.toLowerCase();
  if (key === 'enter' && e.target.closest('button')) return;
  const run = KEYS[key] || (/^[1-9]$/.test(key) && extraTools()[key - 1] ? () => pickTool(extraTools()[key - 1].name) : null);
  if (run && !busy) { e.preventDefault(); if (!(e.repeat && key === 'enter')) run(); }
});

// ============ Buttons and dialogs ============
function openHelp() {
  $('help-title').textContent = mode.info.name;
  $('help-tag').textContent = mode.info.tagline || '';
  $('help-rules').innerHTML = (mode.info.rules || []).map(r => `<li>${r}</li>`).join('');
  $('help').showModal();
}
function openSetup() {
  const f = $('setup-form'), tag = () => { $('mode-tag').textContent = (MODES.find(m => m.id === f.mode.value).info.tagline) || ''; };
  f.mode.value = mode.id; f.seat0.value = seats[0]; f.seat1.value = seats[1]; f.points.value = '';
  f.mode.onchange = tag; tag();
  $('setup').returnValue = '';
  $('setup').showModal();
}
$('mode-select').innerHTML = MODES.map(m => `<option value="${m.id}">${m.info.name}</option>`).join('');
$('setup').addEventListener('close', () => {
  if ($('setup').returnValue !== 'start') return;
  const f = $('setup-form'), changed = f.mode.value !== mode.id;
  start({ mode: f.mode.value, seats: [f.seat0.value, f.seat1.value], points: f.points.value });
  if (changed) openHelp();
});
$('over').addEventListener('close', () => { if ($('over').returnValue === 'again') start({ mode: mode.id, seats, points: rules.pointsToWin || '' }); });
const click = (id, fn) => $(id).addEventListener('click', () => { $(id).blur(); fn(); });
click('end-btn', endTurn); click('undo-btn', takeBack); click('back-btn', () => review(at - 1)); click('fwd-btn', () => review(at + 1));
click('help-btn', openHelp); click('new-btn', openSetup);
click('pause-btn', () => { paused = !paused; draw(); wake(); });
click('step-btn', () => wake(true));

const saved = recall(SAVE);
start(saved && saved.seats ? saved : { mode: MODES[0].id, seats: ['human', 'medium'], points: '' });
if (!saved) openHelp();
