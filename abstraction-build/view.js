// Drawing the board: a view from above where height lifts a tile up the screen and
// shows its front face, so floors, ramps and walls read at a glance.
'use strict';
const $ = id => document.getElementById(id);
const TEAM = ['blue', 'red'], NAME = ['Blue', 'Red'];
const CELL = 100, LIFT = 24, SLAB = 9, PAD = 8; // drawing units

const view = {
  size(s) { return { w: s.g.W * CELL + PAD * 2, top: s.R.maxHeight * LIFT + 24, h: s.g.L * CELL }; },
  xy(s, c) { return [PAD + (c % s.g.W) * CELL, ((c / s.g.W) | 0) * CELL]; },
  // Heights at the four corners: north-west, north-east, south-east, south-west.
  corners(G, k, h) {
    if (k === G.FLOOR) return [h, h, h, h];
    const up = k - G.RAMP;
    return [[1, 1, 0, 0], [0, 1, 1, 0], [0, 0, 1, 1], [1, 0, 0, 1]][up].map(v => v + h);
  },
  piece(G, s, c, k, h, own, base, className) {
    const [x, y] = view.xy(s, c), [nw, ne, se, sw] = view.corners(G, k, h), i = 3, a = x + i, b = x + CELL - i, t = y + i, u = y + CELL - i;
    const p = (px, py, z) => `${px},${(py - z * LIFT).toFixed(1)}`;
    const team = base >= 0 ? TEAM[base] + ' base' : own >= 0 ? TEAM[own] : 'neutral';
    const level = (nw + ne + se + sw) / 4;
    let out = `<g class="piece ${team} ${className || ''}" data-cell="${c}" style="--h:${level}">` +
      `<polygon class="front" points="${p(a, u, sw)} ${p(b, u, se)} ${b},${u + SLAB} ${a},${u + SLAB}"/>` +
      `<polygon class="top" points="${p(a, t, nw)} ${p(b, t, ne)} ${p(b, u, se)} ${p(a, u, sw)}"/>`;
    if (k !== G.FLOOR) { // arrows pointing uphill
      const up = k - G.RAMP, mx = x + CELL / 2, my = y + CELL / 2 - (h + 0.5) * LIFT;
      out += `<g class="uphill" transform="translate(${mx} ${my}) rotate(${up * 90})"><path d="M-14 13 L0 1 L14 13 M-14 -3 L0 -15 L14 -3"/></g>`;
    }
    if (level > 0) out += `<text class="level" x="${a + 8}" y="${y + CELL - 10 - sw * LIFT}">${k === G.FLOOR ? h : h + '–' + (h + 1)}</text>`;
    return out + '</g>';
  },
  lift(G, s, c) { return s.kind[c] ? G.standing(s, c) * LIFT : 0; },

  // targets: Map cell -> { className, ghost: [kind, height] | null, label }
  board(G, s, targets) {
    const { w, top, h } = view.size(s), N = s.g.N;
    let out = '';
    for (let c = 0; c < N; c++) {
      const [x, y] = view.xy(s, c);
      out += `<rect class="void" data-cell="${c}" x="${x}" y="${y}" width="${CELL}" height="${CELL}"/>`;
    }
    const marks = G.marks ? G.marks(s) : [];
    for (let c = 0; c < N; c++) {
      const [x, y] = view.xy(s, c), t = targets.get(c), z = view.lift(G, s, c);
      if (s.kind[c]) out += view.piece(G, s, c, s.kind[c], s.ht[c], s.own[c], s.base[c], t ? 'can ' + t.className : '');
      else if (t && t.ghost) out += view.piece(G, s, c, t.ghost[0], t.ghost[1], s.turn, -1, 'ghost');
      if (t) {
        out += `<g class="target ${t.className}" data-cell="${c}"><circle cx="${x + CELL / 2}" cy="${y + CELL / 2 - z}" r="13"/>` +
          (t.label ? `<text x="${x + CELL / 2}" y="${y + CELL / 2 - z + 34}">${t.label}</text>` : '') + '</g>';
      }
      for (const m of marks) if (m.cell === c) out += view.mark(m, x, y - z);
    }
    let svg = $('board').querySelector('#pieces');
    if (!svg) {
      $('board').innerHTML = '<g id="pieces"></g><g id="tokens"></g>';
      svg = $('board').querySelector('#pieces');
    }
    $('board').setAttribute('viewBox', `0 ${-top} ${w} ${h + top + SLAB + 6}`);
    $('board').style.setProperty('--shape', w / (h + top + SLAB + 6));
    svg.innerHTML = out;
    view.players(G, s);
  },
  mark(m, x, y) {
    const team = m.team >= 0 ? TEAM[m.team] : 'neutral', at = `transform="translate(${x + CELL / 2} ${y + CELL / 2})"`;
    const shape = {
      flag: '<path d="M22 26 V-34 M22 -34 L48 -22 L22 -10"/>',
      crown: '<path d="M-16 -24 L-16 -42 L-6 -32 L0 -44 L6 -32 L16 -42 L16 -24 Z"/>',
      shield: '<path d="M-38 -30 H-18 V-16 Q-18 -4 -28 0 Q-38 -4 -38 -16 Z"/>',
      crack: '<path d="M-34 -30 L-14 -10 L-24 2 L-4 30"/>',
      dot: '<circle r="9" cx="30" cy="-30"/>',
    }[m.kind] || '<circle r="9" cx="30" cy="-30"/>';
    return `<g class="mark ${m.kind} ${team}" ${at}>${shape}${m.label !== undefined && m.label !== '' ? `<text x="30" y="40">${m.label}</text>` : ''}</g>`;
  },
  players(G, s) {
    const box = $('board').querySelector('#tokens');
    for (const t of [0, 1]) {
      let el = box.querySelector('.' + TEAM[t]);
      if (!el) {
        box.insertAdjacentHTML('beforeend', `<g class="player ${TEAM[t]}"><ellipse class="shade" cx="0" cy="12" rx="25" ry="12"/><circle r="25" cy="-4"/><text y="4"></text></g>`);
        el = box.querySelector('.' + TEAM[t]);
      }
      const [x, y] = view.xy(s, s.pos[t]), mine = s.turn === t && s.winner < 0;
      el.style.transform = `translate(${x + CELL / 2}px, ${y + CELL / 2 - view.lift(G, s, s.pos[t])}px)`;
      el.classList.toggle('active', mine);
      el.querySelector('text').textContent = mine ? s.left : '';
    }
  },
};
