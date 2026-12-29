// Reads this folder's unfinished farm results so far (plays nothing) and describes them, line by line.
const fs = require('node:fs'), path = require('node:path'), { describe, winRate } = require('../../tools/card.js');
const dir = path.join(__dirname, '../../runs/queue');
for (const f of fs.readdirSync(dir).filter(f => /^territory.*\.json$/.test(f))) {
  const q = JSON.parse(fs.readFileSync(path.join(dir, f))), out = path.join(dir, f + 'l');
  const rs = fs.existsSync(out) ? fs.readFileSync(out, 'utf8').split('\n').filter(Boolean).map(l => JSON.parse(l)) : [];
  console.log(`${rs.length} of ${q.jobs.length}, errors ${rs.filter(r => r.error).length}`);
  const arms = new Map();
  for (const r of rs) if (!r.error) { const j = q.jobs[r.i], k = JSON.stringify([j.a, j.b, j.visits, j.luck || 0]); arms.set(k, [...(arms.get(k) || []), r]); }
  for (const [k, xs] of arms) console.log(k, xs.length, 'games, first bot wins', (100 * winRate(xs).p).toFixed(0) + '%');
  const m = [...arms.values()][0];
  if (m) { console.log(describe(m).join('\n')); fs.writeFileSync(path.join(__dirname, '../../runs/territory-games.json'), JSON.stringify({ rules: q.jobs[0].rules, games: m })); }
}
