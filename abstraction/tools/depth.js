// Does thinking longer keep winning? Each bot plays one with half its thinking.
//   powershell -File tools\gentle.ps1 tools\depth.js LABEL GAMES TOP_VISITS ['{"groundEdge":0.25}']
// Still climbing at the top means there is more to find; flat at 50% means there isn't
// (or that this bot can't see it). Raw results go to tools/results/LABEL.jsonl.
const fs = require('node:fs'), path = require('node:path');
const { runAll, pairing, score, pct } = require('./arena.js');
const [label, games, top, rulesText] = process.argv.slice(2);
const rules = JSON.parse(rulesText || '{}');

function describe(results) {
  const all = results.filter(Boolean), sum = f => all.reduce((t, r) => t + f(r), 0), per = f => +(sum(f) / all.length).toFixed(1);
  const done = all.filter(r => r.winner), points = all.flatMap(r => r.points), after = points.filter(p => p.afterDuel !== null);
  const share = (xs, f) => pct(xs.filter(f).length / (xs.length || 1));
  return {
    games: all.length, neverFinished: pct(1 - done.length / all.length),
    firstPlayerWins: share(done, r => r.blueWon), pointsByWhoeverMovedFirst: share(points, p => p.starter),
    turnsPerGame: per(r => r.turns), choicesPerTurn: +(sum(r => r.choices) / sum(r => r.turns)).toFixed(0),
    duelsPerGame: per(r => r.duels.length), hopsPerGame: per(r => r.hops), stuckResetsPerGame: per(r => r.repeats),
    placesPerGame: ['ortho', 'cross', 'zone'].map(k => k + ' ' + per(r => r.places[k] || 0)).join(', '),
    pointsWithADuel: pct(after.length / (points.length || 1)), lastDuelWinnerGotThePoint: share(after, p => p.afterDuel),
  };
}

if (require.main === module) (async () => {
  const dir = path.join(__dirname, 'results');
  fs.mkdirSync(dir, { recursive: true });
  const file = path.join(dir, label + '.jsonl'), t = Date.now();
  fs.writeFileSync(file, '');
  const all = [];
  for (let v = 100; v <= +top; v *= 2) {
    const results = await runAll(pairing(rules, { visits: v }, { visits: v / 2 }, +games, v * 31, v), r => { fs.appendFileSync(file, JSON.stringify(r) + '\n'); });
    all.push(...results);
    const s = score(results), steps = k => results.reduce((x, r) => x + r.depth[k], 0) / results.reduce((x, r) => x + r.took[k], 0);
    console.log(`${v} vs ${v / 2}`.padEnd(14), 'wins', pct(s.p), '±' + pct(s.margin), 'points', pct(s.points), 'draws', s.draws,
      'looks ahead', steps('a').toFixed(1), 'vs', steps('b').toFixed(1), 'turns;', ((Date.now() - t) / 60000).toFixed(1), 'min');
  }
  console.log('strongest two levels:', describe(all.slice(-2 * games)));
})();
module.exports = { describe };
