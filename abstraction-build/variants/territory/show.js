// Prints a recorded even game, one board a turn:  node tools/show.js NAME gameIndex [fromTurn] [toTurn]
const fs = require('node:fs'), path = require('node:path');
const [name, i = 0, a = 1, b = 999] = process.argv.slice(2), G = require('./engine.js');
const f = JSON.parse(fs.readFileSync(path.join(__dirname, '../../runs/' + name + (process.env.ONE ? '-one' : '') + '-games.json'))), g = f.games[+i], s = G.newGame(f.rules), N = '^>v<';
s.log = [];
// B/R players; small letters: owner of a piece (b/r), then its height, then its slope; * a lamp or mark
function show() {
  const W = s.g.W, marks = new Map(G.marks(s).map(m => [m.cell, m.team])); console.log('  land ' + G.land.join(' - '));
  for (let r = 0; r < s.g.L; r++) console.log('  ' + Array.from({ length: W }, (_, x) => {
    const c = r * W + x, k = s.kind[c], who = c === s.pos[0] ? 'B' : c === s.pos[1] ? 'R' : marks.has(c) ? '+x'[marks.get(c)] || '~' : ' ';
    return who + (!k ? ' . ' : (s.base[c] >= 0 ? '=' : 'br'[s.own[c]] || 'n') + s.ht[c] + (k >= 2 ? N[k - 2] : ' '));
  }).join(''));
}
let did = [];
for (const m of g.moves) {
  const [x, won] = Array.isArray(m) ? m : [m, 1], p = G.chance(s, x), who = s.turn, no = s.turnNo, last = s.score.join();
  const before = G.clone(s);
  G.apply(s, x, !!won);
  did.push(G.ACTION_NAMES[x >> 2] + (x === G.END ? '' : N[x & 3]) + (p >= 0 ? `(${p} ${won ? 'won' : 'lost'})` : ''));
  for (const e of s.log.splice(0)) if (!['landTurns'].includes(e.type)) did.push('[' + e.type + ' ' + (e.how || '') + (e.team ?? '') + ']');
  if (s.turnNo !== no || s.turn !== who || s.winner >= 0) {
    if (no >= a && no <= b) { if (!process.env.QUIET) console.log(`turn ${no} ${who ? 'RED' : 'BLUE'}: ${did.join(' ')} | score ${s.score} stock ${s.stock}${s.light !== undefined ? ' light ' + s.light : ''}`); if (no % (+process.env.EVERY || 4) === 0 && last === s.score.join()) show(); }
    did = [];
  }
}
