// Plays bots against each other and counts what happened. Used by depth.js and tune.js.
// Start those through gentle.ps1, which keeps the PC cool. Colours are swapped every game, so neither bot
// gets the first move more often.
const { Worker, isMainThread, parentPort } = require('node:worker_threads');
const G = require('../engine.js');
const { makeBot } = require('../ai/search.js');

const THREADS = 20; // gentle.ps1 decides how many cores these may share
const TURN_CAP = 400;   // longer than this counts as a draw
const VARIED_TURNS = 4; // early turns are sampled, so that games differ

function randomFrom(seed) {
  let a = seed >>> 0; // mulberry32
  return () => {
    a = (a + 0x6D2B79F5) | 0;
    let t = Math.imul(a ^ (a >>> 15), 1 | a);
    t = (t + Math.imul(t ^ (t >>> 7), 61 | t)) ^ t;
    return ((t ^ (t >>> 14)) >>> 0) / 4294967296;
  };
}

// job: { rules, a, b, seed, blue: 'a' | 'b' }, where a and b are { visits, ...bot options }
function playGame(job) {
  const rnd = randomFrom(job.seed), bots = {}, side = { blue: job.blue, red: job.blue === 'a' ? 'b' : 'a' };
  for (const team of G.TEAMS) bots[team] = makeBot(job.rules, job[side[team]], rnd);
  let s = G.newGame(job.rules), starter = 'blue', lastDuel = null, depth = 0;
  const out = { group: job.group, turns: 0, points: [], duels: [], hops: 0, repeats: 0, places: {}, uphill: 0, choices: 0, winner: null, blueWon: null, depth: { a: 0, b: 0 }, took: { a: 0, b: 0 } };
  while (!s.winner && s.turnNumber < TURN_CAP) {
    const team = s.turn, me = side[team], visits = job[me].visits;
    const search = bots[team].pick(s, visits);
    out.depth[me] += search.depth(); out.took[me]++;
    out.choices += search.top.kids.length;
    let kid = search.best();
    if (s.turnNumber <= VARIED_TURNS) {
      let x = rnd() * search.top.kids.reduce((t, k) => t + k.n, 0);
      kid = search.top.kids.find(k => (x -= k.n) < 0) || kid;
    }
    for (const a of bots[team].board.pathOf(kid.turn)) {
      if (a.type === 'hop') out.hops++;
      if (a.type === 'place') { const p = G.carried(s, team), at = s.players[team]; if (p.row !== at.row || p.col !== at.col) out.places[p.type] = (out.places[p.type] || 0) + 1; }
      const x = G.apply(s, a, rnd);
      s = x.state;
      for (const e of x.events) {
        if (e.type === 'duel') { lastDuel = e.winner; out.duels.push(e.winner === e.attacker); }
        if (e.type === 'repeat') out.repeats++;
        if (e.type === 'score') {
          out.points.push({ by: side[e.team], starter: e.team === starter, afterDuel: lastDuel === null ? null : lastDuel === e.team });
          starter = G.other(e.team); lastDuel = null;
        }
      }
    }
  }
  out.turns = s.turnNumber;
  if (s.winner) { out.winner = side[s.winner]; out.blueWon = s.winner === 'blue'; }
  return out;
}

if (!isMainThread) parentPort.on('message', job => parentPort.postMessage(playGame(job)));

// Runs every job; `onGame(result, done)` is called as each finishes. Return false from it to stop early.
function runAll(jobs, onGame, threads = THREADS) {
  if (!process.env.GRID_GUARDED) throw new Error('Start this through tools/gentle.ps1');
  return new Promise((resolve, reject) => {
    const results = [], workers = [];
    let next = 0, stop = false, open = 0;
    const finish = () => { workers.forEach(w => w.terminate()); resolve(results); };
    const give = w => { if (!stop && next < jobs.length) { open++; w.postMessage(jobs[next++]); } else if (!open) finish(); };
    for (let i = 0; i < Math.min(threads, jobs.length); i++) {
      const w = new Worker(__filename);
      w.on('error', reject);
      w.on('message', r => { open--; results.push(r); if (onGame && onGame(r, results.length) === false) stop = true; give(w); });
      workers.push(w);
    }
    workers.forEach(give);
  });
}

function pairing(rules, a, b, games, seed, group) {
  return Array.from({ length: games }, (_, i) => ({ rules, a, b, group, seed: seed + (i >> 1) * 7919, blue: i % 2 ? 'b' : 'a' }));
}
// Share of games won by `a` (a draw is half) with its 95% margin.
function score(results) {
  const n = results.length, wins = results.filter(r => r.winner === 'a').length, draws = results.filter(r => !r.winner).length;
  const p = (wins + draws / 2) / n, points = results.flatMap(r => r.points);
  return { n, wins, draws, p, margin: 1.96 * Math.sqrt(Math.max(p * (1 - p), 0.25 / n) / n), points: points.filter(x => x.by === 'a').length / (points.length || 1) };
}
const pct = x => (100 * x).toFixed(0) + '%';
module.exports = { runAll, pairing, score, pct, playGame };
