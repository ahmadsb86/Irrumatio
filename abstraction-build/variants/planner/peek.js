// Finished games of any request in the queue, by kind (read only):  node peek.js PREFIX [OUT]
const fs = require('node:fs'), d = __dirname + '/../../runs/queue/', f = fs.readdirSync(d).find(x => x.startsWith(process.argv[2]) && x.endsWith('.json'));
if (!f) { console.log('nothing queued'); process.exit(); }
const q = JSON.parse(fs.readFileSync(d + f)), rs = fs.existsSync(d + f + 'l') ? fs.readFileSync(d + f + 'l', 'utf8').split('\n').filter(Boolean).map(l => JSON.parse(l)) : [], by = {};
for (const r of rs) { const j = q.jobs[r.i]; r.rules = j.rules; r.job = j; const k = j.arm || JSON.stringify([j.a, j.b, j.visits, j.luck || 0]); (by[k] = by[k] || []).push(r); }
for (const k in by) { const g = by[k].filter(r => !r.error), red = r => (r.aIsRed ? 1 : 0), sum = h => g.reduce((t, r) => t + h(r), 0), ends = i => (sum(r => (r.by[i ? 1 - red(r) : red(r)].acts.end || 0)) / sum(r => r.turns) * 2).toFixed(2);
  const how = {}; g.flatMap(r => r.points).forEach(p => { how[p.how] = (how[p.how] || 0) + 1; });
  console.log(k, `${g.length} of ${q.jobs.filter(j => (j.arm || JSON.stringify([j.a, j.b, j.visits, j.luck || 0])) === k).length}: A ${g.filter(r => r.aWon).length} B ${g.filter(r => r.aWon === false).length}, points ${sum(r => r.score[red(r)])}-${sum(r => r.score[1 - red(r)])}, turns ${(sum(r => r.turns) / g.length).toFixed(0)}, idle ends a turn ${ends(0)}/${ends(1)}`, JSON.stringify(how), by[k].filter(r => r.error).map(r => r.error).slice(0, 1).join()); }
if (process.argv[3]) fs.writeFileSync(process.argv[3], JSON.stringify({ rules: {}, games: rs.filter(r => !r.error) }));
