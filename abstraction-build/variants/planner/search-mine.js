// The computer player: Monte Carlo tree search over single actions (step, build,
// break, end turn). It knows no strategy, only the rules and a rough guess of who is
// closer. Duels are real chance events. The same position reached by different move
// orders is shared, so effort goes into genuinely different plans.
// Works with any engine that has the functions of core/engine.js.
(function (root) {
  'use strict';
  const DEFAULTS = {
    explore: 0.25,  // how much to favour rarely tried moves
    mix: 0,         // a position is worth this much of its best well-tried move, the rest the average of all tries
    trust: 2,       // how many visits the first guess about a move is worth
    hurry: 0.01,    // how much a lead fades per action, so a bot that is ahead cashes it in
    ban: [],        // things this bot never does: 'ramp', 'break', 'floor', 'duel', 'wide' (building outside
                    // the three middle columns). It expects the other side to do them
    luck: 0,        // what it believes about its own duel luck, in log-odds
    jitter: 0,      // blurs the first guess a little (log-odds), differently every game, so games differ
    opening: 0,     // for this many turns, pick among good moves at random so games differ
  };
  // Shifts a chance by log-odds; certain results stay certain.
  const lucky = (p, shift) => (p <= 0 || p >= 1 || !shift ? p : 1 / (1 + ((1 - p) / p) * Math.exp(-shift)));

  // A small seeded random generator, so every simulated game can be repeated.
  function seeded(seed) {
    let a = seed >>> 0;
    return () => {
      a = (a + 0x6d2b79f5) | 0;
      let t = Math.imul(a ^ (a >>> 15), 1 | a);
      t = (t + Math.imul(t ^ (t >>> 7), 61 | t)) ^ t;
      return ((t ^ (t >>> 14)) >>> 0) / 4294967296;
    };
  }

  function makeBot(G, rules, options, random) {
    const o = Object.assign({}, DEFAULTS, options), rnd = random || Math.random;
    const salt = (rnd() * 4294967296) | 0, scratch = G.newGame(rules), walk = G.newGame(rules), target = scratch.R.pointsToWin;
    // Blue's chance of winning the match from a score, if every point were a coin flip.
    const match = Array.from({ length: target + 2 }, () => new Float64Array(target + 2));
    for (let b = target + 1; b >= 0; b--) for (let r = target + 1; r >= 0; r--) {
      match[b][r] = b >= target ? 1 : r >= target ? 0 : (match[b + 1][r] + match[b][r + 1]) / 2;
    }
    function value(s) {
      if (s.winner >= 0) return s.winner === 0 ? 1 : 0;
      const b = s.score[0], r = s.score[1];
      let p = G.guess(s);
      if (o.jitter) p = lucky(p, o.jitter * (((Math.imul((G.key(s) % 4294967296) ^ salt, 0x5bd1e995) >>> 8) & 1023) / 511.5 - 1));
      return p * match[b + 1][r] + (1 - p) * match[b][r + 1];
    }

    let table = new Map(), me = 0, deepest = 0, count = 0;
    const node = first => ({ first, n: 0, w: 0, kids: null, top: -1 }); // top: the value of its best well-tried move, once known
    const banned = (s, a) => {
      if (!o.ban.length || s.turn !== me || a === G.END) return false;
      if (o.ban.includes('duel') && G.chance(s, a) >= 0) return true;
      const name = G.ACTION_NAMES[a >> 2];
      if (o.ban.includes('wide') && (a >> 2 === G.BEAM || (a >> 2 >= G.BUILD_FLOOR && a >> 2 <= G.RAMP_DOWN))) {
        const W = s.g.W, d = a & 3;
        let n = s.g.near[s.pos[me] * 4 + d];
        for (let k = a >> 2 === G.BEAM ? G.beamCells(s, me, s.pos[me], d) : 1; k > 0; k--, n = s.g.near[n * 4 + d]) if (Math.abs(n % W - (W >> 1)) > 1) return true;
      }
      return o.ban.includes(name) || (o.ban.includes('ramp') && name.startsWith('ramp'));
    };
    function reach(s, a, won) {
      G.apply(G.copy(scratch, s), a, won);
      count++;
      const id = G.key(scratch);
      let x = table.get(id);
      if (!x) { x = node(value(scratch)); x.over = scratch.winner >= 0; table.set(id, x); }
      return x;
    }
    function expand(x, s) {
      const kids = [];
      for (const a of G.legal(s)) {
        if (banned(s, a)) continue;
        let p = G.chance(s, a);
        if (p >= 0) p = lucky(p, s.turn === me ? o.luck : -o.luck);
        const kid = { a, p, win: null, lose: null, n: 0, q: 0 };
        if (p !== 0) kid.win = reach(s, a, true);
        if (p >= 0 && p < 1) kid.lose = reach(s, a, false);
        refresh(kid);
        kids.push(kid);
      }
      x.kids = kids;
    }
    const keep = 1 - o.hurry;
    // The average alone punishes whoever has many poor moves to try, which makes handing over the turn look good.
    const mean = x => (x.n ? (x.w + o.trust * x.first) / (x.n + o.trust) : x.first);
    const worth = x => 0.5 + keep * ((x.top < 0 ? mean(x) : (1 - o.mix) * mean(x) + o.mix * x.top) - 0.5);
    function settle(x, sign) {
      let most = 0, best = -Infinity;
      for (const k of x.kids) if (k.n > most) most = k.n;
      for (const k of x.kids) if (k.n >= most * 0.3 && sign * k.q > best) best = sign * k.q;
      x.top = sign * best;
    }
    function refresh(k) {
      k.q = !k.lose ? worth(k.win) : !k.win ? worth(k.lose) : k.p * worth(k.win) + (1 - k.p) * worth(k.lose);
    }
    function visit(x, s, depth) {
      let v;
      if (x.over) v = x.first;
      else if (x.n === 0 && depth > 0) v = x.first;
      else {
        if (!x.kids) expand(x, s);
        const kid = choose(x, s), sign = s.turn ? -1 : 1;
        // Look at both duel results in proportion to their odds instead of rolling dice.
        const won = !!kid.win && (!kid.lose || kid.win.n * (1 - kid.p) <= kid.lose.n * kid.p);
        G.apply(s, kid.a, won);
        v = visit(won ? kid.win : kid.lose, s, depth + 1);
        refresh(kid);
        kid.n++;
        if (o.mix) settle(x, sign);
        v = kid.lose && kid.win ? kid.q : 0.5 + keep * (v - 0.5);
      }
      if (depth > deepest) deepest = depth;
      x.n++;
      x.w += v;
      return v;
    }
    function choose(x, s) {
      const b = s.score[0], r = s.score[1], c = o.explore * (match[b + 1][r] - match[b][r + 1]);
      const log = Math.log(x.n + 1), sign = s.turn ? -1 : 1;
      let best = null, top = -Infinity;
      for (const kid of x.kids) {
        const u = sign * kid.q + c * Math.sqrt(log / (kid.n + 1));
        if (u > top) { top = u; best = kid; }
      }
      return best;
    }

    // Returns a search that can be run a little at a time, so a page stays responsive.
    function think(state) {
      if (table.size > 250000) table = new Map();
      me = state.turn;
      deepest = 0;
      const id = G.key(state);
      let top = table.get(id);
      if (!top) table.set(id, top = node(value(state)));
      const sign = me ? -1 : 1;
      const search = {
        top,
        visits(n) { for (let i = 0; i < n; i++) visit(top, G.copy(walk, state), 0); },
        upTo(n) { while (top.n < n) visit(top, G.copy(walk, state), 0); },
        // The most examined move, not the best looking one: it has the most evidence.
        best() {
          if (state.turnNo <= o.opening) {
            const most = Math.max(...top.kids.map(k => k.n)), good = top.kids.filter(k => k.n > most * 0.35);
            let pick = rnd() * good.reduce((t, k) => t + k.n, 0);
            for (const k of good) if ((pick -= k.n) <= 0) return k;
          }
          return top.kids.reduce((x, k) => (k.n > x.n || (k.n === x.n && sign * k.q > sign * x.q) ? k : x));
        },
        blueChance: () => search.best().q,
        depth: () => deepest,
      };
      return search;
    }
    return { think, value, options: o, evals: () => count };
  }

  const api = { makeBot, lucky, seeded, DEFAULTS };
  if (typeof module !== 'undefined' && module.exports) module.exports = api;
  else root.BuildBot = api;
})(typeof window !== 'undefined' ? window : globalThis);
