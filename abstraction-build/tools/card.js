// A report card for one set of rules: is it luck, is it skill, and does building matter?
//   node tools/card.js variants/NAME/engine.js [games=40] [visits=800] [{"ruleOverrides":1}] [only=luck,deeper]
// Every line pairs two bots over the same seeds with sides swapped, through the guarded farm.
const fs = require('node:fs'), path = require('node:path');
const { runGames, runs } = require('./client.js');
const LUCK = Math.log(3); // turns an even duel into 75%

const ARMS = {
  mirror: v => ({ a: {}, b: {}, visits: [v, v], text: 'same bot twice' }),
  deeper: v => ({ a: {}, b: {}, visits: [v * 4, v], text: '4x thinking beats 1x' }),
  luck: v => ({ a: {}, b: {}, visits: [v, v], luck: LUCK, text: 'LUCK: lucky bot beats an equal unlucky one' }),
  skillVsLuck: v => ({ a: {}, b: {}, visits: [v * 4, v], luck: -LUCK, text: '4x thinking but unlucky beats 1x lucky' }),
  noRamp: v => ({ a: {}, b: { ban: ['ramp'] }, visits: [v, v], text: 'full bot beats one that never builds ramps' }),
  noBreak: v => ({ a: {}, b: { ban: ['break'] }, visits: [v, v], text: 'full bot beats one that never breaks' }),
  narrow: v => ({ a: {}, b: { ban: ['wide'] }, visits: [v, v], text: 'full bot beats one that only builds in the three middle columns' }),
  noDuel: v => ({ a: {}, b: { ban: ['duel'] }, visits: [v, v], text: 'full bot beats one that never starts a duel' }),
};
const pct = x => (100 * x).toFixed(0) + '%';
function jobsFor(arm, games, rules, seed0) {
  return Array.from({ length: games }, (_, i) => Object.assign({ rules, seed: seed0 + (i >> 1), aIsRed: !!(i & 1) }, arm, { text: undefined }));
}
function winRate(rs) {
  const n = rs.length, x = rs.reduce((t, r) => t + (r.aWon === null ? 0.5 : r.aWon ? 1 : 0), 0) / n;
  return { p: x, margin: 1.96 * Math.sqrt(Math.max(x * (1 - x), 0.04) / n) };
}
function describe(rs) {
  const sum = f => rs.reduce((t, r) => t + f(r), 0), n = rs.length, pts = rs.flatMap(r => r.points), done = rs.filter(r => r.winner >= 0);
  const share = (xs, f) => (xs.length ? pct(xs.filter(f).length / xs.length) : '-');
  const act = k => (sum(r => (r.by[0].acts[k] || 0) + (r.by[1].acts[k] || 0)) / (pts.length || 1)).toFixed(1);
  const kinds = [...new Set(rs.flatMap(r => [...Object.keys(r.by[0].acts), ...Object.keys(r.by[1].acts)]))];
  const how = [...new Set(pts.map(p => p.how))].map(h => h + ' ' + share(pts, p => p.how === h)).join(', ');
  const extra = Object.keys(rs[0]).filter(k => typeof rs[0][k] === 'number' && !['seed', 'turns', 'duels', 'falls', 'choices', 'thinks', 'winner', 'built', 'i'].includes(k));
  return [
    `unfinished ${pct(1 - done.length / n)}, blue (first) wins ${share(done, r => r.winner === 0)}, whoever starts a point gets it ${share(pts, p => p.starter)}`,
    `turns a game ${(sum(r => r.turns) / n).toFixed(0)}, turns a point ${(sum(r => r.turns) / (pts.length || 1)).toFixed(1)}, points by ${how}`,
    `per point: ${kinds.map(k => k + ' ' + act(k)).join(', ')}`,
    `per point: duels ${(sum(r => r.duels) / (pts.length || 1)).toFixed(2)}, falls ${(sum(r => r.falls) / (pts.length || 1)).toFixed(2)}; points with a duel ${share(pts, p => p.duels > 0)}, last duel winner got ${share(pts.filter(p => p.lastDuel !== null), p => p.lastDuel)} of those`,
    `duel odds taken by the attacker: ${share(rs.flatMap(r => r.odds), x => x >= 0.99)} certain, ${share(rs.flatMap(r => r.odds), x => x > 0.6 && x < 0.99)} good, ${share(rs.flatMap(r => r.odds), x => x <= 0.6)} even or worse`,
    `highest level reached ${(sum(r => Math.max(r.by[0].high, r.by[1].high)) / n).toFixed(1)}, pieces standing at the end ${(sum(r => r.built) / n).toFixed(0)}, choices ${(sum(r => r.choices) / sum(r => r.thinks)).toFixed(1)} an action, looks ahead ${(sum(r => r.by[0].depth + r.by[1].depth) / sum(r => r.thinks)).toFixed(0)} actions`,
    (() => {
      const sh = pts.flatMap(p => (p.shapes || []).map((x, t) => x && Object.assign({ won: p.team === t }, x)).filter(Boolean));
      const mean = (xs, f) => (xs.reduce((t, x) => t + f(x), 0) / (xs.length || 1)).toFixed(1), W = sh.filter(x => x.won), L = sh.filter(x => !x.won);
      return !sh.length ? '' : 'biggest structure in a point, winner / loser: ' + [['pieces', x => x.pieces], ['columns', x => x.cols], ['% outside the middle', x => 100 * x.wide / (x.pieces || 1)], ['loops', x => x.loops], ['arms', x => x.tips]]
        .map(([n, f]) => `${n} ${mean(W, f)} / ${mean(L, f)}`).join(', ');
    })(),
    extra.length ? 'events per game: ' + extra.map(k => k + ' ' + (sum(r => r[k] || 0) / n).toFixed(1)).join(', ') : '',
  ].filter(Boolean);
}
async function card(file, games, visits, rules, only, who) {
  const names = only && only.length ? only : Object.keys(ARMS), jobs = [], cut = [];
  for (const name of names) { const js = jobsFor(ARMS[name](visits), games, rules, +process.env.SEED || 1); cut.push([name, jobs.length, js.length]); jobs.push(...js); }
  const all = await runGames(file, jobs, who), report = {};
  for (const [name, from, n] of cut) {
    const rs = all.slice(from, from + n).filter(r => !r.error);
    report[name] = Object.assign(winRate(rs), { results: rs, text: ARMS[name](visits).text });
  }
  return report;
}
if (require.main === module) (async () => {
  const [file, games = 40, visits = 800, rulesText = '{}', onlyText = ''] = process.argv.slice(2);
  const rules = JSON.parse(rulesText), only = onlyText.replace('only=', '').split(',').filter(Boolean), t = Date.now();
  const who = path.basename(path.dirname(path.resolve(file))), rep = await card(file, +games, +visits, rules, only, who);
  const lines = [`${who} ${rulesText}  ${games} games a line, ${visits} futures an action, ${((Date.now() - t) / 60000).toFixed(1)} min`];
  for (const name in rep) if (name !== 'mirror') lines.push(`${name.padEnd(12)} ${pct(rep[name].p).padStart(4)} ±${pct(rep[name].margin)}  ${rep[name].text}`);
  if (rep.mirror) lines.push(...describe(rep.mirror.results));
  console.log(lines.join('\n'));
  fs.appendFileSync(path.join(runs, 'cards.txt'), lines.join('\n') + '\n\n');
  if (rep.mirror) fs.writeFileSync(path.join(runs, who + '-games.json'), JSON.stringify({ rules, file, games: rep.mirror.results }));
  process.exit(0);
})();
module.exports = { card, describe, winRate, ARMS };
