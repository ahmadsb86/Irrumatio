// Summarises whatever finished of requests whose sender died:  node tools/salvage.js
const fs = require('node:fs'), path = require('node:path'), { describe, winRate, ARMS } = require('./card.js');
const dir = path.join(__dirname, '..', 'runs', 'queue');
for (const f of fs.readdirSync(dir).filter(f => f.endsWith('.json'))) {
  const q = JSON.parse(fs.readFileSync(path.join(dir, f), 'utf8')), out = path.join(dir, f + 'l');
  const lines = fs.existsSync(out) ? fs.readFileSync(out, 'utf8').split('\n').filter(Boolean).flatMap(l => { try { return [JSON.parse(l)]; } catch { return []; } }) : [];
  const groups = {};
  for (const r of lines) if (!r.error) {
    const { a, b, visits, luck } = q.jobs[r.i], v = Math.min(...visits), jobs = JSON.stringify([a, b, visits, luck]);
    const name = Object.keys(ARMS).find(k => { const m = ARMS[k](v); return JSON.stringify([m.a, m.b, m.visits, m.luck]) === jobs; });
    (groups[name] = groups[name] || []).push(r);
  }
  console.log(`\n${q.who} ${JSON.stringify(q.jobs[0].rules)}: ${lines.length} of ${q.jobs.length} games, visits ${q.jobs[0].visits}`);
  for (const k in groups) { const w = winRate(groups[k]); console.log(`${k.padEnd(12)} ${Math.round(w.p * 100)}% ±${Math.round(w.margin * 100)}  n=${groups[k].length}`); }
  if (groups.mirror) console.log(describe(groups.mirror).join('\n'));
}
