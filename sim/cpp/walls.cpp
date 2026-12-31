// The arena's brown walls (building/wall_layout.gd) and running along them
// (player/wall_run.gd). Vector3 maths is float32 as in the game.
#include "irr.h"

namespace irr {

namespace {

const double END_GAP = 0.15, FLOOR_GAP = 0.1, THICKNESS = 0.2, SLAB = 0.1;
const double RUN_SPEED = 3.4, MOST_SPEED = 4.3, SLIP_SPEED = 0.7, PUSH_OFF = 2.6, PUSH_TIME = 0.25;
const double REACH = 0.06, PRESS = 0.5, TOP_MARGIN = 0.1, TURN_FROM = 0.15, LET_GO = 0.5;
const double HALF_WIDTH = 0.2, MIDDLE = 0.6 * 0.5 - 0.3760095;
const int COUNT = 5;

void finish(Box& b) {
  for (int k = 0; k < 3; k++) {
    b.end[k] = b.pos[k] + b.size[k];
    b.mid[k] = b.pos[k] + b.size[k] * 0.5f;
  }
  b.along_x = b.size[0] > b.size[2];
}

// WallLayout.fitted: the wall on a span (position, size) of cell edges.
Box fitted(const float at[3], const float size[3]) {
  bool x = size[0] > size[2];
  const float way[3] = {x ? 1.0f : 0.0f, 0.0f, x ? 0.0f : 1.0f};
  const float across[3] = {way[2], 0.0f, way[0]};
  const float up[3] = {0.0f, 1.0f, 0.0f};
  Box b;
  for (int k = 0; k < 3; k++) {
    float half = across[k] * f32(THICKNESS) * 0.5f;
    float low = at[k] + way[k] * f32(END_GAP) + up[k] * f32(FLOOR_GAP) - half;
    float high = (at[k] + size[k]) - way[k] * f32(END_GAP) - up[k] * f32(FLOOR_GAP + SLAB) + half;
    b.pos[k] = low;
    b.size[k] = high - low;
  }
  finish(b);
  return b;
}

Box turned(const Box& a) {
  Box b = a;
  b.pos[0] = f32((double)(LINE_LENGTH - 1) - (double)a.end[0]);
  b.pos[2] = -a.end[2];
  finish(b);
  return b;
}

struct Streaks {
  Box box[COUNT];
  Streaks() {
    const float spans[3][2][3] = {
        {{7.5f, -1, 7.5f}, {3, 1, 0}}, {{5.5f, 0, -2.5f}, {2, 1, 0}}, {{11.5f, 1, -1.5f}, {0, 1, 3}}};
    for (int i = 0; i < 2; i++) {
      box[i * 2] = fitted(spans[i][0], spans[i][1]);
      box[i * 2 + 1] = turned(box[i * 2]);
    }
    box[4] = fitted(spans[2][0], spans[2][1]);
  }
};
const Streaks STREAKS;

inline float along(const Box& b, const float v[3]) { return b.along_x ? v[0] : v[2]; }

void normal_of(const Box& b, const float at[3], float out[3]) {
  // along x UP is (0, 0, 1) for a wall along x and (-1, 0, 0) for one along z.
  float side = b.along_x ? at[2] - b.mid[2] : -(at[0] - b.mid[0]);
  float s = side > 0.0f ? 1.0f : -1.0f;
  out[0] = b.along_x ? 0.0f : -s;
  out[1] = 0.0f;
  out[2] = b.along_x ? s : 0.0f;
}

bool touches(const Box& b, const float at[3]) {
  double middle = (double)at[1] + MIDDLE;
  if (middle < b.pos[1] || middle > b.end[1]) return false;
  const float off[3] = {at[0] - b.mid[0], at[1] - b.mid[1], at[2] - b.mid[2]};
  if (fabs((double)along(b, off)) > (double)along(b, b.size) * 0.5) return false;
  double gap = fabs((double)(b.along_x ? off[2] : off[0])) - THICKNESS * 0.5 - HALF_WIDTH;
  return gap > -REACH && gap < REACH;
}

inline float dot3(const float a[3], const float b[3]) { return a[0] * b[0] + a[1] * b[1] + a[2] * b[2]; }
inline double sign(double v) { return v > 0.0 ? 1.0 : (v < 0.0 ? -1.0 : 0.0); }

void set_way(M m, int p, const Box& b, double s) {
  float* way = m.wall_way(p);
  way[0] = b.along_x ? f32(s) : 0.0f;
  way[1] = 0.0f;
  way[2] = b.along_x ? 0.0f : f32(s);
}

bool latch(M m, int p, const float at[3], const float moving[3], const float look[3]) {
  for (int i = 0; i < COUNT; i++) {
    const Box& b = STREAKS.box[i];
    if ((m.wall_spent(p) && i == m.wall_idx(p)) || !touches(b, at)) continue;
    float out[3];
    normal_of(b, at, out);
    if ((double)dot3(moving, out) > PRESS) continue;
    m.wall_idx(p) = i;
    m.wall_spent(p) = 1;
    for (int k = 0; k < 3; k++) m.wall_normal(p)[k] = out[k];
    m.wall_on(p) = 1;
    double carried = along(b, moving);
    set_way(m, p, b, sign(fabs(carried) > TURN_FROM ? carried : (double)along(b, look) + 0.0001));
    m.wall_speed(p) = fmin(fmax(fabs(carried), RUN_SPEED), MOST_SPEED);
    return true;
  }
  return false;
}

}  // namespace

int walls_of(M m, const Box** out) {
  *out = STREAKS.box;
  return m.b->line ? 0 : COUNT;
}

bool over_box(const Box& b, double px, double pz) {
  return fabs(px - (double)b.mid[0]) < (double)b.size[0] * 0.5 + HALF_WIDTH - 0.00001 &&
         fabs(pz - (double)b.mid[2]) < (double)b.size[2] * 0.5 + HALF_WIDTH - 0.00001;
}

// Distance (in units of d) along o + t d to the box, INF on a miss.
double box_hit(const Box& b, const double o[3], const double d[3], bool* inside) {
  double t0 = -INF, t1 = INF;
  for (int k = 0; k < 3; k++) {
    double lo = b.pos[k], hi = b.end[k];
    if (d[k] == 0.0) {
      if (o[k] < lo || o[k] > hi) return INF;
      continue;
    }
    double a = (lo - o[k]) / d[k], c = (hi - o[k]) / d[k];
    t0 = fmax(t0, fmin(a, c));
    t1 = fmin(t1, fmax(a, c));
  }
  if (t0 > t1 || t1 < 0.0) return INF;
  if (inside) *inside = t0 < 0.0;
  return t0 < 0.0 ? 0.0 : t0;
}

void wall_land(M m, int p) {
  m.wall_on(p) = 0;
  m.wall_spent(p) = 0;
  m.wall_push(p) = 0.0;
}

bool wall_tick(M m, int p, const float look[3], const float wish[3], bool run, bool jump_down, bool free, float vel[3],
               bool* jumped) {
  const float* at = m.pos(p);
  bool pressed = jump_down && !m.wall_down(p);
  m.wall_down(p) = jump_down;
  *jumped = false;
  m.wall_push(p) = fmax(m.wall_push(p) - DT, 0.0);
  if (m.b->line) return false;
  if (!free) {
    m.wall_on(p) = 0;
    return false;
  }
  if (m.wall_on(p) && !touches(STREAKS.box[m.wall_idx(p)], at)) m.wall_on(p) = 0;
  if (!m.wall_on(p) && !latch(m, p, at, vel, look)) return false;
  const Box& b = STREAKS.box[m.wall_idx(p)];
  const float* n = m.wall_normal(p);
  float* way = m.wall_way(p);
  if (pressed) {
    m.wall_on(p) = 0;
    *jumped = true;
    m.wall_push(p) = PUSH_TIME;
    float s = run ? f32(m.wall_speed(p)) : 0.0f;
    for (int k = 0; k < 3; k++)
      vel[k] = way[k] * s + n[k] * f32(PUSH_OFF) + (k == 1 ? 1.0f : 0.0f) * f32(JUMP_VELOCITY);
    return true;
  }
  if (!run && (double)dot3(wish, n) > LET_GO) {
    m.wall_on(p) = 0;
    return false;
  }
  // _ride
  double up = 0.0, rising = vel[1];
  if (rising > 0.0) {
    double room = (double)b.end[1] - TOP_MARGIN - ((double)at[1] + MIDDLE);
    up = fmin(fmax(rising - GRAVITY * DT, 0.0), fmax(room / DT, 0.0));
  } else if (!run) {
    up = -SLIP_SPEED;
  }
  for (int k = 0; k < 3; k++) vel[k] = (k == 1 ? f32(up) : 0.0f) - n[k] * f32(PRESS);
  if (!run) {
    m.wall_speed(p) = RUN_SPEED;
    return true;
  }
  double facing = along(b, look);
  if (fabs(facing) > TURN_FROM) set_way(m, p, b, sign(facing));
  for (int k = 0; k < 3; k++) vel[k] += way[k] * f32(m.wall_speed(p));
  return true;
}

}  // namespace irr
