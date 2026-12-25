// node replay.js gameIndex [fromTurn] [toTurn]: prints a recorded mirror game, one board a turn.
const fs = require('fs'), path = require('path'), G = require('./engine.js');
const f = JSON.parse(fs.readFileSync(path.join(__dirname, '../../runs/ctf-games.json')));
const [i, a = 1, b = 999] = process.argv.slice(2).map(Number), g = f.games[i], s = G.newGame(f.rules);
s.log = [];
const N = '^>v<';
function show() {
  const W = s.g.W;
  for (let r = 0; r < s.g.L; r++) console.log('   ' + Array.from({ length: W }, (_, x) => {
    const c = r * W + x, k = s.kind[c], who = c === s.pos[0] ? (s.held[0] ? 'B*' : 'B ') : c === s.pos[1] ? (s.held[1] ? 'R*' : 'R ') : '  ';
    return (k === 0 ? ' .' : (s.base[c] >= 0 ? '=' : s.ht[c]) + (k >= 2 ? N[k - 2] : ' ')) + who;
  }).join(' '));
}
let shown = 0, did = [], turn = s.turnNo, t = s.turn;
for (const m of g.moves) {
  const [x, won] = Array.isArray(m) ? m : [m, 1], p = G.chance(s, x), who = s.turn, no = s.turnNo;
  G.apply(s, x, !!won);
  did.push(G.ACTION_NAMES[x >> 2] + (x === G.END ? '' : N[x & 3]) + (p >= 0 ? `(duel ${p} ${won ? 'won' : 'lost'})` : ''));
  for (const e of s.log.splice(0)) did.push('[' + e.type + (e.how ? ' ' + e.how : '') + ' ' + (e.team ?? '') + ']');
  if (s.turnNo !== no || s.turn !== who || s.winner >= 0) {
    if (no >= a && no <= b) { console.log(`turn ${no} ${who ? 'RED' : 'BLUE'}: ${did.join(' ')}   score ${s.score} stock ${s.stock}`); const v = G.key({ ...s, turnNo: 0, turn: 0, clock: 0, left: 0 }); if (v !== shown) show(); shown = v; }
    did = [];
  }
}
