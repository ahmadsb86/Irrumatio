// Prints one recorded mirror game, turn by turn: node replay.js gameIndex [boards]
const path = require('node:path'), fs = require('node:fs');
const G = require('./engine.js');
const all = JSON.parse(fs.readFileSync(path.join(__dirname, '../../runs/stakes-games.json'), 'utf8'));
const g = all.games[+process.argv[2] || 0], s = G.newGame(all.rules);
s.log = [];
const W = s.g.W, at = c => 'abcdefghijk'[c % W] + ((c / W) | 0);
// Each cell: owner (b/r, = for platforms), F or ramp arrow, height. *B/*R marks a player.
function board() {
  const rows = [];
  for (let r = 0; r < s.g.L; r++) {
    let line = r + ' ';
    for (let x = 0; x < W; x++) {
      const c = r * W + x, k = s.kind[c];
      const o = s.base[c] >= 0 ? '=' : 'br'[s.own[c]];
      line += (k ? o + (k === 1 ? 'F' : '^>v<'[k - 2]) + s.ht[c] : ' . ') + (s.pos[0] === c ? 'B' : s.pos[1] === c ? 'R' : ' ') + ' ';
    }
    rows.push(line);
  }
  return rows.join('\n');
}
console.log('score', g.score, 'winner', g.winner, 'odds', g.odds.join(' '));
let turn = 1, line = [], who = 0;
const flush = () => { console.log(`${turn} ${'BR'[who]} [${s.stock}] ${line.join(' ')}`); if (process.argv[3]) console.log(board()); line = []; };
for (const m of g.moves) {
  const a = Array.isArray(m) ? m[0] : m, won = Array.isArray(m) ? !!m[1] : true, p = G.chance(s, a);
  const c = s.pos[s.turn], n = a === G.END ? c : s.g.near[c * 4 + (a & 3)];
  s.log.length = 0; who = s.turn;
  G.apply(s, a, won);
  line.push(G.ACTION_NAMES[a >> 2] + (a === G.END ? '' : ' ' + at(n)) + (p >= 0 ? ` DUEL ${p} ${won ? 'won' : 'LOST'}` : '')
    + s.log.filter(e => e.type !== 'duel').map(e => ' <' + e.type + ' ' + ('BR'[e.team] || '') + ' ' + (e.how || '') + '>').join(''));
  if (s.turnNo !== turn || s.winner >= 0) { flush(); turn = s.turnNo; }
}
