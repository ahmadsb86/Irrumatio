// player/grid_body.gd, line for line. GDScript float locals are double and
// Vector3 values are float32: every place the game builds a Vector3 (a
// returned (coordinate, feet, blocked) triple, a span, the final position)
// rounds through f32() here too, so both give the same bits.
#include <cfloat>

#include "irr.h"

namespace irr {

namespace {

const double HALF_WIDTH = 0.2;
const double HEIGHT = 0.6;
const double SLAB = 0.1;
const double STEP = 0.1;
const double SNAP = 0.1;
const double MAX_SUBSTEP = 0.05;
const double SKIN = 0.0001;
const double EPS = 0.00001;
const double GROUND_EPS = 0.001;
const double WALL_MIN_SLIDE_TAN = 0.2679492;

inline i64 floori(double v) { return (i64)floor(v); }
inline i64 ceili(double v) { return (i64)ceil(v); }
inline i64 cell_min(double a) { return floori(a - 0.5 + EPS) + 1; }
inline i64 cell_max(double b) { return ceili(b + 0.5 - EPS) - 1; }

struct Span {
  float bottom, top;
  bool ramp;
};

struct Blocker {
  i64 cell[3];
  float bottom, top;
  bool ramp;
};

struct Body {
  M m;
  float* vel;
  bool on_floor;
  const Box* walls;
  int walls_n;

  // _span: (bottom, top, is_ramp) over the part of the footprint inside the cell.
  Span span(int s, const i64* cell, double px, double pz) const {
    if (m.kind(s) != RAMP) return {f32((double)(float)cell[1] - SLAB), (float)cell[1], false};
    int dx = AXES[m.rdir(s)][0], dz = AXES[m.rdir(s)][1];
    double lo, hi;
    double cx = (float)cell[0], cz = (float)cell[2], cy = (float)cell[1];
    if (dx != 0) {
      lo = fmax(px - HALF_WIDTH, cx - 0.5) - cx;
      hi = fmin(px + HALF_WIDTH, cx + 0.5) - cx;
      if (dx < 0) {
        double t = lo;
        lo = -hi;
        hi = -t;
      }
    } else {
      lo = fmax(pz - HALF_WIDTH, cz - 0.5) - cz;
      hi = fmin(pz + HALF_WIDTH, cz + 0.5) - cz;
      if (dz < 0) {
        double t = lo;
        lo = -hi;
        hi = -t;
      }
    }
    return {f32(cy - 0.5 + lo - SLAB), f32(cy - 0.5 + hi), true};
  }

  bool overlaps_box(int s, const i64* cell, double px, double pz, double feet) const {
    if (fabs((double)cell[0] - px) >= 0.5 + HALF_WIDTH - EPS || fabs((double)cell[2] - pz) >= 0.5 + HALF_WIDTH - EPS)
      return false;
    Span sp = span(s, cell, px, pz);
    return sp.top > feet + EPS && sp.bottom < feet + HEIGHT - EPS;
  }

  int blockers(double px, double pz, double nx, double nz, double feet, double new_feet, Blocker* out) const {
    int n = 0;
    double head = new_feet + HEIGHT;
    i64 y0 = floori(new_feet) + 1, y1 = ceili(head + 1.0 + SLAB);
    for (i64 cx = cell_min(nx - HALF_WIDTH); cx <= cell_max(nx + HALF_WIDTH); cx++)
      for (i64 cz = cell_min(nz - HALF_WIDTH); cz <= cell_max(nz + HALF_WIDTH); cz++)
        for (i64 cy = y0; cy < y1; cy++) {
          int s = world_find(m, cx, cy, cz);
          if (s < 0) continue;
          i64 cell[3] = {cx, cy, cz};
          Span sp = span(s, cell, nx, nz);
          if (sp.top <= new_feet + EPS || sp.bottom >= head - EPS) continue;
          if (overlaps_box(s, cell, px, pz, feet)) continue;
          if (n < 32) {
            Blocker& b = out[n++];
            b.cell[0] = cx;
            b.cell[1] = cy;
            b.cell[2] = cz;
            b.bottom = sp.bottom;
            b.top = sp.top;
            b.ramp = sp.ramp;
          }
        }
    return n;
  }

