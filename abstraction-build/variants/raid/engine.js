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
    pace: 5,                // every this many turns without a point, both sides get one more action a turn (0: never)
    breakCost: 2,            // actions to break a piece
    maxHeight: 3,
    stock: 20,               // build points each; a piece costs 1 + its height, the breaker gets them
    wage: 2,                 // build points at the start of each of your turns
    stockMax: 30,            // never more than this from the wage
    // Red's flags, column and row; Blue's are the same, reflected (or turned half way round). Each is an unbreakable tile at height 0.
    flags: [[1, 3], [8, 2], [9, 5]],
    mirror: false,           // true: both sides' near flags stand on the same wing
    flagsToWin: 2,           // bring home this many different flags of the other side for a point
    carrierRun: 3,           // the most tiles a carrier covers in one run (0: can't run)
    carrierLeaps: false,
    flagWeight: 1,           // a carrier fights as if this many levels lower
    run: true,               // one action takes you along a straight line of your own pieces, to its end or a side branch
    beam: 3,                 // one action also lays a straight row of up to this many floors at your height (0: off)
    evenChance: 0.3,         // attacker's chance when less than a full level above; a full level always wins
    leap: true,              // from above you can jump over one cell onto something a level or more lower
    leapCost: 1,
    farBreak: true,          // from above you can also break a piece two cells away that is a level or more lower
    breakUp: 0,              // how far above your feet you can break
    pointsToWin: 2,
    clock: 60,               // turns without a point: it goes to whoever brought home more flags, on a tie to whoever took one last, else to nobody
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
      turn: 0, left: R.actions, turnNo: 1, clock: 0, winner: -1,
      touch: 0,      // 1 + who took a flag last this point, or 0
      got: [0, 0],   // got[t]: bits of the other side's flags t has brought home this point
      held: [0, 0],  // held[t]: 1 + the flag t is carrying, or 0
      flagAt: [R.flags.map(([x, y]) => (R.length - 1 - y) * R.width + (R.mirror ? x : R.width - 1 - x)), R.flags.map(([x, y]) => y * R.width + x)], // [whose][which]
      home: [0, 0], log: null, // log: an array to receive events, or null
    };
    const from = (R.width - R.baseWidth) >> 1, mid = R.width >> 1;
    for (let i = 0; i < R.baseWidth; i++) for (const t of [0, 1]) {
      const c = (t ? 0 : R.length - 1) * R.width + from + i;
      s.kind[c] = FLOOR; s.base[c] = t;
    }
    for (const f of s.flagAt) for (const c of f) { s.kind[c] = FLOOR; s.base[c] = 2; } // nobody's, and unbreakable
    s.home = [(R.length - 1) * R.width + mid, mid];
    s.pos = s.home.slice();
    return s;
  }
  function clone(s) {
    return { R: s.R, g: s.g, kind: s.kind.slice(), ht: s.ht.slice(), own: s.own.slice(), base: s.base,
      pos: s.pos.slice(), stock: s.stock.slice(), score: s.score.slice(), turn: s.turn, left: s.left,
      turnNo: s.turnNo, clock: s.clock, winner: s.winner, touch: s.touch, got: s.got.slice(), held: s.held.slice(), flagAt: s.flagAt, home: s.home, log: null };
  }

  function copy(to, s) { // like clone, but reuses the arrays of `to`
    to.kind.set(s.kind); to.ht.set(s.ht); to.own.set(s.own);
    to.pos[0] = s.pos[0]; to.pos[1] = s.pos[1]; to.stock[0] = s.stock[0]; to.stock[1] = s.stock[1];
    to.score[0] = s.score[0]; to.score[1] = s.score[1];
    to.turn = s.turn; to.left = s.left; to.turnNo = s.turnNo; to.clock = s.clock; to.touch = s.touch; to.got[0] = s.got[0]; to.got[1] = s.got[1]; to.held[0] = s.held[0]; to.held[1] = s.held[1]; to.winner = s.winner;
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
    const near = s.g.near, foe = s.pos[1 - t], most = s.held[t] ? s.R.carrierRun : 99, mine = n => n >= 0 && (s.own[n] === t || s.base[n] === t);
    let x = c, cells = 0;
    while (cells < most) {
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
  // How many levels above the other player t fights, from cell c against cell n.
  const edge = (s, t, c, n) => standing(s, c) - standing(s, n) + s.R.flagWeight * ((s.held[1 - t] ? 1 : 0) - (s.held[t] ? 1 : 0));
  // May t go from c onto n? Not onto the other side's platform, and never strike upward.
  const open = (s, t, c, n) => s.base[n] !== 1 - t && (n !== s.pos[1 - t] || edge(s, t, c, n) >= 0);

  // ---- moves ----
  function legal(s, out) {
    out = out || [];
    out.length = 0;
    if (s.winner >= 0) return out;
    const R = s.R, t = s.turn, c = s.pos[t], near = s.g.near, stock = s.stock[t];
    for (let d = 0; d < 4; d++) {
      const n = near[c * 4 + d];
      if (n < 0) continue;
      if (R.leap && s.left >= R.leapCost && (R.carrierLeaps || !s.held[t])) {
        const to = leapTo(s, c, d);
        if (to >= 0 && open(s, t, c, to)) out.push(LEAP * 4 + d);
      }
      if (R.run && runTo(s, t, c, d) >= 0) out.push(RUN * 4 + d);
      if (R.farBreak && s.left >= R.breakCost && farPiece(s, c, d) >= 0) out.push(FAR * 4 + d);
      if (s.kind[n] !== EMPTY) {
        if (outHeight(s, c, d) >= inHeight(s, n, opp(d)) && open(s, t, c, n)) out.push(d);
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
    return edge(s, t, c, n) >= 1 ? 1 : s.R.evenChance;
  }

  // To its starting tile, or beside it if the other player is there. A carried flag flies back to its place.
  function sendHome(s, t) {
    if (s.held[t]) { s.held[t] = 0; if (s.log) s.log.push({ type: 'flagLost', team: t }); }
    s.pos[t] = s.home[t];
  }
  // t has just arrived on its tile: take a flag, or bring one in. True if that ended the point.
  function arrive(s, t) {
    const n = s.pos[t], i = s.base[n] === 2 ? s.flagAt[1 - t].indexOf(n) : -1;
    if (!s.held[t] && i >= 0 && !(s.got[t] >> i & 1)) { s.held[t] = i + 1; s.touch = t + 1; if (s.log) s.log.push({ type: 'steal', team: t }); }
    if (s.held[t] && s.base[n] === t) {
      s.got[t] |= 1 << (s.held[t] - 1); s.held[t] = 0;
      if (s.log) s.log.push({ type: 'home', team: t });
      if (bits(s.got[t]) >= s.R.flagsToWin) { givePoint(s, t, 'flags ' + ['', '', '', 'left+deep', '', 'left+near', 'deep+near', 'all'][s.got[t]]); return true; }
    }
    return false;
  }
  const bits = x => (x & 1) + (x >> 1 & 1) + (x >> 2 & 1) + (x >> 3 & 1);
  const pace = s => s.R.actions + (s.R.pace ? (s.clock / s.R.pace) | 0 : 0); // actions in a turn, now
  function passTurn(s) {
    const R = s.R;
    s.turn = 1 - s.turn; s.turnNo++; s.clock++; s.left = pace(s);
    const t = s.turn;
    if (s.stock[t] < R.stockMax) s.stock[t] = Math.min(R.stockMax, s.stock[t] + R.wage);
    if (R.clock && s.clock >= R.clock) {
      const lead = bits(s.got[0]) - bits(s.got[1]) || (s.touch === 1 ? 1 : s.touch === 2 ? -1 : 0);
      if (s.log) s.log.push({ type: 'clock' });
      if (lead) givePoint(s, lead > 0 ? 0 : 1, 'clock');
      else { s.touch = s.held[0] = s.held[1] = s.got[0] = s.got[1] = 0; sendHome(s, 0); sendHome(s, 1); s.clock = 0; }
    }
  }
  function givePoint(s, t, how) {
    s.score[t]++;
    if (s.log) s.log.push({ type: 'point', team: t, how });
    if (s.score[t] >= s.R.pointsToWin) { s.winner = t; return; }
    s.touch = s.held[0] = s.held[1] = s.got[0] = s.got[1] = 0;
    sendHome(s, 0); sendHome(s, 1);
    s.clock = 0;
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
    if (type === RUN) { s.left--; s.pos[t] = n; if (arrive(s, t)) return s; }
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
        if (!arrive(s, t)) passTurn(s);
        return s;
      }
      s.pos[t] = n;
      if (arrive(s, t)) return s;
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
  // Costs are in thirds of an action, because a beam lays three tiles and a run crosses many.
  const TOP = 400, buckets = Array.from({ length: 160 }, () => new Int32Array(TOP)), fill = new Int32Array(160);
  const seen = new Int32Array(4096), going = [new Int32Array(1024), new Int32Array(1024)], coming = [new Int32Array(1024), new Int32Array(1024)];
  let stamp = 0;
  function put(cost, x) { if (cost < 160 && seen[x] !== stamp && fill[cost] < TOP) buckets[cost][fill[cost]++] = x; }
  const want = new Int32Array(1024); // the cells whose cost is needed; a search stops once it has them all
  function wish(s) {
    let n = 0;
    const add = c => { if (want[c] !== stamp) { want[c] = stamp; n++; } };
    for (const side of s.flagAt) for (const c of side) add(c);
    add(s.pos[0]); add(s.pos[1]);
    return n;
  }
  // going[t][cell]: the cost for t to get there from where it stands, building and climbing on the way.
  function goOut(s, t) {
    const near = s.g.near, kind = s.kind, ht = s.ht, out = going[t], top = s.R.maxHeight, N = s.g.N;
    stamp++; fill.fill(0);
    let left = wish(s);
    for (let c = 0; c < N; c++) out[c] = 160;
    put(0, s.pos[t] * 4 + ht[s.pos[t]]);
    for (let cost = 0; cost < 150; cost++) for (let i = 0; i < fill[cost]; i++) {
      const x = buckets[cost][i];
      if (seen[x] === stamp) continue;
      seen[x] = stamp;
      const c = x >> 2, h = x & 3, k = kind[c], real = k !== EMPTY;
      if (out[c] === 160) { out[c] = cost; if (want[c] === stamp && !--left) return; }
      for (let d = 0; d < 4; d++) {
        const n = near[c * 4 + d];
        if (n < 0 || s.base[n] === 1 - t) continue;
        const o = k === RAMP + d ? h + 1 : h, kn = kind[n];
        if (real && o > 0) { // a leap
          const m = near[n * 4 + d];
          if (m >= 0 && s.base[m] !== 1 - t && kind[m] !== EMPTY && (kn === EMPTY || ht[n] + (kn >= RAMP ? 1 : 0) <= o)
            && ht[m] + (kind[m] === FLOOR || kind[m] === RAMP + d ? 0 : 1) < o) put(cost + 3, m * 4 + ht[m]);
        }
        if (kn !== EMPTY) {
          if (o >= ht[n] + (kn === FLOOR || kn === RAMP + d ? 0 : 1)) put(cost + (s.own[n] === t ? 2 : 3), n * 4 + ht[n]);
        } else {
          put(cost + 3, n * 4 + o);
          if (o < top) put(cost + 6, n * 4 + o + 1);
        }
      }
    }
  }
  // coming[t][cell]: the cost for t to carry a flag from there to its own platform.
  function comeHome(s, t) {
    const near = s.g.near, kind = s.kind, ht = s.ht, out = coming[t], top = s.R.maxHeight, N = s.g.N, own = s.R.carrierRun > 1 ? 2 : 3;
    stamp++; fill.fill(0);
    let left = wish(s);
    for (let c = 0; c < N; c++) { out[c] = 160; if (s.base[c] === t) put(0, c * 4); }
    for (let cost = 0; cost < 150; cost++) for (let i = 0; i < fill[cost]; i++) {
      const x = buckets[cost][i];
      if (seen[x] === stamp) continue;
      seen[x] = stamp;
      const c = x >> 2, h = x & 3, k = kind[c];
      if (out[c] === 160) { out[c] = cost; if (want[c] === stamp && !--left) return; }
      for (let d = 0; d < 4; d++) {
        const n = near[c * 4 + d];
        if (n < 0 || s.base[n] === 1 - t) continue;
        const e = k === EMPTY || k === FLOOR || k === RAMP + opp(d) ? h : h + 1; // the height you need to come in from n
        if (kind[n] !== EMPTY) { if (outHeight(s, n, opp(d)) >= e) put(cost + (s.own[n] === t ? own : 3), n * 4 + ht[n]); }
        else {
          if (e <= top) put(cost + 4, n * 4 + e);
          if (e > 0) put(cost + 6, n * 4 + e - 1);
        }
      }
    }
  }
  // What is left of t's plan for this point, in actions: every flag it still needs, out and back.
  // Danger, in actions: the other side can reach cell c before a carrier gets home from it.
  const danger = (s, t, c) => TUNE.threat / (1 + Math.exp((going[1 - t][c] - (coming[t][c] - (s.turn === t && s.held[t] ? s.left : pace(s) * 0.5) * 4) * 0.7 - 1) / 5));
  function plan(s, t) {
    const at = s.flagAt[1 - t], out = going[t], back = coming[t], p = s.pos[t], F = at.length;
    let need = s.R.flagsToWin - bits(s.got[t]), sure = 0, taken = s.got[t];
    if (s.held[t]) {
      sure = back[p] + 3 * danger(s, t, p); need--; taken |= 1 << (s.held[t] - 1);
      if (!need) return sure / 3;
    }
    let best = 999, all = 0, n = 0;
    for (let i = 0; i < F; i++) if (!(taken >> i & 1)) {
      let v = (s.held[t] ? 0.6 * back[at[i]] + 3 : out[at[i]]) + back[at[i]] + 3 * danger(s, t, at[i]);
      if (need > 1) {
        let next = 999;
        for (let j = 0; j < F; j++) if (j !== i && !(taken >> j & 1)) next = Math.min(next, 1.6 * back[at[j]] + 3 + 3 * danger(s, t, at[j]));
        v += next;
      }
      if (v < best) best = v;
      all += back[at[i]]; n++; // roads toward the other flags are worth a little too
    }
    return (sure + best + TUNE.wide * all / n) / 3;
  }
  function distance(s, t) { goOut(s, t); goOut(s, 1 - t); comeHome(s, t); return plan(s, t); }

  const TUNE = { ahead: 0.25, tempo: 0.5, stock: 0.01, wide: 0.3, threat: 6 };
  // Blue's chance of the next point, a rough first guess that search corrects.
  function guess(s) {
    goOut(s, 0); goOut(s, 1); comeHome(s, 0); comeHome(s, 1);
    const mover = (s.turn === 0 ? 1 : -1) * s.left / pace(s);
    let z = TUNE.ahead * (plan(s, 1) - plan(s, 0));
    z = z / (1 + Math.abs(z) / 10) + TUNE.tempo * mover + TUNE.stock * (s.stock[0] - s.stock[1]);
    if (s.R.clock) { const c = s.clock / s.R.clock; z += 3 * c * c * c * (bits(s.got[0]) - bits(s.got[1]) || (s.touch === 1 ? 1 : s.touch === 2 ? -1 : 0)); }
    return 1 / (1 + Math.exp(-z));
  }

  // A number that is the same only for the same position (used to merge move orders).
  function key(s) {
    let a = 0x9e3779b9 ^ s.turnNo ^ (s.left << 16) ^ (s.turn << 20), b = 0x85ebca6b ^ s.left ^ (s.turn << 8);
    const N = s.g.N;
    for (let c = 0; c < N; c++) {
      const v = s.kind[c] ? s.kind[c] * 16 + s.ht[c] * 2 + (s.own[c] === 1 ? 1 : 0) + 1 : 0;
      a = Math.imul(a ^ v, 0x01000193); a ^= a >>> 15;
      b = Math.imul(b + v + c, 0x5bd1e995); b ^= b >>> 13;
    }
    for (const v of [s.pos[0], s.pos[1], s.stock[0], s.stock[1], s.score[0] * 16 + s.score[1], s.clock, s.got[0] + s.got[1] * 16 + s.held[0] * 256 + s.held[1] * 4096 + s.touch * 65536]) {
      a = Math.imul(a ^ v, 0x01000193); a ^= a >>> 15;
      b = Math.imul(b + v, 0x5bd1e995); b ^= b >>> 13;
    }
    return (a >>> 0) * 2097152 + (b >>> 11);
  }

  // Flags still to be taken stand in their owner's colour; a carried one moves with its carrier.
  function marks(s) {
    const out = [];
    for (const t of [0, 1]) s.flagAt[t].forEach((c, i) => {
      if (!(s.got[1 - t] >> i & 1)) out.push({ cell: s.held[1 - t] === i + 1 ? s.pos[1 - t] : c, kind: 'flag', team: t });
    });
    return out;
  }

  const INFO = {
    name: 'Raid',
    tagline: 'Three flags each, far apart. Build roads out and bring two of theirs home.',
    goal: s => `Flags home: Blue ${bits(s.got[0])}, Red ${bits(s.got[1])}, of ${s.R.flagsToWin}.` + (s.held[s.turn] ? ' You carry a flag: get back to your platform.' : ''),
    rules: [
      'Each side has three flags, far apart. Bring two different ones of the other side home to your platform for a point. First to 2 points. All builds vanish after a point.',
      'You have 4 actions a turn. Every 5 turns without a point, both sides get one more action a turn. You get 2 build points a turn, up to 30.',
      'Build a floor or a ramp on an empty tile next to you, joined to the tile you stand on (1 action). It costs 1 build point plus its height. A beam lays up to 3 floors in a line for 1 action.',
      'Walk level, go up a ramp, or drop down: 1 action a tile. A run takes you along a straight line of your own pieces for 1 action, to its end or to a side branch. Nobody can enter the other side\'s platform.',
      'Step onto a flag to take it. A carrier runs at most 3 tiles at a time, can\'t leap, and fights as if one level lower.',
      'Break a neighbouring piece no higher than your feet (2 actions). From above you can also break one two tiles away that is at least a level lower. You get its build points, and whoever stood on it goes home.',
      'Leap (1 action): from above, jump in a straight line over one tile onto something at least a level lower, but not over a player.',
      'Step or leap onto the other player to fight. A full level above always wins, otherwise 30%, and you can\'t attack upward. So a carrier on your own level always loses. The loser goes home, and a lost flag goes back to its place.',
      'The flags stand on tiles that can\'t be broken. You can stand on your own flags to guard them.',
      'After 60 turns, the point goes to whoever brought home more flags, or if that is even, to whoever took a flag last.',
    ],
  };

  const api = { INFO, DEFAULT_RULES, EMPTY, FLOOR, RAMP, STEP, BUILD_FLOOR, RAMP_UP, RAMP_DOWN, BREAK, END, LEAP, FAR, RUN, BEAM, beamCells, leapTo, farPiece, runTo, joins, marks, plan, ACTION_NAMES, TUNE,
    typeOf, dirOf, opp, newGame, clone, copy, legal, chance, apply, distance, guess, key, standing, canWalk, joint, outHeight, inHeight, priceAt };
  if (typeof module !== 'undefined' && module.exports) module.exports = api;
  else root.BuildGame = api;
})(typeof window !== 'undefined' ? window : globalThis);
