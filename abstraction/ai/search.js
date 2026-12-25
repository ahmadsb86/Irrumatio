// The computer player: Monte Carlo tree search. It grows a tree of possible futures,
// one whole turn per level, and spends its time on the futures that look best for
// whoever is choosing. Duels are real chance events in the tree. No training, no
// neural net: every move is worked out from the rules when it is needed.
(function (root) {
  'use strict';
  const inNode = typeof module !== 'undefined' && module.exports;
  const G = inNode ? require('../engine.js') : root.Grid;
  const B = inNode ? require('./board.js') : root.GridBoard;

  const DEFAULTS = {
    explore: 0.2,     // how much to favour rarely tried moves; 0 would be pure greed
    trust: 2,         // how many visits the first guess about a move is worth
    hurry: 0.05,      // how much a lead fades per turn, so a bot that is ahead cashes it in
    leaf: 'guess',    // how a new position is judged: 'guess' | 'playout' | 'mix'
    // First guess at who scores next, in log-odds. Only a starting point: search corrects it.
    ahead: 0.6, tempo: 0.6, network: 0.25,
    playoutSloppy: 0.25, // how often a playout move is random instead of the shortest way
    playoutTurns: 40,
  };

  function makeBot(rules, options, random) {
    const o = Object.assign({}, DEFAULTS, options), rnd = random || Math.random;
    const board = B.makeBoard(Object.assign({}, G.DEFAULT_RULES, rules));
    const R = board.rules, target = R.pointsToWin, [homeB, homeR] = board.home;
    let nodes = 0;

    // Blue's chance of winning the match from a score, if every point were a coin flip.
    const match = Array.from({ length: target + 1 }, () => new Float64Array(target + 1));
    for (let b = target; b >= 0; b--) for (let r = target; r >= 0; r--) {
      match[b][r] = b === target ? 1 : r === target ? 0 : (match[b + 1][r] + match[b][r + 1]) / 2;
    }

    // ---- judging a position (always blue's chance of winning) ----
    function guess(x) {
      if (x.b === target) return 1;
      if (x.r === target) return 0;
      const db = x.l.dist[0], dr = x.l.dist[1];
      const z = o.ahead * (dr[x.red] - db[x.blue]) + (x.turn ? -o.tempo : o.tempo) + o.network * (dr[homeR] - db[homeB]);
      const p = 1 / (1 + Math.exp(-z));
      return p * match[x.b + 1][x.r] + (1 - p) * match[x.b][x.r + 1];
    }
    // Plays quick, sloppy turns until someone scores.
    function playout(x) {
      let l = x.l, t = x.turn;
      const pos = [x.blue, x.red];
      for (let k = 0; k < o.playoutTurns; k++, t ^= 1) {
        for (let left = R.movesPerTurn; left > 0;) {
          const here = pos[t], sloppy = rnd() < o.playoutSloppy;
          if (sloppy && rnd() < 0.5) {
            const up = board.pickup(l, t, here), down = board.place(l, t, here);
            if (up) l = up; else if (down && down.price <= left) { l = down.layout; left -= down.price; }
          }
          const ways = board.near[here], hops = l.links[t].get(here), cost = l.cost[t], d = l.dist[t];
          const total = ways.length + (hops ? hops.length : 0);
          let to = -1, best = 1e9, price = 0;
          const pick = sloppy ? Math.floor(rnd() * total) : -1;
          for (let i = 0; i < total; i++) {
            const j = i < ways.length ? ways[i].to : hops[i - ways.length].to, c = i < ways.length ? cost[j] : 1;
            const v = i === pick ? -1 : c + d[j] + rnd() * 0.5;
            if (c <= left && v < best) { best = v; to = j; price = c; }
          }
          if (to < 0) break;
          left -= price;
          pos[t] = to;
          if (to === pos[t ^ 1]) {
            const won = rnd() < board.odds(l, t, to);
            pos[won ? t ^ 1 : t] = board.home[won ? t ^ 1 : t];
            left = 0;
          }
          if (board.isGoal[t][pos[t]]) return t === 0 ? match[x.b + 1][x.r] : match[x.b][x.r + 1];
        }
      }
      return guess({ l, blue: pos[0], red: pos[1], turn: t, b: x.b, r: x.r });
    }
    function judge(x) {
      if (x.b === target || x.r === target || o.leaf === 'guess') return x.first;
      return o.leaf === 'playout' ? playout(x) : (playout(x) + x.first) / 2;
    }

    // ---- the tree ----
    const placeKey = (l, blue, red, turn) => ((l.look * 256 + blue) * 256 + red) * 2 + turn;
    function node(parent, l, blue, red, turn, b, r) {
      nodes++;
      const x = { parent, l, blue, red, turn, b, r, kids: null, n: 0, w: 0, first: 0, key: 0 };
      if (R.repeatLimit) {
        x.key = placeKey(l, blue, red, turn);
        let times = 1, y = parent;
        for (; y && y.b === b && y.r === r; y = y.parent) if (y.key === x.key) times++;
        if (!y && seenBefore) times += seenBefore.get(x.key) || 0;
        if (times >= R.repeatLimit && R.repeatPenalty) {
          if (turn) x.r = ++r; else x.b = ++b; // the player now to move gets the point
        }
        if (times >= R.repeatLimit) { x.blue = homeB; x.red = homeR; x.key = placeKey(l, homeB, homeR, turn); }
      }
      x.first = guess(x);
      return x;
    }
    let seenBefore = null;

    function after(x, turn, won) {
      const t = x.turn, foe = t ^ 1;
      const pos = [x.blue, x.red];
      pos[t] = turn.tile;
      if (turn.kind === B.DUEL) pos[won ? foe : t] = board.home[won ? foe : t];
      if (turn.kind === B.SCORE || (turn.kind === B.DUEL && won && board.isGoal[t][turn.tile])) {
        return node(x, turn.l, homeB, homeR, foe, x.b + (t === 0 ? 1 : 0), x.r + (t === 1 ? 1 : 0));
      }
      return node(x, turn.l, pos[0], pos[1], foe, x.b, x.r);
    }
    function expand(x, moves) {
      const list = board.turns(x.l, x.turn, x.turn ? x.red : x.blue, x.turn ? x.blue : x.red, moves);
      x.kids = list.map(turn => {
        const win = after(x, turn, true), lose = turn.kind === B.DUEL ? after(x, turn, false) : null;
        const kid = { turn, win, lose, p: turn.p, n: 0, q: 0 };
        refresh(kid);
        if (!x.keepPaths) turn.via = null;
        return kid;
      });
    }
    // A move is worth the average of its results, weighted by how likely they are.
    const keep = 1 - o.hurry;
    const worth = x => 0.5 + keep * ((x.n ? (x.w + o.trust * x.first) / (x.n + o.trust) : x.first) - 0.5);
    function refresh(kid) { kid.q = kid.lose ? kid.p * worth(kid.win) + (1 - kid.p) * worth(kid.lose) : worth(kid.win); }

    function visit(x, moves) {
      let v;
      if (x.b === target || x.r === target) v = x.first;
      else if (x.n === 0 && !x.keepPaths) v = judge(x);
      else {
        if (!x.kids) expand(x, moves);
        const kid = choose(x);
        // Look at both duel results in proportion to their odds instead of rolling dice.
        const down = kid.lose && kid.lose.n * kid.p < kid.win.n * (1 - kid.p) ? kid.lose : kid.win;
        v = visit(down, R.movesPerTurn);
        refresh(kid);
        kid.n++;
        v = kid.lose ? kid.q : 0.5 + keep * (v - 0.5);
      }
      x.n++;
      x.w += v;
      return v;
    }
    function choose(x) {
      const swing = match[Math.min(target, x.b + 1)][x.r] - match[x.b][Math.min(target, x.r + 1)];
      const c = o.explore * swing, log = Math.log(x.n + 1), sign = x.turn ? -1 : 1;
      let best = null, top = -Infinity;
      for (const kid of x.kids) {
        const u = sign * kid.q + c * Math.sqrt(log / (kid.n + 1));
        if (u > top) { top = u; best = kid; }
      }
      return best;
    }

    // ---- using it ----
    // Returns a search that can be run a little at a time, so a page stays responsive.
    function think(state) {
      if (board.size() > 40000) board.forget();
      seenBefore = null;
      const l = board.layoutOf(state.pieces), P = state.players, t = state.turn === 'blue' ? 0 : 1;
      const before = nodes, top = node(null, l, board.tileOf(P.blue), board.tileOf(P.red), t, state.score.blue, state.score.red);
      top.blue = board.tileOf(P.blue); top.red = board.tileOf(P.red);
      top.key = 0; // the current position is already counted in state.seen
      top.keepPaths = true;
      seenBefore = new Map();
      for (const key in state.seen || {}) {
        const [turn, at, look] = key.split('|'), [a, b, c, d] = at.split(',').map(Number);
        seenBefore.set(placeKey({ look: board.lookOf(look) }, a * R.size + b, c * R.size + d, turn === 'b' ? 0 : 1), state.seen[key]);
      }
      const search = {
        top,
        visits: count => { for (let i = 0; i < count; i++) visit(top, state.moves); },
        // The most examined move, not the best looking one: it has the most evidence.
        best() {
          const sign = t ? -1 : 1;
          return top.kids.reduce((a, k) => (k.n > a.n || (k.n === a.n && sign * k.q > sign * a.q) ? k : a));
        },
        path: () => board.pathOf(search.best().turn),
        blueChance: () => search.best().q,
        nodes: () => nodes - before,
        // How many turns ahead the main line goes.
        depth() { let d = 0; for (let x = top; x && x.kids; d++) { const k = x.kids.reduce((a, b) => (b.n > a.n ? b : a)); x = k.lose && k.lose.n > k.win.n ? k.lose : k.win; } return d; },
      };
      return search;
    }
    function pick(state, visits) {
      const s = think(state);
      s.visits(visits);
      return s;
    }
    return { think, pick, board, guess, options: o };
  }

  const api = { makeBot, DEFAULTS };
  if (inNode) module.exports = api;
  else root.GridBot = api;
})(typeof window !== 'undefined' ? window : globalThis);
