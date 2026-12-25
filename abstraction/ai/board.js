// The rules again, but arranged for speed: the bot looks at hundreds of thousands of
// positions a second. Everything that depends only on the pieces (ground, links,
// distances) is worked out once per arrangement, by engine.js, and remembered.
// tests/bot.test.js checks that this file and engine.js always agree.
(function (root) {
  'use strict';
  const G = typeof module !== 'undefined' && module.exports ? require('../engine.js') : root.Grid;
  const TEAMS = G.TEAMS, FAR = 60;
  const END = 0, SCORE = 1, DUEL = 2; // how a turn can finish

  // Every arrangement of pieces the bot meets, for one set of rules.
  function makeBoard(rules) {
    const n = rules.size, tiles = n * n;
    const tileOf = p => p.row * n + p.col;
    const home = TEAMS.map(t => tileOf(G.spawnTile(rules, t)));
    const goal = TEAMS.map(t => G.goalRow(rules, t));
    const isGoal = TEAMS.map((_, t) => Uint8Array.from({ length: tiles }, (_, i) => (Math.floor(i / n) === goal[t] ? 1 : 0)));
    const near = Array.from({ length: tiles }, (_, i) => Object.keys(G.DIRS).map(dir => {
      const r = Math.floor(i / n) + G.DIRS[dir][0], c = i % n + G.DIRS[dir][1];
      return r < 0 || c < 0 || r >= n || c >= n ? null : { to: r * n + c, action: { type: 'step', dir } };
    }).filter(Boolean));
    let known = new Map(), looks = new Map(), nextId = 1;

    // Ages only matter by their order, so equal orders share one arrangement.
    function rankAges(pieces) {
      const ages = [...new Set(pieces.flatMap(p => (p.slide ? [p.stamp, p.slide.stamp] : [p.stamp])))].sort((a, b) => a - b);
      for (const p of pieces) {
        p.stamp = ages.indexOf(p.stamp);
        if (p.slide) p.slide = { partner: p.slide.partner, stamp: ages.indexOf(p.slide.stamp) };
      }
      return ages.length;
    }

    function layoutOf(source) {
      const pieces = source.map(p => Object.assign({}, p)), top = rankAges(pieces);
      const key = pieces.map(p => [tileOf(p), p.heldBy ? 1 : 0, p.stamp, p.slide ? p.slide.partner + '/' + p.slide.stamp : ''].join()).join(';');
      let l = known.get(key);
      if (!l) known.set(key, l = build(pieces, top));
      return l;
    }

    function build(pieces, top) {
      const s = { rules, pieces, moveCounter: top };
      const look = G.positionKey(Object.assign({ turn: 'blue', players: { blue: {}, red: {} } }, s)).split('|')[2];
      if (!looks.has(look)) looks.set(look, looks.size + 1);
      const l = { id: nextId++, look: looks.get(look), s, at: new Int8Array(tiles).fill(-1),
        load: TEAMS.map(t => pieces.findIndex(p => p.heldBy === t)), next: new Map(),
        cost: [], links: [], dist: [], odds: [] };
      pieces.forEach((p, i) => { if (!p.heldBy) l.at[tileOf(p)] = i; });
      const live = G.resolveLinks(s).live;
      TEAMS.forEach((team, t) => {
        l.cost[t] = new Uint8Array(tiles);
        for (let i = 0; i < tiles; i++) l.cost[t][i] = Math.min(FAR, G.stepCost(s, team, Math.floor(i / n), i % n));
        const links = l.links[t] = new Map();
        const add = (a, b) => links.set(tileOf(a), (links.get(tileOf(a)) || []).concat({ to: tileOf(b), action: { type: 'hop', to: b.id } }));
        for (const x of live) if (x.team === team) { add(x.a, x.b); add(x.b, x.a); }
        l.dist[t] = distances(l.cost[t], links, t);
      });
      return l;
    }

    // Moves needed from every tile to the scoring row, worked out backwards from it.
    function distances(cost, links, t) {
      const d = new Uint8Array(tiles).fill(FAR), layers = [[]];
      for (let i = 0; i < tiles; i++) if (isGoal[t][i]) { d[i] = 0; layers[0].push(i); }
      for (let k = 0; k < layers.length && k < FAR; k++) {
        for (const i of layers[k] || []) {
          if (d[i] !== k) continue;
          const reach = (j, price) => { if (k + price < d[j]) { d[j] = k + price; (layers[k + price] = layers[k + price] || []).push(j); } };
          for (const e of near[i]) reach(e.to, cost[i]);
          const hops = links.get(i);
          if (hops) for (const e of hops) reach(e.to, 1);
        }
      }
      return d;
    }

    function pickup(l, t, tile) {
      const i = l.at[tile];
      if (l.load[t] >= 0 || i < 0 || l.s.pieces[i].team !== TEAMS[t]) return null;
      const key = -1 - tile;
      let to = l.next.get(key);
      if (!to) {
        const pieces = l.s.pieces.slice();
        pieces[i] = Object.assign({}, pieces[i], { heldBy: TEAMS[t] });
        l.next.set(key, to = layoutOf(pieces));
      }
      return to;
    }
    // Returns { layout, price } or null. Putting a piece back where it was is free.
    function place(l, t, tile) {
      if (l.load[t] < 0 || l.at[tile] >= 0) return null;
      const key = t * tiles + tile;
      let to = l.next.get(key);
      if (to === undefined) {
        const piece = l.s.pieces[l.load[t]], r = Math.floor(tile / n), c = tile % n;
        if (!G.canPlaceAt(l.s, piece, r, c)) to = null;
        else {
          const s = { rules, pieces: l.s.pieces.slice(), moveCounter: l.s.moveCounter };
          const moved = s.pieces[l.load[t]] = Object.assign({}, piece);
          G.putDown(s, moved, r, c);
          to = { layout: layoutOf(s.pieces), price: tileOf(piece) === tile ? 0 : 1 };
        }
        l.next.set(key, to);
      }
      return to;
    }
    function odds(l, t, tile) {
      if (!rules.groundEdge) return rules.duelChance;
      return G.duelOdds(l.s, TEAMS[t], Math.floor(tile / n), tile % n);
    }

    // Every different way the player can finish this turn. Positions are visited from
    // most moves left to fewest, so the first visit to each is the best one.
    function turns(l, t, from, foe, moves) {
      const out = [], seen = new Set(), layers = Array.from({ length: moves + 1 }, () => []);
      layers[moves].push({ tile: from, l, prev: null, action: null });
      for (let left = moves; left >= 0; left--) {
        const layer = layers[left];
        for (let q = 0; q < layer.length; q++) {
          const x = layer[q], key = x.l.id * tiles + x.tile;
          if (seen.has(key)) continue;
          seen.add(key);
          out.push({ kind: END, tile: x.tile, l: x.l, via: x, p: 1 });
          const lifted = pickup(x.l, t, x.tile);
          if (lifted) layer.push({ tile: x.tile, l: lifted, prev: x, action: { type: 'pickup' } });
          const put = place(x.l, t, x.tile);
          if (put && put.price <= left) layers[left - put.price].push({ tile: x.tile, l: put.layout, prev: x, action: { type: 'place' } });
          if (left === 0) continue;
          const go = (e, price) => {
            if (price > left) return;
            const y = { tile: e.to, l: x.l, prev: x, action: e.action };
            const duel = e.to === foe, score = isGoal[t][e.to];
            if (!duel && !score) { layers[left - price].push(y); return; }
            const mark = -(x.l.id * tiles + (duel ? e.to + 1 : 0)) - 1; // scoring tiles are all alike
            if (seen.has(mark)) return;
            seen.add(mark);
            out.push({ kind: duel ? DUEL : SCORE, tile: e.to, l: x.l, via: y, p: duel ? odds(x.l, t, e.to) : 1 });
          };
          const cost = x.l.cost[t];
          for (const e of near[x.tile]) go(e, cost[e.to]);
          const hops = x.l.links[t].get(x.tile);
          if (hops) for (const e of hops) go(e, 1);
        }
      }
      return out;
    }
    // The list of engine actions that plays out one entry of `turns`.
    function pathOf(turn) {
      const path = turn.kind === END ? [{ type: 'end' }] : [];
      for (let x = turn.via; x.prev; x = x.prev) path.unshift(x.action);
      return path;
    }

    return { rules, home, isGoal, near, tileOf, layoutOf, pickup, place, odds, turns, pathOf,
      lookOf: text => { if (!looks.has(text)) looks.set(text, looks.size + 1); return looks.get(text); },
      size: () => known.size, forget: () => { known = new Map(); looks = new Map(); } };
  }

  const api = { makeBoard, END, SCORE, DUEL, FAR };
  if (typeof module !== 'undefined' && module.exports) module.exports = api;
  else root.GridBoard = api;
})(typeof window !== 'undefined' ? window : globalThis);
