// Ray queries the way Godot's physics answers them for the game's rays
// (intersect_ray, RayCast3D): a piece whose shape contains the ray's start is
// skipped, unless the query sets hit_from_inside, which hits it at distance 0
// (GodotSpace3D: "ignore shape when starting inside"). geom.cpp's
// first_piece / segment_clear hit such a piece at its far side instead (as
// the slam rule's own maths does).
#include "irr.h"

namespace irr {

static const double R_HALF = 0.70710678118654752440;

// The piece's slab (floor box or slanted ramp box) contains p: geom.cpp's
// piece_hit planes, all with p on the inner side.
bool piece_contains(M m, int s, const double p[3]) {
  int kind = (int)m.kind(s);
  if (kind == EMPTY) return false;
  const i64* c = m.cell(s);
  double o[3] = {p[0] - (double)c[0], p[1] - (double)c[1], p[2] - (double)c[2]};
  if (kind == FLOOR)
    return fabs(o[0]) <= 0.5 && fabs(o[2]) <= 0.5 && o[1] <= 0.0 && -o[1] <= FLOOR_THICKNESS;
  double ex = AXES[m.rdir(s)][0], ez = AXES[m.rdir(s)][1];
  double along = (ex * o[0] + o[1] + ez * o[2]) * R_HALF, w = -ez * o[0] + ex * o[2];
  double top = -ex * R_HALF * o[0] + R_HALF * o[1] - ez * R_HALF * o[2];
  return along <= 0.5 * R_HALF && -along <= 1.5 * R_HALF && fabs(w) <= 0.5 && top <= -0.5 * R_HALF && -top <= (0.5 + FLOOR_THICKNESS) * R_HALF;
}

// Can o + t d (t in 0..tmax) touch the piece in slot s? A box around its cell.
static bool maybe_near(M m, int s, const double o[3], const double d[3], double tmax) {
  const i64* c = m.cell(s);
  double lo[3] = {c[0] - 0.56, c[1] - 1.21, c[2] - 0.56};
  double hi[3] = {c[0] + 0.56, c[1] + 0.11, c[2] + 0.56};
  double t0 = 0.0, t1 = tmax;
  for (int i = 0; i < 3; i++) {
    if (fabs(d[i]) < 1e-15) {
      if (o[i] < lo[i] || o[i] > hi[i]) return false;
      continue;
    }
    double a = (lo[i] - o[i]) / d[i], b = (hi[i] - o[i]) / d[i];
    if (a > b) {
      double t = a;
      a = b;
      b = t;
    }
    if (a > t0) t0 = a;
    if (b < t1) t1 = b;
    if (t0 > t1) return false;
  }
  return true;
}

// The first piece along o + t d within `length` (t in d's units), registry
// order on ties: slot, WALL or -1, and its distance (INF when none).
int ray_first_piece(M m, const double o[3], const double d[3], double length, bool hit_from_inside, double* dist) {
  const int16_t* slots;
  int n = world_ordered(m, &slots), idx = -1;
  double best = INF;
  for (int i = 0; i < n; i++) {
    int s = slots[i];
    if (!maybe_near(m, s, o, d, length + 1e-6)) continue;
    double t;
    if (piece_contains(m, s, o)) {
      if (!hit_from_inside) continue;
      t = 0.0;
    } else {
      t = piece_hit(m, s, o, d);
    }
    if (t < best) {
      best = t;
      idx = s;
    }
  }
  const Box* walls;
  int count = walls_of(m, &walls);
  for (int i = 0; i < count; i++) {
    bool inside = false;
    double t = box_hit(walls[i], o, d, &inside);
    if (t >= best || (inside && !hit_from_inside)) continue;
    best = t;
    idx = WALL;
  }
  if (dist) *dist = best;
  return best <= length ? idx : -1;
}

// The point intersect_ray reports for the segment from..to on slot s, `t` of the way
// along it. On a floor with GodotSpace3D's own steps and roundings: the segment in the
// box's space (AABB::intersects_segment), and back.
void ray_point(M m, int s, const float from[3], const float to[3], double t, float out[3]) {
  if (s < 0 || m.kind(s) != FLOOR) {
    for (int i = 0; i < 3; i++) out[i] = from[i] + (to[i] - from[i]) * (float)t;
    return;
  }
  const float half[3] = {0.5f, (float)FLOOR_THICKNESS * 0.5f, 0.5f}, shape[3] = {0.0f, -0.05f, 0.0f};
  float near = 0.0f, a[3], b[3];
  for (int i = 0; i < 3; i++) {
    float back = -(float)m.cell(s)[i] - shape[i];
    a[i] = from[i] + back;
    b[i] = to[i] + back;
    float lo = -half[i], hi = lo + half[i] * 2.0f, length = b[i] - a[i], c = 0.0f;
    if (a[i] < b[i] && a[i] < lo) c = (lo - a[i]) / length;
    if (a[i] >= b[i] && a[i] > hi) c = (hi - a[i]) / length;
    if (c > near) near = c;
  }
  for (int i = 0; i < 3; i++) out[i] = (a[i] + (b[i] - a[i]) * near) + (shape[i] + (float)m.cell(s)[i]);
}

// intersect_ray(a, b) against pieces and walls finds nothing.
bool ray_clear(M m, const double a[3], const double b[3]) {
  double d[3] = {b[0] - a[0], b[1] - a[1], b[2] - a[2]};
  return ray_first_piece(m, a, d, 1.0, false, nullptr) == -1;
}

}  // namespace irr
