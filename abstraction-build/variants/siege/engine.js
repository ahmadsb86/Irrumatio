// The rules of the building game, with no drawing code. The page, the bot and every
// simulation play through this file. A variant is a copy of it with other rules.
//
// A cell holds at most one piece: nothing (void), a floor at a height, or a ramp that
// rises one level in a direction. You can walk level, up a ramp, or drop down.
// Works as a browser <script> (window.BuildGame) and in Node (require).
(function (root) {
  'use strict';
  const DEFAULT_RULES = {
    width: 13, length: 15,    // columns, and rows from one end to the other
    baseWidth: 5,            // each player's end platform: that many unbreakable floors
    actions: 4,              // per turn
    firstActions: 2,         // in the first turn of a point, to make up for going first
    breakCost: 2,            // actions to break a piece
    maxHeight: 3,
    stock: 20,               // build points each; a piece costs 1 + its height, the breaker gets them
    wage: 2,                 // build points at the start of each of your turns
    pay: 1,                  // and this many more for each lamp you hold
    stockMax: 30,            // never more than this from those two
    lamps: [[2, 7], [10, 7], [1, 4], [11, 10], [11, 4], [1, 10]], // column, row. Yours while a chain of your own pieces joins it to your platform
    goal: 15,                // every turn that ends moves the light one step per lamp of lead; this far is a point (0: off)
    run: true,               // one action takes you along a straight line of your own pieces, to its end or a side branch
    beam: 3,                 // one action also lays a straight row of up to this many floors at your height (0: off)
    fall: true,              // pieces cut off from their owner's platform (and from any pillar) fall when a turn ends
    grace: true,             // true: only at the end of the owner's own turn, so there is one turn to repair
    refund: 0,               // share of a fallen piece's build points that goes back to its owner
    pillars: 3,              // how many pillars a player may have standing: a pillar holds up all that joins it (0: off)
    careful: true,           // only for tests: false makes the bot blind to what hangs on what
    pillarCost: 3,           // build points, plus the height
    evenChance: 0.3,         // attacker's chance when less than a full level above; a full level always wins
    leap: true,              // from above you can jump over one cell onto something a level or more lower
    leapCost: 1,
    farBreak: true,          // from above you can also break a piece two cells away that is a level or more lower
    breakUp: 0,              // how far above your feet you can break
    pointsToWin: 2,
    gate: 2,                 // lamps you must hold to step onto the other platform (0: none)
    clock: 60,               // turns without a point: it goes to whoever has the light, then whoever is further along
    wipe: true,              // true: all builds vanish after a point
  };
  // Directions: 0 up the screen (blue's way), 1 right, 2 down, 3 left.
  const EMPTY = 0, FLOOR = 1, RAMP = 2; // a ramp's kind is RAMP + the direction it rises
  // An action is type * 4 + direction. END is on its own.
  const STEP = 0, BUILD_FLOOR = 1, RAMP_UP = 2, RAMP_DOWN = 3, BREAK = 4, END = 20, LEAP = 6, FAR = 7, RUN = 8, BEAM = 9, PILLAR = 40;
  const ACTION_NAMES = ['step', 'floor', 'rampUp', 'rampDown', 'break', 'end', 'leap', 'break', 'run', 'beam', 'pillar'];
  const typeOf = a => a >> 2, dirOf = a => a & 3, opp = d => (d + 2) & 3;

  const geometry = new Map();
  function geo(W, L) {
    const id = W * 100 + L;
    let g = geometry.get(id);
    if (g) return g;
    const N = W * L, near = new Int16Array(N * 4).fill(-1);
    for (let c = 0; c < N; c++) {
      const r = (c / W) | 0, x = c % W;
      if (r > 0) near[c * 4] = c - W;
      if (x < W - 1) near[c * 4 + 1] = c + 1;
      if (r < L - 1) near[c * 4 + 2] = c + W;
      if (x > 0) near[c * 4 + 3] = c - 1;
    }
    g = { W, L, N, near };
    geometry.set(id, g);
    return g;
  }

  function newGame(overrides) {
    const R = Object.assign({}, DEFAULT_RULES, overrides), g = geo(R.width, R.length);
    const s = {
      R, g,
      kind: new Uint8Array(g.N), ht: new Int8Array(g.N),
      own: new Int8Array(g.N).fill(-1),   // who built it
      post: new Uint8Array(g.N),          // 1: a pillar stands under it
      base: new Int8Array(g.N).fill(-1),  // whose end platform it is
      pos: [0, 0], stock: [R.stock, R.stock], score: [0, 0],
      turn: 0, left: R.firstActions || R.actions, turnNo: 1, clock: 0, light: 0, winner: -1,
      // light: how far the light is toward Blue (+) or Red (-)
      lampAt: R.lamps.map(([x, y]) => y * R.width + x),
      home: [0, 0], log: null, // log: an array to receive events, or null
    };
    const from = (R.width - R.baseWidth) >> 1, mid = R.width >> 1;
    for (let i = 0; i < R.baseWidth; i++) for (const t of [0, 1]) {
      const c = (t ? 0 : R.length - 1) * R.width + from + i;
      s.kind[c] = FLOOR; s.base[c] = t;
    }
    s.home = [(R.length - 1) * R.width + mid, mid];
    s.pos = s.home.slice();
    return s;
  }
  function clone(s) {
    return { R: s.R, g: s.g, kind: s.kind.slice(), ht: s.ht.slice(), own: s.own.slice(), post: s.post.slice(), base: s.base,
      pos: s.pos.slice(), stock: s.stock.slice(), score: s.score.slice(), turn: s.turn, left: s.left,
      turnNo: s.turnNo, clock: s.clock, light: s.light, winner: s.winner, lampAt: s.lampAt, home: s.home, log: null };
  }

  function copy(to, s) { // like clone, but reuses the arrays of `to`
    to.kind.set(s.kind); to.ht.set(s.ht); to.own.set(s.own); to.post.set(s.post);
    to.pos[0] = s.pos[0]; to.pos[1] = s.pos[1]; to.stock[0] = s.stock[0]; to.stock[1] = s.stock[1];
    to.score[0] = s.score[0]; to.score[1] = s.score[1];
    to.turn = s.turn; to.left = s.left; to.turnNo = s.turnNo; to.clock = s.clock; to.light = s.light; to.winner = s.winner;
    return to;
  }

  // ---- heights ----
  // Height you leave a piece at through side d, and the height you need to enter through side d.
  // Beside a ramp counts as low when leaving and high when entering, so ramps are used end to end.
  function outHeight(s, c, d) { const k = s.kind[c]; return s.ht[c] + (k === RAMP + d ? 1 : 0); }
  function inHeight(s, c, d) { const k = s.kind[c]; return s.ht[c] + (k === FLOOR || k === RAMP + opp(d) ? 0 : 1); }
  // Where a new piece can join side d of a piece: a height, or -1 (the sides of a ramp).
  function joint(s, c, d) {
    const k = s.kind[c];
    return k === FLOOR || k === RAMP + opp(d) ? s.ht[c] : k === RAMP + d ? s.ht[c] + 1 : -1;
  }
  const standing = (s, c) => s.ht[c] + (s.kind[c] >= RAMP ? 0.5 : 0);
  const canWalk = (s, c, d) => {
    const n = s.g.near[c * 4 + d];
    return n >= 0 && s.kind[n] !== EMPTY && outHeight(s, c, d) >= inHeight(s, n, opp(d));
  };
  const priceAt = h => 1 + h;

  // Where a leap from c through side d lands, or -1. You need to be a full level above the landing,
  // nothing in between may stick up higher than your feet, and you cannot leap over a player.
  function leapTo(s, c, d) {
    const m = s.g.near[c * 4 + d];
    if (m < 0) return -1;
    const n = s.g.near[m * 4 + d];
    if (n < 0 || s.kind[n] === EMPTY) return -1;
    const o = outHeight(s, c, d);
    if (inHeight(s, n, opp(d)) > o - 1) return -1;
    if (s.kind[m] !== EMPTY && s.ht[m] + (s.kind[m] >= RAMP ? 1 : 0) > o) return -1;
    return m === s.pos[0] || m === s.pos[1] ? -1 : n;
  }

  // The piece two cells away through side d that can be broken from above, or -1.
  function farPiece(s, c, d) {
    const m = s.g.near[c * 4 + d];
    if (m < 0) return -1;
    const n = s.g.near[m * 4 + d], o = outHeight(s, c, d);
    if (n < 0 || s.kind[n] === EMPTY || s.base[n] >= 0 || s.ht[n] > o - 1) return -1;
    return s.kind[m] !== EMPTY && s.ht[m] + (s.kind[m] >= RAMP ? 1 : 0) > o ? -1 : n;
  }
  // Do two neighbouring pieces join, so that you can walk between them at least one way?
  const joins = (s, c, d) => canWalk(s, c, d) || canWalk(s, s.g.near[c * 4 + d], opp(d));
  // Where a run by player t from c through side d ends, or -1 if it is no further than a step.
  function runTo(s, t, c, d) {
    const near = s.g.near, foe = s.pos[1 - t], mine = n => n >= 0 && (s.own[n] === t || s.base[n] === t);
    let x = c, cells = 0;
    for (;;) {
      const n = near[x * 4 + d];
      if (!mine(n) || n === foe || !canWalk(s, x, d)) break;
      x = n; cells++;
      const l = (d + 1) & 3, r = (d + 3) & 3;
      if ((mine(near[x * 4 + l]) && canWalk(s, x, l)) || (mine(near[x * 4 + r]) && canWalk(s, x, r))) break;
    }
    return cells > 1 ? x : -1;
  }
  // How many floors a beam from c through side d lays: as many as fit and t can pay for, or 0 if under two.
  function beamCells(s, t, c, d) {
    const h = joint(s, c, d), near = s.g.near;
    if (h < 0) return 0;
    let n = near[c * 4 + d], k = 0;
    while (k < s.R.beam && n >= 0 && s.kind[n] === EMPTY && s.stock[t] >= (k + 1) * priceAt(h)) { k++; n = near[n * 4 + d]; }
    return k > 1 ? k : 0;
  }
  // Marks every piece of t that a chain of t's own pieces joins to its platform.
  const linkOf = [new Int32Array(1024), new Int32Array(1024)], stack = new Int32Array(1024);
  let linkStamp = 0;
  // With `posts`, a chain to one of t's pillars will do.
  function links(s, t, posts) {
    const mark = linkOf[t], near = s.g.near, now = ++linkStamp;
    let n = 0;
    for (let c = 0; c < s.g.N; c++) if (s.base[c] === t || (posts && s.post[c] && s.own[c] === t)) { mark[c] = now; stack[n++] = c; }
    while (n) {
      const c = stack[--n];
      for (let d = 0; d < 4; d++) {
        const x = near[c * 4 + d];
        if (x < 0 || mark[x] === now || s.own[x] !== t || !joins(s, c, d)) continue;
        mark[x] = now; stack[n++] = x;
      }
    }
    return now;
  }
  function held(s, t) {
    const now = links(s, t);
    let n = 0;
    for (const c of s.lampAt) if (linkOf[t][c] === now) n++;
    return n;
  }
  const postsOf = (s, t) => { let n = 0; for (let c = 0; c < s.g.N; c++) if (s.post[c] && s.own[c] === t) n++; return n; };
  const canPillar = (s, t) => {
    const c = s.pos[t];
    return s.R.pillars > 0 && s.own[c] === t && s.kind[c] === FLOOR && !s.post[c]
      && s.stock[t] >= s.R.pillarCost + s.ht[c] && postsOf(s, t) < s.R.pillars;
  };
  const ahead = (s, t) => { const r = (s.pos[t] / s.g.W) | 0; return t ? r : s.R.length - 1 - r; };

  // ---- moves ----
  function legal(s, out) {
    out = out || [];
    out.length = 0;
    if (s.winner >= 0) return out;
    const R = s.R, t = s.turn, c = s.pos[t], foe = s.pos[1 - t], near = s.g.near, stock = s.stock[t];
    let open = -1; // is the way onto the other platform open? Worked out only when somebody is next to it
    const enter = n => s.base[n] !== 1 - t || !R.gate || (open < 0 ? open = held(s, t) >= R.gate ? 1 : 0 : open) === 1;
    for (let d = 0; d < 4; d++) {
      const n = near[c * 4 + d];
      if (n < 0) continue;
      if (R.leap && s.left >= R.leapCost) {
        const to = leapTo(s, c, d);
        if (to >= 0 && enter(to)) out.push(LEAP * 4 + d);
      }
      if (R.run && runTo(s, t, c, d) >= 0) out.push(RUN * 4 + d);
      if (R.farBreak && s.left >= R.breakCost && farPiece(s, c, d) >= 0) out.push(FAR * 4 + d);
      if (s.kind[n] !== EMPTY) {
        // Never strike upward.
        if (outHeight(s, c, d) >= inHeight(s, n, opp(d)) && (n !== foe || standing(s, c) >= standing(s, n)) && enter(n)) out.push(d);
        if (s.left >= R.breakCost && s.base[n] < 0 && s.ht[n] <= standing(s, c) + R.breakUp) out.push(BREAK * 4 + d);
      } else {
        const h = joint(s, c, d);
        if (h < 0) continue;
        if (stock >= priceAt(h)) {
          out.push(BUILD_FLOOR * 4 + d);
          if (h < R.maxHeight) out.push(RAMP_UP * 4 + d);
          if (R.beam && beamCells(s, t, c, d)) out.push(BEAM * 4 + d);
        }
        if (h > 0 && stock >= priceAt(h - 1)) out.push(RAMP_DOWN * 4 + d);
      }
    }
    if (canPillar(s, t)) out.push(PILLAR);
    out.push(END);
    return out;
  }

  // The attacker's chance if this action starts a duel, else -1.
  function chance(s, a) {
    const type = a >> 2;
    if (type !== STEP && type !== LEAP) return -1;
    const t = s.turn, c = s.pos[t], n = type === LEAP ? leapTo(s, c, a & 3) : s.g.near[c * 4 + a];
    if (n !== s.pos[1 - t]) return -1;
    return standing(s, c) - standing(s, n) >= 1 ? 1 : s.R.evenChance;
  }

  function clear(s, c) { s.kind[c] = EMPTY; s.ht[c] = 0; s.own[c] = -1; s.post[c] = 0; }
  function sendHome(s, t) { s.pos[t] = s.home[t]; }
  function passTurn(s) {
    const R = s.R;
    if (R.fall) for (const t of [0, 1]) {
      if (R.grace && t !== s.turn) continue;
      const now = links(s, t, true);
      let fell = 0;
      for (let c = 0; c < s.g.N; c++) if (s.own[c] === t && linkOf[t][c] !== now) {
        s.stock[t] += Math.floor(R.refund * priceAt(s.ht[c]));
        clear(s, c); fell++;
        if (s.log) s.log.push({ type: 'pieceFell' });
        for (const p of [0, 1]) if (s.pos[p] === c) { sendHome(s, p); if (s.log) s.log.push({ type: 'fall', team: p, cell: c }); }
      }
      if (s.log && fell) s.log.push({ type: fell > 5 ? 'bigCollapse' : 'smallCollapse' });
    }
    const blue = held(s, 0), red = held(s, 1), before = s.light;
    s.light += blue - red;
    if (s.log && blue + red) s.log.push({ type: 'lampTurns' });
    if (s.log && before * s.light < 0) s.log.push({ type: 'lightCrossed' });
    if (R.goal && Math.abs(s.light) >= R.goal) { s.turnNo++; givePoint(s, s.light > 0 ? 0 : 1, 'light'); return; }
    s.turn = 1 - s.turn; s.left = R.actions; s.turnNo++; s.clock++;
    const t = s.turn, more = R.wage + R.pay * (t ? red : blue);
    if (s.stock[t] < R.stockMax) s.stock[t] = Math.min(R.stockMax, s.stock[t] + more);
    if (R.clock && s.clock >= R.clock) {
      const lead = s.light || ahead(s, 0) - ahead(s, 1);
      if (s.log) s.log.push({ type: 'clock' });
      if (lead) givePoint(s, lead > 0 ? 0 : 1, 'clock');
      else { sendHome(s, 0); sendHome(s, 1); s.clock = 0; }
    }
  }
  function givePoint(s, t, how) {
    s.score[t]++;
    if (s.log) s.log.push({ type: 'point', team: t, how });
    if (s.score[t] >= s.R.pointsToWin) { s.winner = t; return; }
    sendHome(s, 0); sendHome(s, 1);
    s.clock = 0;
    s.light = 0;
    s.turn = 1 - t; s.left = s.R.firstActions || s.R.actions; // whoever was scored on moves first
    if (s.R.wipe) {
      for (let c = 0; c < s.g.N; c++) if (s.base[c] < 0) clear(s, c);
      s.stock[0] = s.stock[1] = s.R.stock;
    }
  }

  // Changes s. `won` says how a duel ends (true: the attacker wins); see chance().
  function apply(s, a, won) {
    const t = s.turn, foe = 1 - t, c = s.pos[t];
    if (a === END) { passTurn(s); return s; }
    if (a === PILLAR) {
      s.left--; s.stock[t] -= s.R.pillarCost + s.ht[c]; s.post[c] = 1;
      if (s.left <= 0) passTurn(s);
      return s;
    }
    const type = a >> 2, d = a & 3, n = type === LEAP ? leapTo(s, c, d) : type === FAR ? farPiece(s, c, d) : type === RUN ? runTo(s, t, c, d) : s.g.near[c * 4 + d];
    if (type === RUN) { s.left--; s.pos[t] = n; }
    else if (type === BEAM) {
      const h = joint(s, c, d);
      s.left--;
      for (let k = beamCells(s, t, c, d), x = n; k > 0; k--, x = s.g.near[x * 4 + d]) {
        s.stock[t] -= priceAt(h); s.kind[x] = FLOOR; s.ht[x] = h; s.own[x] = t;
      }
    }
    else if (type === STEP || type === LEAP) {
      s.left -= type === LEAP ? s.R.leapCost : 1;
      if (n === s.pos[foe]) {
        if (s.log) s.log.push({ type: 'duel', attacker: t, won: !!won, cell: n });
        if (!won) { sendHome(s, t); passTurn(s); return s; }
        sendHome(s, foe);
        s.pos[t] = n;
        if (s.base[n] === foe) givePoint(s, t, 'walk'); else passTurn(s);
        return s;
      }
      s.pos[t] = n;
      if (s.base[n] === foe) { givePoint(s, t, 'walk'); return s; }
    } else if (type === BREAK || type === FAR) {
      if (type === FAR && s.log) s.log.push({ type: 'farBreak' });
      s.left -= s.R.breakCost;
      s.stock[t] += priceAt(s.ht[n]);
      clear(s, n);
      if (n === s.pos[foe]) { sendHome(s, foe); if (s.log) s.log.push({ type: 'fall', team: foe, cell: n }); }
    } else {
      s.left--;
      const h = joint(s, c, d), low = type === RAMP_DOWN ? h - 1 : h;
      s.stock[t] -= priceAt(low);
      s.kind[n] = type === BUILD_FLOOR ? FLOOR : RAMP + (type === RAMP_UP ? d : opp(d));
      s.ht[n] = low; s.own[n] = t;
    }
    if (s.left <= 0) passTurn(s);
    return s;
  }

  // ---- for the bot ----
  // Actions player t needs to reach the far platform if nobody interferes,
  // building, climbing and breaking on the way.
  const seen = new Int32Array(4096), buckets = Array.from({ length: 64 }, () => new Int32Array(1024)), fill = new Int32Array(64);
  let stamp = 0;
  function distance(s, t) {
    const near = s.g.near, H = 8, kind = s.kind, ht = s.ht, base = s.base, foe = 1 - t, brk = s.R.breakCost + 2, top = s.R.maxHeight;
    const leap = s.R.leap, leapCost = s.R.leapCost, up = s.R.breakUp;
    stamp++;
    fill.fill(0);
    buckets[0][fill[0]++] = s.pos[t] * H + ht[s.pos[t]];
    for (let cost = 0; cost < 60; cost++) {
      for (let i = 0; i < fill[cost]; i++) {
        const x = buckets[cost][i];
        if (seen[x] === stamp) continue;
        seen[x] = stamp;
        const c = x >> 3, h = x & 7;
        if (base[c] === foe) return cost;
        const k = kind[c], real = k !== EMPTY && ht[c] === h;
        for (let d = 0; d < 4; d++) {
          const n = near[c * 4 + d];
          if (n < 0) continue;
          const o = real && k === RAMP + d ? h + 1 : h, kn = kind[n];
          if (s.R.run && real && (s.own[n] === t || base[n] === t)) {
            const m = runTo(s, t, c, d);
            if (m >= 0 && seen[m * H + ht[m]] !== stamp && fill[cost + 1] < 1000) buckets[cost + 1][fill[cost + 1]++] = m * H + ht[m];
          }
          if (leap && o > 0) { // over the next cell, down onto something lower
            const m = near[n * 4 + d];
            if (m >= 0 && kind[m] !== EMPTY && (kn === EMPTY || ht[n] + (kn >= RAMP ? 1 : 0) <= o)
              && ht[m] + (kind[m] === FLOOR || kind[m] === RAMP + d ? 0 : 1) < o) {
              const id = m * H + ht[m];
              if (seen[id] !== stamp && fill[cost + leapCost] < 1000) buckets[cost + leapCost][fill[cost + leapCost]++] = id;
            }
          }
          let to = -1, price = 0;
          if (kn !== EMPTY) {
            const e = ht[n] + (kn === FLOOR || kn === RAMP + d ? 0 : 1);
            if (o >= e) { to = n * H + ht[n]; price = 1; }
            else if (base[n] < 0 && ht[n] <= o + up) {
              to = n * H + o; price = brk;
              if (ht[n] === o && fill[cost + brk] < 1000) { to = -1; } // side of a ramp: same id as the real piece, go round
            }
          } else {
            to = n * H + o; price = 2;
            if (o < top && seen[to + 1] !== stamp && fill[cost + 2] < 1000) buckets[cost + 2][fill[cost + 2]++] = to + 1;
          }
          if (to >= 0 && seen[to] !== stamp && cost + price < 64 && fill[cost + price] < 1000) buckets[cost + price][fill[cost + price]++] = to;
        }
      }
    }
    return 26; // walled in
  }

  // Actions player t needs to join each lamp to its network, roughly: from the network, building is 2 a
  // cell and clearing the other side's piece 2 more; from the player, the walk there counts a little.
  const cost = new Int32Array(1024), ring = Array.from({ length: 48 }, () => new Int32Array(1024)), ringN = new Int32Array(48);
  const need = [new Float64Array(64), new Float64Array(64)];
  function reachLamps(s, t) {
    const near = s.g.near, N = s.g.N, W = s.g.W, now = links(s, t), mark = linkOf[t], out = need[t];
    ringN.fill(0);
    for (let c = 0; c < N; c++) { if (mark[c] === now) { cost[c] = 0; ring[0][ringN[0]++] = c; } else cost[c] = 99; }
    for (let v = 0; v < 40; v++) for (let i = 0; i < ringN[v]; i++) {
      const c = ring[v][i];
      if (cost[c] !== v) continue;
      for (let d = 0; d < 4; d++) {
        const n = near[c * 4 + d];
        if (n < 0 || s.base[n] === 1 - t) continue;
        const to = v + (s.kind[n] === EMPTY ? 2 : s.own[n] === t ? 1 : 4);
        if (to < cost[n] && to < 48 && ringN[to] < 1000) { cost[n] = to; ring[to][ringN[to]++] = n; }
      }
    }
    const px = s.pos[t] % W, py = (s.pos[t] / W) | 0;
    for (let i = 0; i < s.lampAt.length; i++) {
      const c = s.lampAt[i];
      out[i] = mark[c] === now ? 0 : Math.min(48, cost[c]) + 0.3 * (Math.abs(px - c % W) + Math.abs(py - ((c / W) | 0)));
    }
  }

  // How sound t's structure is. One walk through it finds every piece that others hang on (a cut of it
  // drops them); sound[c] is then a rough chance that nothing c hangs on is cut, given how near the other player is.
  const num = new Int32Array(1024), low = new Int32Array(1024), order = new Int32Array(1024), par = new Int32Array(1024);
  const sound = [new Float64Array(1024), new Float64Array(1024)];
  let S = null, T = 0, count = 0;
  const rooted = c => S.base[c] === T;
  function dig(c, from, posts) {
    num[c] = low[c] = ++count; order[count] = c; par[c] = from;
    if (rooted(c) || (posts && S.post[c])) low[c] = 0; // stands on its own
    const near = S.g.near;
    for (let d = 0; d < 4; d++) {
      const x = near[c * 4 + d];
      if (x < 0 || x === from || (S.own[x] !== T && S.base[x] !== T) || !joins(S, c, d)) continue;
      if (num[x]) { if (num[x] < low[c]) low[c] = num[x]; } else { dig(x, c, posts); if (low[x] < low[c]) low[c] = low[x]; }
    }
  }
  // posts: true asks what would fall, false what would lose its line to the platform. Returns the pieces expected to be lost.
  function soundness(s, t, posts) {
    const N = s.g.N, W = s.g.W, out = sound[t], foe = s.pos[1 - t], fx = foe % W, fy = (foe / W) | 0;
    S = s; T = t; count = 0;
    num.fill(0, 0, N);
    for (let c = 0; c < N; c++) if (!num[c] && (rooted(c) || (posts && s.post[c] && s.own[c] === t))) dig(c, -1, posts);
    if (!s.R.careful) { out.fill(1, 0, N); return 0; }
    let lost = 0;
    for (let i = 1; i <= count; i++) {
      const c = order[i], p = par[c];
      let v = p < 0 ? 1 : out[p];
      if (p >= 0 && !rooted(p) && low[c] >= num[p]) {
        const far = Math.abs(p % W - fx) + Math.abs(((p / W) | 0) - fy);
        v *= 1 - TUNE.cut * Math.exp(-far / TUNE.reach) - TUNE.anyCut;
      }
      out[c] = v;
      if (s.own[c] === t) lost += 1 - v;
    }
    for (let c = 0; c < N; c++) if (!num[c]) { out[c] = 0; if (s.own[c] === t) lost++; }
    return lost;
  }

  const TUNE = { near: 1.6, tempo: 0.4, stock: 0.02, light: 2.2, lamp: 0.5, held: 0.45, race: 9, spread: 5, cut: 0.5, reach: 3, anyCut: 0.03, mass: 0.03 };
  // About how many more actions it takes t to hold enough lamps to be let onto the other platform.
  function toGate(s, t) {
    const out = need[t], n = s.lampAt.length;
    let sum = 0;
    for (let k = 0; k < s.R.gate; k++) { // the k cheapest, smallest first
      let best = -1;
      for (let i = 0; i < n; i++) if (!(used[i] === t + 1 && k) && (best < 0 || out[i] < out[best])) best = i;
      if (k === 0) used.fill(0);
      used[best] = t + 1; sum += out[best];
    }
    return 0.6 * sum;
  }
  const used = new Uint8Array(64);
  // Blue's chance of the next point, a rough first guess that search corrects.
  function guess(s) {
    reachLamps(s, 0); reachLamps(s, 1);
    const d0 = distance(s, 0) + toGate(s, 0), d1 = distance(s, 1) + toGate(s, 1), G = s.R.goal, close = d => 1 / (1 + Math.exp((d - TUNE.race) / 2.5));
    const mover = (s.turn === 0 ? 1 : -1) * s.left / s.R.actions;
    // Only a short way to the far platform counts: a bridge half way across helps both sides.
    let z = TUNE.near * (close(d0) - close(d1)) + 0.02 * (d1 - d0) + TUNE.tempo * mover + TUNE.stock * (s.stock[0] - s.stock[1]);
    if (G) {
      let lamps = 0, lead = 0;
      if (s.R.fall) z += TUNE.mass * (soundness(s, 1, true) - soundness(s, 0, true));
      soundness(s, 0, false); soundness(s, 1, false);
      for (let i = 0; i < s.lampAt.length; i++) {
        const a = need[0][i], b = need[1][i];
        lead += (a === 0 ? 1 : 0) - (b === 0 ? 1 : 0);
        lamps += TUNE.lamp * Math.tanh((b - a) / TUNE.spread) + TUNE.held * ((a === 0 ? sound[0][s.lampAt[i]] : 0) - (b === 0 ? sound[1][s.lampAt[i]] : 0));
      }
      // Where the light will be in a couple of turns. Never so sure that nothing else seems to matter.
      const soon = Math.max(-G, Math.min(G, s.light + 2 * lead));
      z += TUNE.light * soon / (G * 1.5 - Math.abs(soon)) + lamps * 1.2;
    }
    return 1 / (1 + Math.exp(-z));
  }

  // A number that is the same only for the same position (used to merge move orders).
  function key(s) {
    let a = 0x9e3779b9 ^ s.turnNo ^ (s.left << 16) ^ (s.turn << 20), b = 0x85ebca6b ^ s.left ^ (s.turn << 8);
    const N = s.g.N;
    for (let c = 0; c < N; c++) {
      const v = s.kind[c] ? s.kind[c] * 16 + s.ht[c] * 2 + (s.own[c] === 1 ? 1 : 0) + 1 + 256 * s.post[c] : 0;
      a = Math.imul(a ^ v, 0x01000193); a ^= a >>> 15;
      b = Math.imul(b + v + c, 0x5bd1e995); b ^= b >>> 13;
    }
    for (const v of [s.pos[0], s.pos[1], s.stock[0], s.stock[1], s.score[0] * 16 + s.score[1], s.clock, s.light]) {
      a = Math.imul(a ^ v, 0x01000193); a ^= a >>> 15;
      b = Math.imul(b + v, 0x5bd1e995); b ^= b >>> 13;
    }
    return (a >>> 0) * 2097152 + (b >>> 11);
  }

  // The lamps, in the colour of whoever holds them; pillars; and pieces about to fall.
  function marks(s) {
    const out = [];
    for (const t of [0, 1]) {
      const now = links(s, t, true);
      for (let c = 0; c < s.g.N; c++) if (s.own[c] === t) {
        if (s.post[c]) out.push({ cell: c, kind: 'shield', team: t });
        else if (s.R.fall && linkOf[t][c] !== now) out.push({ cell: c, kind: 'crack', team: t });
      }
    }
    const blue = links(s, 0), red = links(s, 1);
    return out.concat(s.lampAt.map(c => ({ cell: c, kind: 'lamp', team: linkOf[0][c] === blue ? 0 : linkOf[1][c] === red ? 1 : -1 })));
  }

  const INFO = {
    name: 'Siege',
    tagline: 'Whatever is cut off falls. Build so that one cut is not enough.',
    goal: s => `Light: ${s.light ? `${Math.abs(s.light)} of ${s.R.goal} toward ${s.light > 0 ? 'Blue' : 'Red'}` : 'even'}. Lamps ${held(s, 0)} – ${held(s, 1)}.`,
    rules: [
      'You have 4 actions a turn (2 in the very first turn of a point).',
      'Step to a neighbouring piece: level, up a ramp, or down. Run (1 action): along your own straight pieces, to the end or the next side branch.',
      'Build next to you: a floor, a ramp, or a beam of up to 3 floors in a line, 1 action each. A piece costs 1 build point plus its height.',
      'Break a neighbouring piece no higher than you: 2 actions, and you get its build points. From a level above you can also break a piece two cells away, or leap over a cell onto something lower.',
      'Hanging: a piece must be joined, through pieces of your own, to your platform or to one of your pillars. Whatever is not joined when your own turn ends falls, and its build points are lost. So after a cut you have one turn to repair it.',
      'Pillar (1 action, 3 build points plus the height): put one under the floor you stand on. Up to 3 may stand. Breaking that floor breaks the pillar.',
      'Whoever stands on a piece that falls or is broken goes home.',
      'Moving onto the other player is a duel. From a full level above you always win, otherwise 30%. The loser goes home and the turn ends.',
      'A lamp is yours while your own pieces join it to your platform. A pillar is not enough.',
      'At the end of every turn the light moves toward whoever holds more lamps, one step per lamp of lead. 15 steps is a point.',
      'Stepping onto the other platform is also a point, but you are only let on while you hold at least 2 lamps. After 60 turns the point goes to whoever has the light, then to whoever is further along.',
      'You start each point with 20 build points and get 2 a turn plus 1 per lamp, up to 30. After a point everything is cleared and whoever was scored on starts. First to 2.',
    ],
  };

  const api = { INFO, DEFAULT_RULES, EMPTY, FLOOR, RAMP, STEP, BUILD_FLOOR, RAMP_UP, RAMP_DOWN, BREAK, END, LEAP, FAR, RUN, BEAM, PILLAR, soundness, sound, beamCells, leapTo, farPiece, runTo, joins, held, marks, ACTION_NAMES, TUNE,
    typeOf, dirOf, opp, newGame, clone, copy, legal, chance, apply, distance, guess, key, standing, canWalk, joint, outHeight, inHeight, priceAt };
  if (typeof module !== 'undefined' && module.exports) module.exports = api;
  else root.BuildGame = api;
})(typeof window !== 'undefined' ? window : globalThis);