  // Returns the (coordinate, feet) pair rounded like the game's Vector3.
  bool move_axis(double px, double pz, double feet, double d, bool along_x, bool grounded, double* coord,
                 double* new_feet) {
    double nx = along_x ? px + d : px;
    double nz = along_x ? pz : pz + d;
    double old = along_x ? px : pz;
    double moved = along_x ? nx : nz;
    Blocker bl[32];
    int n = blockers(px, pz, nx, nz, feet, feet, bl);
    if (n == 0) {
      *coord = f32(moved);
      *new_feet = f32(feet);
      return false;
    }
    double top = -INF;
    bool any_floor = false;
    for (int i = 0; i < n; i++) {
      top = fmax(top, (double)bl[i].top);
      any_floor = any_floor || !bl[i].ramp;
    }
    if (top - feet <= STEP && (grounded || !any_floor)) {
      Blocker tmp[32];
      if (blockers(px, pz, nx, nz, feet, top, tmp) == 0) {
        *coord = f32(moved);
        *new_feet = f32(top);
        return false;
      }
    }
    double limit = moved;
    for (int i = 0; i < n; i++) {
      double c = (double)(float)(along_x ? bl[i].cell[0] : bl[i].cell[2]);
      double face = old;
      if (fabs(c - old) >= 0.5 + HALF_WIDTH - EPS)
        face = d > 0.0 ? c - 0.5 - HALF_WIDTH - SKIN : c + 0.5 + HALF_WIDTH + SKIN;
      limit = d > 0.0 ? fmin(limit, face) : fmax(limit, face);
    }
    limit = d > 0.0 ? fmax(limit, old) : fmin(limit, old);
    *coord = f32(limit);
    *new_feet = f32(feet);
    return true;
  }

  // _stop_at_walls: a move from (px, pz) that move_axis allowed, cut short at a wall.
  bool stop_at_walls(double px, double pz, bool along_x, double* coord, double feet, bool blocked) const {
    for (int i = 0; i < walls_n; i++) {
      const Box& b = walls[i];
      double nx = along_x ? *coord : px, nz = along_x ? pz : *coord;
      if (feet >= (double)b.end[1] - EPS || feet + HEIGHT <= (double)b.pos[1] + EPS || !over_box(b, nx, nz)) continue;
      if (over_box(b, px, pz)) continue;
      int k = along_x ? 0 : 2;
      bool from_low = (along_x ? px : pz) < (double)b.mid[k];
      *coord = f32(from_low ? (double)b.pos[k] - HALF_WIDTH - SKIN : (double)b.end[k] + HALF_WIDTH + SKIN);
      blocked = true;
    }
    return blocked;
  }

  // `under`: the cell of the piece stood on, the one most under the middle (x NO_CELL: none).
  double ground(double px, double pz, double lo, double hi, i64* under = nullptr) const {
    double best = -INF, best_off = INF;
    for (i64 cx = cell_min(px - HALF_WIDTH); cx <= cell_max(px + HALF_WIDTH); cx++)
      for (i64 cz = cell_min(pz - HALF_WIDTH); cz <= cell_max(pz + HALF_WIDTH); cz++)
        for (i64 cy = ceili(lo); cy <= floori(hi + 1.0); cy++) {
          int s = world_find(m, cx, cy, cz);
          if (s < 0) continue;
          i64 cell[3] = {cx, cy, cz};
          double top = span(s, cell, px, pz).top;
          if (top < lo || top > hi || top < best) continue;
          double ox = (double)cx - px, oz = (double)cz - pz, off = ox * ox + oz * oz;
          if (top > best || off < best_off) {
            best = top;
            best_off = off;
            if (under)
              for (int k = 0; k < 3; k++) under[k] = cell[k];
          }
        }
    for (int i = 0; i < walls_n; i++) {
      double top = walls[i].end[1];
      if (top >= lo && top <= hi && top > best && over_box(walls[i], px, pz)) {
        best = top;
        if (under) under[0] = NO_CELL;
      }
    }
    return best;
  }

  double ceiling(double px, double pz, double lo, double hi) {
    double best = INF;
    for (i64 cx = cell_min(px - HALF_WIDTH); cx <= cell_max(px + HALF_WIDTH); cx++)
      for (i64 cz = cell_min(pz - HALF_WIDTH); cz <= cell_max(pz + HALF_WIDTH); cz++)
        for (i64 cy = ceili(lo + SLAB); cy <= floori(hi + 1.0 + SLAB); cy++) {
          int s = world_find(m, cx, cy, cz);
          if (s < 0) continue;
          i64 cell[3] = {cx, cy, cz};
          double bottom = span(s, cell, px, pz).bottom;
          if (bottom >= lo && bottom <= hi && bottom < best) {
            best = bottom;
          }
        }
    for (int i = 0; i < walls_n; i++) {
      double bottom = walls[i].pos[1];
      if (bottom >= lo && bottom <= hi && over_box(walls[i], px, pz)) best = fmin(best, bottom);
    }
    return best;
  }

