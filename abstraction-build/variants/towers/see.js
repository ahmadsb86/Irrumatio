// Prints a recorded game with the ground:  [ONE=1] node variants/towers/see.js gameIndex [from] [to] [every]
// Void: + Blue's ground, - Red's, . nobody's. Pieces: b/r owner, height, slope. B/R before a cell: the player.
const fs = require('node:fs'), path = require('node:path'), G = require('./engine.js');
const [i = 0, a = 1, b = 999, every = 4] = process.argv.slice(2).map(Number);
const f = JSON.parse(fs.readFileSync(path.join(__dirname, '../../runs/towers' + (process.env.ONE ? '-one' : '') + '-games.json'))), g = f.games[i], s = G.newGame(f.rules), N = '^>v<';
s.log = [];
let did = [];
for (const m of g.moves) {
  const [x, won] = Array.isArray(m) ? m : [m, 1], who = s.turn, no = s.turnNo;
  G.apply(s, x, !!won);
  did.push(G.ACTION_NAMES[x >> 2] + (x === G.END ? '' : N[x & 3]));
  for (const e of s.log.splice(0)) did.push('[' + e.type + ' ' + (e.how || '') + (e.team ?? '') + ']');
  if (s.turnNo === no && s.winner < 0) continue;
  if (no >= a && no <= b) {
    console.log(`${no} ${who ? 'RED' : 'BLUE'}: ${did.join(' ')} | ${s.score} stock ${s.stock} light ${s.light} ground ${G.held(s, 0)}-${G.held(s, 1)}`);
    if (no % every === 0) for (let r = 0; r < s.g.L; r++) console.log('   ' + Array.from({ length: s.g.W }, (_, c0) => {
      const c = r * s.g.W + c0, k = s.kind[c], v = G.force[0][c] - G.force[1][c];
      return (c === s.pos[0] ? 'B' : c === s.pos[1] ? 'R' : ' ') + (!k ? (v > 0 ? '+' : v < 0 ? '-' : '.') + '  ' : (s.base[c] >= 0 ? '=' : 'br'[s.own[c]]) + s.ht[c] + (k >= 2 ? N[k - 2] : ' '));
    }).join(''));
  }
  did = [];
}
