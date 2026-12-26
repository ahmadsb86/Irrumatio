// The rules of the building game, with no drawing code. The page, the bot and every
// simulation play through this file. A variant is a copy of it with other rules.
//
// A cell holds at most one piece: nothing (void), a floor at a height, or a ramp that
// rises one level in a direction. You can walk level, up a ramp, or drop down.
// Works as a browser <script> (window.BuildGame) and in Node (require).
(function (root) {
  'use strict';
  const DEFAULT_RULES = {
    width: 11, length: 13,    // columns, and rows from one end to the other
    baseWidth: 3,            // each player's end platform: that many unbreakable floors
    actions: 4,              // per turn
    breakCost: 2,            // actions to break a piece
    maxHeight: 3,
    stock: 20,               // build points each; a piece costs 1 + its height, the breaker gets them
    wage: 2,                 // build points at the start of each of your turns
    pay: 1,                  // and this many more for each lamp you hold
    stockMax: 30,            // never more than this from those two
    lamps: [[1, 6], [9, 6], [2, 3], [8, 9], [8, 3], [2, 9]], // column, row. Yours while a chain of your own pieces joins it to your platform
    goal: 24,                // every turn that ends moves the light one step per lamp of lead; this far is a point (0: off)
    run: true,               // one action takes you along a straight line of your own pieces, to its end or a side branch
    beam: 3,                 // one action also lays a straight row of up to this many floors at your height (0: off)
    fall: false,             // true: pieces cut off from their owner's platform fall when a turn ends
    evenChance: 0.3,         // attacker's chance when less than a full level above; a full level always wins
    leap: true,              // from above you can jump over one cell onto something a level or more lower
    leapCost: 1,
    farBreak: true,          // from above you can also break a piece two cells away that is a level or more lower
    breakUp: 0,              // how far above your feet you can break
    pointsToWin: 2,
    clock: 80,               // turns without a point: it goes to whoever has the light, then whoever is further along
    brain: [6, 6],           // NOT a rule: which bot brain each side thinks with (0 the old one), for fair tests
    wipe: true,              // true: all builds vanish after a point
  };
  // Directions: 0 up the screen (blue's way), 1 right, 2 down, 3 left.
  const EMPTY = 0, FLOOR = 1, RAMP = 2; // a ramp's kind is RAMP + the direction it rises
  // An action is type * 4 + direction. END is on its own.
  const STEP = 0, BUILD_FLOOR = 1, RAMP_UP = 2, RAMP_DOWN = 3, BREAK = 4, END = 20, LEAP = 6, FAR = 7, RUN = 8, BEAM = 9;
  const ACTION_NAMES = ['step', 'floor', 'rampUp', 'rampDown', 'break', 'end', 'leap', 'break', 'run', 'beam'];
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
      base: new Int8Array(g.N).fill(-1),  // whose end platform it is
      pos: [0, 0], stock: [R.stock, R.stock], score: [0, 0],
      turn: 0, left: R.actions, turnNo: 1, clock: 0, light: 0, winner: -1,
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
    return { R: s.R, g: s.g, kind: s.kind.slice(), ht: s.ht.slice(), own: s.own.slice(), base: s.base,
      pos: s.pos.slice(), stock: s.stock.slice(), score: s.score.slice(), turn: s.turn, left: s.left,
      turnNo: s.turnNo, clock: s.clock, light: s.light, winner: s.winner, lampAt: s.lampAt, home: s.home, log: null };
  }

  function copy(to, s) { // like clone, but reuses the arrays of `to`
    to.kind.set(s.kind); to.ht.set(s.ht); to.own.set(s.own);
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
  function links(s, t) {
    const mark = linkOf[t], near = s.g.near, now = ++linkStamp;
    let n = 0;
    for (let c = 0; c < s.g.N; c++) if (s.base[c] === t) { mark[c] = now; stack[n++] = c; }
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
  const ahead = (s, t) => { const r = (s.pos[t] / s.g.W) | 0; return t ? r : s.R.length - 1 - r; };

  // ---- moves ----
  function legalAll(s, out) {
    out = out || [];
    out.length = 0;
    if (s.winner >= 0) return out;
    const R = s.R, t = s.turn, c = s.pos[t], foe = s.pos[1 - t], near = s.g.near, stock = s.stock[t];
    for (let d = 0; d < 4; d++) {
      const n = near[c * 4 + d];
      if (n < 0) continue;
      if (R.leap && s.left >= R.leapCost) {
        const to = leapTo(s, c, d);
        if (to >= 0) out.push(LEAP * 4 + d);
      }
      if (R.run && runTo(s, t, c, d) >= 0) out.push(RUN * 4 + d);
      if (R.farBreak && s.left >= R.breakCost && farPiece(s, c, d) >= 0) out.push(FAR * 4 + d);
      if (s.kind[n] !== EMPTY) {
        // Never strike upward.
        if (outHeight(s, c, d) >= inHeight(s, n, opp(d)) && (n !== foe || standing(s, c) >= standing(s, n))) out.push(d);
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

  function sendHome(s, t) { s.pos[t] = s.home[t]; }
  function passTurn(s) {
    const R = s.R;
    if (R.fall) for (const t of [0, 1]) {
      const now = links(s, t);
      for (let c = 0; c < s.g.N; c++) if (s.own[c] === t && linkOf[t][c] !== now) {
        s.stock[t] += priceAt(s.ht[c]);
        s.kind[c] = EMPTY; s.ht[c] = 0; s.own[c] = -1;
        if (s.log) s.log.push({ type: 'pieceFell' });
        for (const p of [0, 1]) if (s.pos[p] === c) { sendHome(s, p); if (s.log) s.log.push({ type: 'fall', team: p, cell: c }); }
      }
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
    s.turn = 1 - t; s.left = s.R.actions; // whoever was scored on moves first
    if (s.R.wipe) {
      for (let c = 0; c < s.g.N; c++) if (s.base[c] < 0) { s.kind[c] = EMPTY; s.ht[c] = 0; s.own[c] = -1; }
      s.stock[0] = s.stock[1] = s.R.stock;
    }
  }

  // Changes s. `won` says how a duel ends (true: the attacker wins); see chance().
  function apply(s, a, won) {
    const t = s.turn, foe = 1 - t, c = s.pos[t];
    if (a === END) { passTurn(s); return s; }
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
      s.kind[n] = EMPTY; s.ht[n] = 0; s.own[n] = -1;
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

  const TUNE_OLD = { near: 1.6, tempo: 0.4, stock: 0.02, light: 2.2, lamp: 0.5, held: 0.45, race: 9, spread: 5 };
  // Blue's chance of the next point, a rough first guess that search corrects.
  function guessOld(s) {
    const d0 = distance(s, 0), d1 = distance(s, 1), G = s.R.goal, close = d => 1 / (1 + Math.exp((d - TUNE_OLD.race) / 2.5));
    const mover = (s.turn === 0 ? 1 : -1) * s.left / s.R.actions;
    // Only a short way to the far platform counts: a bridge half way across helps both sides.
    let z = TUNE_OLD.near * (close(d0) - close(d1)) + 0.02 * (d1 - d0) + TUNE_OLD.tempo * mover + TUNE_OLD.stock * (s.stock[0] - s.stock[1]);
    if (G) {
      reachLamps(s, 0); reachLamps(s, 1);
      let lamps = 0;
      for (let i = 0; i < s.lampAt.length; i++) {
        const a = need[0][i], b = need[1][i];
        lamps += TUNE_OLD.lamp * Math.tanh((b - a) / TUNE_OLD.spread) + TUNE_OLD.held * ((a === 0 ? 1 : 0) - (b === 0 ? 1 : 0));
      }
      z += TUNE_OLD.light * s.light / (G * 1.15 - Math.abs(s.light)) + lamps * (24 / G);
    }
    return 1 / (1 + Math.exp(-z));
  }

  // ---- the planner's guess ----
  let thinker = 0;
  const brainOf = s => s.R.brain[thinker];

  // Like distance(), but it knows that a beam and a run carry you up to `beam` cells for two actions.
  const bestAt = new Float64Array(8192); // the cheapest way found to each cell and height, stamped so it needs no clearing
  let bestNow = 0;
  function put(cost, id) {
    const v = bestNow - cost;
    if (v > bestAt[id] && cost < 40) { bestAt[id] = v; buckets[cost][fill[cost]++] = id; }
  }
  function reach2(s, t) {
    const near = s.g.near, kind = s.kind, ht = s.ht, base = s.base, own = s.own, foe = 1 - t, R = s.R, brk = R.breakCost + 2;
    const leap = R.leap, leapCost = R.leapCost, up = R.breakUp, beam = R.beam, run = R.run, stock = s.stock[t];
    let top = 0; // more than one level above everything standing gains nothing
    for (let c = 0; c < s.g.N; c++) if (ht[c] > top) top = ht[c];
    top = Math.min(R.maxHeight, top + 1);
    bestNow += 64;
    fill.fill(0);
    put(0, s.pos[t] * 8 + ht[s.pos[t]]);
    for (let cost = 0; cost < 40; cost++) {
      const list = buckets[cost], v = bestNow - cost;
      for (let i = 0; i < fill[cost]; i++) {
        const x = list[i];
        if (bestAt[x] !== v) continue;
        const c = x >> 3, h = x & 7;
        if (base[c] === foe) return cost;
        const k = kind[c], real = k !== EMPTY && ht[c] === h;
        for (let d = 0; d < 4; d++) {
          const n = near[c * 4 + d];
          if (n < 0) continue;
          const o = real && k === RAMP + d ? h + 1 : h, kn = kind[n];
          if (kn === EMPTY) {
            put(cost + 2, n * 8 + o);
            if (o < top) put(cost + 2, n * 8 + o + 1);
            // The rest of a beam: same two actions, further along.
            let m = n;
            for (let j = Math.min(beam, (stock / (1 + o)) | 0); j > 1; j--) { m = near[m * 4 + d]; if (m < 0 || kind[m] !== EMPTY) break; put(cost + 2, m * 8 + o); }
          } else {
            const e = ht[n] + (kn === FLOOR || kn === RAMP + d ? 0 : 1);
            if (o >= e) {
              put(cost + 1, n * 8 + ht[n]);
              if (run && real && (own[n] === t || base[n] === t)) {
                const m = runTo(s, t, c, d);
                if (m >= 0) put(cost + 1, m * 8 + ht[m]);
              }
            } else if (base[n] < 0 && ht[n] <= o + up && ht[n] !== o) put(cost + brk, n * 8 + o);
          }
          if (leap && o > 0) {
            const m = near[n * 4 + d];
            if (m >= 0 && kind[m] !== EMPTY && (kn === EMPTY || ht[n] + (kn >= RAMP ? 1 : 0) <= o)
              && ht[m] + (kind[m] === FLOOR || kind[m] === RAMP + d ? 0 : 1) < o) put(cost + leapCost, m * 8 + ht[m]);
          }
        }
      }
    }
    return 26;
  }

  // Walks t's network from its platform once and finds what hangs on what (Tarjan's cut points).
  // Leaves: linkOf marks; net[t] = lamps held, lamps the worst single cut near the foe would cost,
  // and lamps that hang on some single piece at all (no loop round it).
  const disc = new Int32Array(1024), low = new Int32Array(1024), par = new Int32Array(1024), dirAt = new Uint8Array(1024), lampsIn = new Int32Array(1024), lossAt = new Int32Array(1024), isLamp = new Int32Array(1024);
  const net = [{ held: 0, risk: 0, frail: 0, size: 0 }, { held: 0, risk: 0, frail: 0, size: 0 }];
  function network(s, t) {
    const near = s.g.near, W = s.g.W, N = s.g.N, now = ++linkStamp, mark = linkOf[t], r = net[t], own = s.own, base = s.base;
    const f = s.pos[1 - t], fx = f % W, fy = (f / W) | 0, fh = standing(s, f);
    for (const c of s.lampAt) isLamp[c] = now;
    let clock = 1, size = 0, total = 0, risk = 0, worst = 0;
    for (let c = 0; c < N; c++) if (base[c] === t) { mark[c] = now; disc[c] = 0; }
    for (let b = 0; b < N; b++) {
      if (base[b] !== t) continue;
      for (let bd = 0; bd < 4; bd++) {
        const first = near[b * 4 + bd];
        if (first < 0 || mark[first] === now || own[first] !== t || !joins(s, b, bd)) continue;
        let sp = 0;
        mark[first] = now; disc[first] = low[first] = clock++; par[first] = -1; dirAt[first] = 0; lampsIn[first] = lossAt[first] = isLamp[first] === now ? 1 : 0; stack[sp++] = first; size++;
        // The platform itself never breaks; a second way back to it makes a loop.
        while (sp) {
          const c = stack[sp - 1];
          if (dirAt[c] < 4) {
            const d = dirAt[c]++, n = near[c * 4 + d];
            if (n < 0 || n === par[c] || (own[n] !== t && base[n] !== t) || !joins(s, c, d)) continue;
            if (mark[n] === now) { if (disc[n] < low[c] && !(base[n] === t && c === first && n === b)) low[c] = disc[n]; }
            else { mark[n] = now; disc[n] = low[n] = clock++; par[n] = c; dirAt[n] = 0; lampsIn[n] = lossAt[n] = isLamp[n] === now ? 1 : 0; stack[sp++] = n; size++; }
          } else {
            sp--;
            const p = par[c];
            if (p >= 0) {
              if (low[c] < low[p]) low[p] = low[c];
              lampsIn[p] += lampsIn[c];
              if (low[c] >= disc[p]) lossAt[p] += lampsIn[c];
            } else total += lampsIn[c];
            const loss = lossAt[c];
            if (loss) {
              if (loss > worst) worst = loss;
              const away = Math.abs(fx - c % W) + Math.abs(fy - ((c / W) | 0));
              const w = loss * (away < 3 ? 1 : away < 9 ? (9 - away) / 7 : 0) * (fh >= s.ht[c] ? 1 : 0.5);
              if (w > risk) risk = w;
            }
          }
        }
      }
    }
    r.held = total; r.risk = risk; r.frail = worst; r.size = size;
  }

  // Building work (in thirds of an action) to join each lamp to t's network, after network().
  const work = [new Float64Array(64), new Float64Array(64)];
  function lampWork(s, t) {
    const near = s.g.near, N = s.g.N, W = s.g.W, mark = linkOf[t], out = work[t], stampT = markStamp[t];
    ringN.fill(0);
    let left = 0;
    for (const c of s.lampAt) if (mark[c] !== stampT) left++;
    if (left) {
      for (let c = 0; c < N; c++) { if (mark[c] === stampT) { cost[c] = 0; ring[0][ringN[0]++] = c; } else cost[c] = 99; }
      for (let v = 0; v < 40 && left; v++) for (let i = 0; i < ringN[v]; i++) {
        const c = ring[v][i];
        if (cost[c] !== v) continue;
        if (v && isLampCell[c]) left--;
        for (let d = 0; d < 4; d++) {
          const n = near[c * 4 + d];
          if (n < 0 || s.base[n] === 1 - t) continue;
          const to = v + (s.kind[n] === EMPTY ? 2 : s.own[n] === t ? 1 : 8);
          if (to < cost[n] && to < 48 && ringN[to] < 1000) { cost[n] = to; ring[to][ringN[to]++] = n; }
        }
      }
    }
    const px = s.pos[t] % W, py = (s.pos[t] / W) | 0;
    for (let i = 0; i < s.lampAt.length; i++) {
      const c = s.lampAt[i];
      out[i] = mark[c] === stampT ? 0 : 1 + Math.min(40, cost[c]) / 3 + 0.25 * (Math.abs(px - c % W) + Math.abs(py - ((c / W) | 0)));
    }
  }
  const markStamp = [0, 0], isLampCell = new Uint8Array(1024);

  // Everything the guess looks at, each as Blue minus Red.
  const FEATURES = ['race', 'raceNow', 'dist', 'tempo', 'stock', 'light', 'lead', 'lamps', 'risk', 'frail', 'high', 'danger', 'size', 'front', 'strike'];
  const feat = new Float64Array(FEATURES.length);
  function features(s) {
    const R = s.R, G = R.goal, A = R.actions, W = s.g.W, m = s.turn, f = feat;
    const d0 = reach2(s, 0), d1 = reach2(s, 1);
    // Actions until each arrives, counted from now: the side to move has `left` in hand.
    const e0 = d0 - (m ? 0 : s.left), e1 = d1 - (m ? s.left : 0), close = d => 1 / (1 + Math.exp((d - 4) / 2));
    f[0] = close(e0) - close(e1);
    f[1] = m ? (e1 <= 0 ? -1 : 0) : (e0 <= 0 ? 1 : 0);
    f[2] = Math.tanh((d1 - d0) / 8);
    f[3] = (m ? -1 : 1) * (0.5 + 0.5 * s.left / A);
    f[4] = Math.sqrt(s.stock[0]) - Math.sqrt(s.stock[1]);
    for (let i = 0; i < s.lampAt.length; i++) isLampCell[s.lampAt[i]] = 1;
    network(s, 0); markStamp[0] = linkStamp; lampWork(s, 0);
    network(s, 1); markStamp[1] = linkStamp; lampWork(s, 1);
    for (let i = 0; i < s.lampAt.length; i++) isLampCell[s.lampAt[i]] = 0;
    f[5] = G ? s.light / (G * 1.15 - Math.abs(s.light)) : 0;
    f[6] = net[0].held - net[1].held;
    let l = 0;
    for (let i = 0; i < s.lampAt.length; i++) l += 5 / (5 + work[0][i]) - 5 / (5 + work[1][i]); // grows faster the closer a lamp is, but never flat
    f[7] = l;
    f[8] = net[1].risk - net[0].risk;
    f[9] = net[1].frail - net[0].frail;
    // Standing higher than the other, close by; and standing where the other can knock you down.
    const a = s.pos[0], b = s.pos[1], away = Math.abs(a % W - b % W) + Math.abs(((a / W) | 0) - ((b / W) | 0)), up = standing(s, a) - standing(s, b);
    const by = away < 7 ? (7 - away) / 5 : 0;
    f[10] = Math.max(-1.5, Math.min(1.5, up)) * Math.min(1, by);
    const out0 = s.base[a] >= 0 ? 0 : ahead(s, 0) / s.g.L, out1 = s.base[b] >= 0 ? 0 : ahead(s, 1) / s.g.L;
    f[11] = away < 6 ? (up > -0.5 ? out1 : 0) - (up < 0.5 ? out0 : 0) : 0;
    f[12] = Math.tanh(net[0].size / 20) - Math.tanh(net[1].size / 20);
    f[13] = (ahead(s, 0) - ahead(s, 1)) / s.g.L;
    // The side to move can break the tile under the other right now: worth what the other has to walk again.
    f[14] = 0;
    if (away < 3 && s.left >= R.breakCost) {
      const c = s.pos[m], v = s.pos[1 - m];
      let hit = false;
      if (s.base[v] < 0) for (let d = 0; d < 4 && !hit; d++) hit = s.g.near[c * 4 + d] === v ? s.ht[v] <= standing(s, c) + R.breakUp : R.farBreak && farPiece(s, c, d) === v;
      if (hit) f[14] = (m ? -1 : 1) * (0.3 + (m ? out0 : out1));
    }
    return f;
  }
  // Fitted to who really won 211 points in recorded games (fit.js), pulled toward common sense.
  const TUNE = { race: 0.85, raceNow: 1.5, dist: 0.25, tempo: 0, stock: 0.03, light: 2, lead: 0.28, lamps: 0.5, risk: 0.24, frail: 0.2, high: 0.05, danger: 0.55, size: -0.3, front: 0.15, strike: 0.5 };
  const HAND = { race: 1.6, raceNow: 2, dist: 0.3, tempo: 0.35, stock: 0.15, light: 2.2, lead: 0.4, lamps: 1, risk: 0.2, frail: 0.05, high: 0.2, danger: 0.3, size: 0.2, front: 0, strike: 0 };
  const REFIT = { race: 0.65, raceNow: 1.3, dist: 0.3, tempo: -0.1, stock: 0.05, light: 1.75, lead: 0.37, lamps: 0.25, risk: 0.2, frail: 0.28, high: 0, danger: 0.73, size: -0.55, front: 0.1, strike: 0.3 };
  // Third fit, from games between the strong bots only (133 points).
  const THIRD = { race: 1, raceNow: 1.7, dist: 0.7, tempo: -0.2, stock: 0.3, light: 1.3, lead: 0.2, lamps: 0.2, risk: 0.1, frail: 0.15, high: 0.4, danger: 0.7, size: -0.55, front: 0.7, strike: 0.8 };
  // The second fit with sense: never paid for hoarding points or for having built little (that made both sides wait forever).
  const SENSE = { race: 0.8, raceNow: 1.5, dist: 0.5, tempo: -0.1, stock: 0.04, light: 1.9, lead: 0.35, lamps: 0.6, risk: 0.2, frail: 0.25, high: 0.2, danger: 0.7, size: 0, front: 0.3, strike: 0.5 };
  // Brains: 1 the planner, 2 first hand-set weights, 3 the planner without legal()'s pruning, 4 a second fit, 5 a third (it stalls), 6 the second with sense.
  const weightsOf = [null, TUNE, HAND, TUNE, REFIT, THIRD, SENSE].map(w => w && FEATURES.map(k => w[k]));
  // Blue's chance of the next point, a first guess that search corrects.
  function guess(s) {
    if (!brainOf(s)) return guessOld(s);
    const f = features(s), weights = weightsOf[brainOf(s)];
    let z = 0;
    for (let i = 0; i < f.length; i++) z += weights[i] * f[i];
    return 1 / (1 + Math.exp(-z));
  }

  // Leaves out actions that almost never help, so the search spends its time on real plans:
  // ramps that lead off the board, and tearing down your own piece with nobody near who could use it.
  function legal(s, out) {
    out = legalAll(s, out);
    if (![1, 4, 5, 6].includes(s.R.brain[thinker])) return out;
    const t = s.turn, c = s.pos[t], f = s.pos[1 - t], near = s.g.near, W = s.g.W;
    let k = 0;
    for (let i = 0; i < out.length; i++) {
      const a = out[i], type = a >> 2, d = a & 3, n = near[c * 4 + d];
      if ((type === RAMP_UP || type === RAMP_DOWN) && near[n * 4 + d] < 0) continue;
      if (type === BREAK && s.own[n] === t && n !== f && Math.abs(f % W - n % W) + Math.abs(((f / W) | 0) - ((n / W) | 0)) > 4) continue;
      out[k++] = a;
    }
    out.length = k;
    return out;
  }

  // A number that is the same only for the same position (used to merge move orders).
  function key(s) {
    if (s.log) thinker = s.turn; // only the real game has a log: whoever thinks now
    let a = 0x9e3779b9 ^ s.turnNo ^ (s.left << 16) ^ (s.turn << 20), b = 0x85ebca6b ^ s.left ^ (s.turn << 8);
    const N = s.g.N;
    for (let c = 0; c < N; c++) {
      const v = s.kind[c] ? s.kind[c] * 16 + s.ht[c] * 2 + (s.own[c] === 1 ? 1 : 0) + 1 : 0;
      a = Math.imul(a ^ v, 0x01000193); a ^= a >>> 15;
      b = Math.imul(b + v + c, 0x5bd1e995); b ^= b >>> 13;
    }
    for (const v of [s.pos[0], s.pos[1], s.stock[0], s.stock[1], s.score[0] * 16 + s.score[1], s.clock, s.light]) {
      a = Math.imul(a ^ v, 0x01000193); a ^= a >>> 15;
      b = Math.imul(b + v, 0x5bd1e995); b ^= b >>> 13;
    }
    return (a >>> 0) * 2097152 + (b >>> 11);
  }

  // The lamps, in the colour of whoever holds them.
  function marks(s) {
    const blue = links(s, 0), red = links(s, 1);
    return s.lampAt.map(c => ({ cell: c, kind: 'lamp', team: linkOf[0][c] === blue ? 0 : linkOf[1][c] === red ? 1 : -1 }));
  }

  const INFO = {
    name: 'Planner',
    tagline: 'Light the lamps with what you build, or slip past while they do.',
    goal: s => `Light: ${s.light ? `${Math.abs(s.light)} of ${s.R.goal} toward ${s.light > 0 ? 'Blue' : 'Red'}` : 'even'}. Lamps ${held(s, 0)} – ${held(s, 1)}.`,
    rules: [
      'Two ways to score. Step onto the far platform, or win the light. First to 2. After a point every build vanishes, both go home, and whoever was scored on moves first.',
      'The diamonds are lamps. You hold a lamp while a chain of your own pieces joins its tile to your platform. Cut the chain and the lamp goes out.',
      'Every time a turn ends, the light moves one step toward whoever holds more lamps, for each lamp they are ahead. 24 steps to one side is a point.',
      'You have 4 actions a turn. Moving, building and leaping cost 1, breaking costs 2.',
      'Run: 1 action takes you along a straight line of your own pieces, to its end or to the first side branch.',
      'Build a floor or a ramp on an empty tile next to you, joined to the tile you stand on. It costs 1 build point plus its height (0 to 3). One piece per tile.',
      'Beam: 1 action lays up to 3 floors in a straight line at your height. You pay for each floor.',
      'You start with 20 build points and get 2 more each turn, plus 1 for each lamp you hold, up to 30.',
      'Walk level, go up a ramp, or drop down any distance. You can use the other side\'s pieces too.',
      'Leap: from above, jump in a straight line over one tile onto something at least a level lower.',
      'Break a neighbouring piece that is not higher than your feet, or, two tiles away in a straight line, one at least a level lower. You get its build points. Anyone standing on it goes home.',
      'Stepping or leaping onto the other player is a strike. From a full level above it always wins, otherwise 30%, and never from below. The loser goes home and the turn ends.',
      'After 80 turns without a point, it goes to whoever the light leans toward, and if it is even, to whoever is further along.',
    ],
  };

  const inner = { INFO, DEFAULT_RULES, EMPTY, FLOOR, RAMP, STEP, BUILD_FLOOR, RAMP_UP, RAMP_DOWN, BREAK, END, LEAP, FAR, RUN, BEAM, beamCells, leapTo, farPiece, runTo, joins, held, marks, ACTION_NAMES, TUNE, features, FEATURES, legalAll, guessOld, reach2,
    typeOf, dirOf, opp, newGame, clone, copy, legal, chance, apply, distance, guess, key, standing, canWalk, joint, outHeight, inHeight, priceAt };

  const SEARCH = { core: (() => { const module = { exports: {} }; (function () {
// The computer player: Monte Carlo tree search over single actions (step, build,
// break, end turn). It knows no strategy, only the rules and a rough guess of who is
// closer. Duels are real chance events. The same position reached by different move
// orders is shared, so effort goes into genuinely different plans.
// Works with any engine that has the functions of core/engine.js.
(function (root) {
  'use strict';
  const DEFAULTS = {
    explore: 0.25,  // how much to favour rarely tried moves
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
    const node = first => ({ first, n: 0, w: 0, kids: null });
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
    const worth = x => 0.5 + keep * ((x.n ? (x.w + o.trust * x.first) / (x.n + o.trust) : x.first) - 0.5);
    function refresh(k) {
      k.q = !k.lose ? worth(k.win) : !k.win ? worth(k.lose) : k.p * worth(k.win) + (1 - k.p) * worth(k.lose);
    }
    function visit(x, s, depth) {
      let v;
      if (x.over) v = x.first;
      else if (x.n === 0 && depth > 0) v = x.first;
      else {
        if (!x.kids) expand(x, s);
        const kid = choose(x, s);
        // Look at both duel results in proportion to their odds instead of rolling dice.
        const won = !!kid.win && (!kid.lose || kid.win.n * (1 - kid.p) <= kid.lose.n * kid.p);
        G.apply(s, kid.a, won);
        v = visit(won ? kid.win : kid.lose, s, depth + 1);
        refresh(kid);
        kid.n++;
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

})(); return module.exports; })(), mine: (() => { const module = { exports: {} }; (function () {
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

})(); return module.exports; })() };
  const games = new WeakMap();
  let real = null, move = -1, unique = 1;
  function decide(s) {
    let g = games.get(s.R);
    if (!g) { const rnd = SEARCH.core.seeded((s.R.seed || 1) * 104729 + 7); games.set(s.R, g = s.R.bots.map(b => ({ v: b.v, bot: SEARCH[b.s || 'core'].makeBot(inner, Object.assign({}, s.R, { bots: null }), Object.assign({ opening: 6, jitter: 0.25 }, b.o), rnd) }))); }
    const t = g[s.turn], c = inner.clone(s), th = t.bot.think(c);
    th.upTo(t.v); move = th.best().a; real = String(inner.key(s));
  }
  const api = Object.assign({}, inner, { inner,
    key: s => { if (!s.R.bots) return inner.key(s); if (s.log) decide(s); return unique++; },
    legal: (s, out) => (s.R.bots && real === String(inner.key(s)) ? [move] : inner.legal(s, out)),
    guess: s => (s.R.bots ? 0.5 : inner.guess(s)) });
  if (typeof module !== 'undefined' && module.exports) module.exports = api;
  else root.BuildGame = api;
})(typeof window !== 'undefined' ? window : globalThis);
