// Prints one mirror game turn by turn, by replaying its moves (no search):
//   node variants/supply/replay.js GAME [fromTurn] [toTurn]      node variants/supply/replay.js all
const fs = require('node:fs'), path = require('node:path'), G = require('./engine.js');
const file = JSON.parse(fs.readFileSync(path.join(__dirname, '../../runs/supply-games.json'), 'utf8'));
const [which = '0', from = 1, to = 999] = process.argv.slice(2);
const cell = (s, c) => {
  const k = s.kind[c], who = c === s.pos[0] ? 'B' : c === s.pos[1] ? 'R' : ' ';
  if (!k) return (s.R.depots.includes(c) ? ' $$' : ' . ') + ' ';
  return who + (k === 1 ? '=' : '^>v<'[k - 2]) + s.ht[c] + (s.base[c] >= 0 ? '#' : s.own[c] ? 'r' : 'b');
};
if (which === 'all') {
  const pts = file.games.flatMap((g, i) => g.points.map((p, j) => ({ g: i, j, ...p })));
  const first = file.games.filter(g => g.winner >= 0);
  console.log('first scorer won the match', first.filter(g => g.points[0].team === g.winner).length, 'of', first.length, '(69% if points were coin flips)');
  for (const how of new Set(pts.map(p => p.how))) {
    const xs = pts.filter(p => p.how === how).map(p => p.turns).sort((a, b) => a - b);
    console.log(how, xs.length, 'points, turns quartiles', [0.1, 0.25, 0.5, 0.75, 0.9].map(q => xs[Math.floor(q * xs.length)]).join(' '));
  }
  file.games.forEach((g, i) => console.log(i, 'turns', g.turns, g.points.map(p => 'BR'[p.team] + ':' + p.how + '@' + p.turns + (p.duels ? 'd' + p.duels : '')).join(' ')));
} else {
  const g = file.games[+which], s = G.newGame(file.rules);
  s.log = [];
  let line = [], turn = 1, who = 0;
  const show = () => {
    if (turn >= +from && turn <= +to) {
      console.log(`turn ${turn} ${'BR'[who]}: ${line.join(' ')}   stock ${s.stock} hold ${s.hold} score ${s.score}`);
      for (let r = 0; r < s.g.L; r++) console.log('   ' + Array.from({ length: s.g.W }, (_, x) => cell(s, r * s.g.W + x)).join(' '));
    }
    line = [];
  };
  for (const m of g.moves) {
    const a = Array.isArray(m) ? m[0] : m, won = Array.isArray(m) ? !!m[1] : true, before = s.score[0] + s.score[1];
    line.push((G.ACTION_NAMES[a >> 2] || a) + (a >= 20 && a < 24 ? '' : '^>v<'[a & 3]) + (Array.isArray(m) ? (won ? '(won)' : '(lost)') : ''));
    s.log.length = 0;
    G.apply(s, a, won);
    for (const e of s.log) line.push('[' + e.type + (e.how ? ' ' + e.how : '') + ']');
    if (s.turnNo !== turn || s.score[0] + s.score[1] !== before) { show(); turn = s.turnNo; who = s.turn; }
  }
}
