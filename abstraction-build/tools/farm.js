// The only program that plays simulated games. Every agent and tool sends its games
// here (see client.js), so one temperature guard (guard.ps1) covers all of them.
// Requests take turns, so nobody waits for somebody else's long run to finish.
const fs = require('node:fs'), path = require('node:path'), { Worker } = require('node:worker_threads');
if (process.env.BUILD_GUARDED !== '1') { console.error('Start this through tools/guard.ps1.'); process.exit(1); }
const dir = path.join(__dirname, '..', 'runs', 'queue'), beat = path.join(dir, '..', 'farm-alive');
fs.mkdirSync(dir, { recursive: true });
const THREADS = 12, LIMIT = 15 * 60000, open = new Map();
let turn = 0;

function scan() {
  if (Date.now() - fs.statSync(path.join(dir, '..', 'guard-alive')).mtimeMs > 10000) { console.error('The guard is gone. Stopping.'); process.exit(1); }
  fs.writeFileSync(beat, String(Date.now()));
  for (const f of fs.readdirSync(dir)) {
    if (!f.endsWith('.json') || open.has(f)) continue;
    try {
      const q = JSON.parse(fs.readFileSync(path.join(dir, f), 'utf8')), out = path.join(dir, f.replace('.json', '.jsonl'));
      const good = (fs.existsSync(out) ? fs.readFileSync(out, 'utf8') : '').split('\n').filter(l => { try { return l && JSON.parse(l); } catch { return false; } });
      if (good.length) fs.writeFileSync(out, good.join('\n') + '\n'); // a power cut can garble the last line
      const done = new Set(good.map(l => JSON.parse(l).i));
      open.set(f, { f, out, q, todo: q.jobs.map((_, i) => i).filter(i => !done.has(i)), who: q.who || f });
    } catch { /* still being written */ }
  }
  for (const f of open.keys()) if (!fs.existsSync(path.join(dir, f))) open.delete(f); // finished or given up
  workers.forEach(w => { if (w.job && Date.now() - w.since > LIMIT) { finish(w, { error: 'took over 15 minutes' }); w.thread.terminate(); } });
  workers.forEach(feed);
}
function next() {
  const waiting = [...open.values()].filter(r => r.todo.length), names = [...new Set(waiting.map(r => r.who))].sort();
  if (!names.length) return null;
  const who = names[turn++ % names.length], r = waiting.find(x => x.who === who);
  return { r, i: r.todo.shift() };
}
function feed(w) {
  if (w.job) return;
  const job = next();
  if (!job) return;
  w.job = job; w.since = Date.now();
  w.thread.postMessage({ id: job.r.f, source: w.knows.has(job.r.f) ? null : job.r.q.source, file: job.r.q.file, job: job.r.q.jobs[job.i] });
  w.knows.add(job.r.f);
}
function finish(w, result) {
  if (!w.job) return;
  const { r, i } = w.job;
  w.job = null;
  if (open.has(r.f)) fs.appendFileSync(r.out, JSON.stringify(Object.assign({ i }, result)) + '\n');
}
function hire(w) {
  w.job = null; w.knows = new Set();
  w.thread = new Worker(path.join(__dirname, 'worker.js'));
  w.thread.on('message', m => { finish(w, m); feed(w); });
  w.thread.on('error', e => finish(w, { error: String(e) }));
  w.thread.on('exit', () => hire(w));
}
const workers = Array.from({ length: THREADS }, () => ({}));
workers.forEach(hire);
setInterval(scan, 400);
