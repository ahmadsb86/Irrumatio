// Shows one recorded game as text (replaying moves only, no search).
//   node variants/collapse/replay.js GAME [fromTurn] [toTurn]      node variants/collapse/replay.js stats
const fs = require('node:fs'), path = require('node:path'), G = require('./engine.js');
const file = process.env.GAMES || path.join(__dirname, '../../runs/collapse-games.json');
const { rules, games } = JSON.parse(fs.readFileSync(file, 'utf8')), [which, from = 0, to = 999] = process.argv.slice(2);
const DIR = 'NESW', ARROW = '^>v<';
function draw(s) {
  const { W, L } = s.g, rows = [];
  for (let r = 0; r < L; r++) {
    let line = String(r) + ' ';
    for (let x = 0; x < W; x++) {
      const c = r * W + x, k = s.kind[c], who = s.pos[0] === c ? 'B' : s.pos[1] === c ? 'R' : ' ';
      const piece = !k ? (s.scar && s.scar[c] ? ' x  ' : ' .  ') : (s.base[c] >= 0 ? '=' : s.rock && s.rock[c] ? '#' : s.own[c] ? 'r' : 'b') + (k === G.FLOOR ? '_' : ARROW[k - G.RAMP]) + s.ht[c] + (s.post && s.post[c] ? '*' : ' ');
      line += who + piece;
    }
    rows.push(line);
  }
  return rows.join('\n');
}
function replay(i, show) {
  const g = games[i], s = G.newGame(rules), notes = [];
  s.log = [];
  let line = '', turnNo = 1;
  for (const m of g.moves) {
    const a = Array.isArray(m) ? m[0] : m, won = Array.isArray(m) ? !!m[1] : true, t = s.turn;
    s.log.length = 0;
    line += ' ' + G.ACTION_NAMES[a >> 2] + (a >> 2 === 5 || a >> 2 === 6 ? '' : DIR[a & 3]);
    G.apply(s, a, won);
    for (const e of s.log) if (e.type !== 'pieceFell') { line += ' [' + Object.values(e).join(' ') + ']'; notes.push({ turnNo, t, ...e }); }
    if (s.turnNo !== turnNo || s.turn !== t || s.winner >= 0) {
      if (show && turnNo >= +from && turnNo <= +to) console.log(`\nturn ${turnNo} ${t ? 'RED' : 'BLUE'}:${line}\npoints ${s.stock} stones ${s.stones} score ${s.score}\n${draw(s)}`);
      line = ''; turnNo = s.turnNo;
    }
  }
  return notes;
}
if (which !== 'stats') replay(+which, true);
else {
  const sizes = {};
  games.forEach((g, i) => {
    const n = replay(i, false), c = n.filter(e => e.type === 'collapse');
    for (const e of c) sizes[e.fell] = (sizes[e.fell] || 0) + 1;
    const big = c.filter(e => e.fell >= 3).map(e => `t${e.turnNo}:${e.fell}`);
    console.log(i, 'turns', g.turns, 'score', g.score.join('-'), 'how', g.points.map(p => p.how[0] + p.turns).join(' '), 'falls', n.filter(e => e.type === 'fall').length, 'big cuts', big.join(' '));
  });
  console.log('pieces fallen per collapse', sizes);
}
