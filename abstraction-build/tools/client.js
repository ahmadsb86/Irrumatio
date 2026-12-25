// Sends games to the farm and waits for the results.
const fs = require('node:fs'), path = require('node:path');
const runs = path.join(__dirname, '..', 'runs'), dir = path.join(runs, 'queue');
const wait = ms => new Promise(r => setTimeout(r, ms));

// engineFile: the variant to play. Results come back in job order.
async function runGames(engineFile, jobs, who, onProgress) {
  const file = path.resolve(engineFile), source = fs.readFileSync(file, 'utf8');
  fs.mkdirSync(dir, { recursive: true });
  const id = `${(who || 'x').replace(/\W/g, '')}-${Date.now()}-${process.pid}-${Math.random().toString(36).slice(2, 6)}`;
  const ask = path.join(dir, id + '.json'), out = path.join(dir, id + '.jsonl');
  const clean = () => { for (const f of [ask, out]) try { fs.unlinkSync(f); } catch { } };
  process.once('SIGINT', () => { clean(); process.exit(1); });
  fs.writeFileSync(ask + '.tmp', JSON.stringify({ who, file, source, jobs }));
  fs.renameSync(ask + '.tmp', ask);
  let last = 0;
  for (;;) {
    await wait(500);
    const lines = fs.existsSync(out) ? fs.readFileSync(out, 'utf8').split('\n').slice(0, -1) : [];
    if (lines.length !== last && onProgress) onProgress(lines.length, jobs.length);
    last = lines.length;
    if (lines.length >= jobs.length) {
      clean();
      const results = [];
      for (const l of lines) { const r = JSON.parse(l); results[r.i] = r; }
      const bad = results.filter(r => r.error);
      if (bad.length) console.log(`${bad.length} games crashed. First: ${bad[0].error}`);
      return results;
    }
  }
}
module.exports = { runGames, runs };