  double move_vertical(double px, double pz, double feet, double dy, bool grounded, i64* under) {
    on_floor = false;
    if (dy <= 0.0) {
      double reach = dy - (grounded ? SNAP : 0.0);
      double g = ground(px, pz, feet + reach, feet + GROUND_EPS, under);
      if (g > -INF) {
        on_floor = true;
        vel[1] = 0.0f;
        return g;
      }
      return feet + dy;
    }
    double head = feet + HEIGHT;
    double c = ceiling(px, pz, head - GROUND_EPS, head + dy);
    if (c < INF) {
      vel[1] = 0.0f;
      return c - HEIGHT;
    }
    return feet + dy;
  }

  double slope_factor(double px, double pz, double feet, double mx, double mz) const {
    double length = sqrt(mx * mx + mz * mz);
    if (length == 0.0) return 1.0;
    int dir = -1;
    for (i64 cx = cell_min(px - HALF_WIDTH); cx <= cell_max(px + HALF_WIDTH); cx++)
      for (i64 cz = cell_min(pz - HALF_WIDTH); cz <= cell_max(pz + HALF_WIDTH); cz++)
        for (i64 cy = ceili(feet - GROUND_EPS); cy <= floori(feet + GROUND_EPS + 1.0); cy++) {
          int s = world_find(m, cx, cy, cz);
          if (s < 0) continue;
          i64 cell[3] = {cx, cy, cz};
          Span sp = span(s, cell, px, pz);
          if (fabs((double)sp.top - feet) > GROUND_EPS) continue;
          if (!sp.ramp) return 1.0;
          if (dir < 0) dir = (int)m.rdir(s);
        }
    if (dir < 0) return 1.0;
    double c = (mx * AXES[dir][0] + mz * AXES[dir][1]) / length;
    return 1.0 / sqrt(1.0 + c * c);
  }
};

}  // namespace

void grid_step(M m, int p, double delta, i64 under[3]) {
  under[0] = NO_CELL;
  float* pos = m.pos(p);
  Body b{m, m.vel(p), m.on_floor(p) != 0, nullptr, 0};
  b.walls_n = walls_of(m, &b.walls);
  bool grounded = b.on_floor;
  double px = pos[0], pz = pos[2];
  double feet = (double)pos[1] - FEET_BELOW_ORIGIN;
  double mx = (double)b.vel[0] * delta, mz = (double)b.vel[2] * delta;
  if (grounded) {
    double k = b.slope_factor(px, pz, feet, mx, mz);
    mx *= k;
    mz *= k;
  }
  i64 steps = ceili(sqrt(mx * mx + mz * mz) / MAX_SUBSTEP);
  if (steps < 1) steps = 1;
  double sx = mx / (double)steps, sz = mz / (double)steps;
  for (i64 i = 0; i < steps; i++) {
    if (sx != 0.0) {
      double c, f;
      bool blocked = b.move_axis(px, pz, feet, sx, true, grounded, &c, &f);
      blocked = b.stop_at_walls(px, pz, true, &c, f, blocked);
      px = c;
      feet = f;
      if (blocked) {
        b.vel[0] = 0.0f;
        if (grounded && fabs(sz) < fabs(sx) * WALL_MIN_SLIDE_TAN) {
          sz = 0.0;
          b.vel[2] = 0.0f;
        }
        sx = 0.0;
      }
    }
    if (sz != 0.0) {
      double c, f;
      bool blocked = b.move_axis(px, pz, feet, sz, false, grounded, &c, &f);
      blocked = b.stop_at_walls(px, pz, false, &c, f, blocked);
      pz = c;
      feet = f;
      if (blocked) {
        b.vel[2] = 0.0f;
        if (grounded && fabs(sx) < fabs(sz) * WALL_MIN_SLIDE_TAN) {
          sx = 0.0;
          b.vel[0] = 0.0f;
        }
        sz = 0.0;
      }
    }
  }
  feet = b.move_vertical(px, pz, feet, (double)b.vel[1] * delta, grounded, under);
  pos[0] = f32(px);
  pos[1] = f32(feet + FEET_BELOW_ORIGIN);
  pos[2] = f32(pz);
  m.on_floor(p) = b.on_floor ? 1 : 0;
  for (int k = 0; k < 3; k++) m.grid_pos(p)[k] = pos[k];
}

// JumpAssist's probe: a body standing still at pos (no walls) keeps its ground.
bool ground_at(M m, const float pos[3]) {
  Body b{m, nullptr, true, nullptr, 0};
  double feet = (double)pos[1] - FEET_BELOW_ORIGIN;
  return b.ground(pos[0], pos[2], feet - SNAP, feet + GROUND_EPS) > -INF;
}

}  // namespace irr
