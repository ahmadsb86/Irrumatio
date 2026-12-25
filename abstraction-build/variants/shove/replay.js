// Draws a recorded mirror game: node replay.js GAME [fromTurn] [toTurn]  (reads runs/shove-games.json, simulates nothing)
const path = require('node:path'), G = require('./engine.js');
const file = require(path.join(__dirname, '../../runs/shove-games.json'));
const [gi, from = 1, to = 999] = process.argv.slice(2).map(Number), g = file.games[gi], s = G.newGame(file.rules);
const D = '^>v<', W = s.g.W;
const draw = () => { let o = ''; for (let c = 0; c < s.g.N; c++) {
  const k = s.kind[c], w = c === s.pos[0] ? 'B' : c === s.pos[1] ? 'R' : ' ';
  o += (k ? w + s.ht[c] + (k >= 2 ? D[k - 2] : s.base[c] >= 0 ? '=' : s.own[c] ? 'r' : 'b') : ' . ') + ' ' + (c % W === W - 1 ? '\n' : ''); } return o; };
s.log = []; let line = [];
for (const m of g.moves) {
  const [a, w] = Array.isArray(m) ? m : [m, 1], t = s.turn, n = s.turnNo;
  const p = G.chance(s, a); s.log.length = 0; G.apply(s, a, !!w);
  line.push(G.ACTION_NAMES[a >> 2] + (a === G.END ? '' : D[a & 3]) + (p >= 0 ? `(p=${p.toFixed(2)} ${w ? 'won' : 'lost'})` : '') + s.log.filter(e => ['shovedOff', 'point', 'fall', 'clock'].includes(e.type)).map(e => ` !${e.type}${e.how ? ' ' + e.how + ' team' + e.team : ''}`).join(''));
  if (s.turnNo !== n || s.turn !== t || s.winner >= 0) {
    if (n >= from && n <= to && !(line.length === 1 && line[0] === 'end')) console.log(`turn ${n} ${t ? 'red' : 'blue'}: ${line.join(', ')}  score ${s.score} stock ${s.stock} clock ${s.clock} crowd ${s.crowd}${process.argv[5] === 'text' ? '' : '\n' + draw()}`);
    line = [];
  }
}
