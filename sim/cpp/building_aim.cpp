// Build aiming: a direct port of building/placement_rules.gd find_placement /
// can_see and building/aim_geometry.gd, in Godot's float semantics: Vector3
// maths in float32 (in Godot's order of operations), GDScript `float`
// variables (t, distances, hit_t) in double, Vector2 values in float32.
#include "irr.h"

namespace irr {

namespace {

struct V {
  float x, y, z;
};
inline V v3(float x, float y, float z) { return V{x, y, z}; }
inline V operator+(V a, V b) { return V{a.x + b.x, a.y + b.y, a.z + b.z}; }
inline V operator-(V a, V b) { return V{a.x - b.x, a.y - b.y, a.z - b.z}; }
inline V operator*(V a, float k) { return V{a.x * k, a.y * k, a.z * k}; }
inline V operator/(V a, float k) { return V{a.x / k, a.y / k, a.z / k}; }
inline float dot(V a, V b) { return a.x * b.x + a.y * b.y + a.z * b.z; }
inline V cross(V a, V b) { return V{a.y * b.z - a.z * b.y, a.z * b.x - a.x * b.z, a.x * b.y - a.y * b.x}; }
inline float length(V a) { return sqrtf(a.x * a.x + a.y * a.y + a.z * a.z); }
inline float dist(V from, V to) { return length(to - from); }  // from.distance_to(to)
inline V normalized(V a) {
  float l2 = a.x * a.x + a.y * a.y + a.z * a.z;
  if (l2 == 0.0f) return v3(0, 0, 0);
  return a / sqrtf(l2);
}

const double AIM_EPS = 1e-6;    // AimGeometry.EPS
const double RULE_EPS = 0.001;  // PlacementRules.EPS

struct Quad {
  V q[4];
};

// AimGeometry.surface.
Quad surface(int kind, V p, V d) {
  Quad o;
  if (kind == RAMP) {
    V side = v3(-d.z, 0.0f, d.x) * 0.5f;
    V high = p + d * 0.5f;
    V low = p - d * 0.5f + v3(0.0f, -1.0f, 0.0f);
    o.q[0] = low - side;
    o.q[1] = low + side;
    o.q[2] = high + side;
    o.q[3] = high - side;
  } else {
    o.q[0] = v3((float)(p.x - 0.5), p.y, (float)(p.z - 0.5));
    o.q[1] = v3((float)(p.x + 0.5), p.y, (float)(p.z - 0.5));
    o.q[2] = v3((float)(p.x + 0.5), p.y, (float)(p.z + 0.5));
    o.q[3] = v3((float)(p.x - 0.5), p.y, (float)(p.z + 0.5));
  }
  return o;
}

bool inside(const Quad& a, V n, V p) {
  for (int i = 0; i < 4; i++) {
    V edge = a.q[(i + 1) % 4] - a.q[i];
    if ((double)dot(cross(edge, p - a.q[i]), n) < -AIM_EPS) return false;
  }
  return true;
}

double ray_hits_quad(const Quad& a, V o, V d, double max_t) {
  V n = cross(a.q[1] - a.q[0], a.q[3] - a.q[0]);
  double denom = dot(n, d);
  if (fabs(denom) < AIM_EPS) return INF;
  double t = (double)dot(n, a.q[0] - o) / denom;
  if (t < 0.0 || t > max_t) return INF;
  return inside(a, n, o + d * (float)t) ? t : INF;
}

// Geometry3D.get_closest_point_to_segment.
V closest_to_segment(V point, V a, V b) {
  V p = point - a, n = b - a;
  float l2 = n.x * n.x + n.y * n.y + n.z * n.z;
  if (l2 < 1e-20f) return a;
  float d = dot(n, p) / l2;
  if (d <= 0.0f) return a;
  if (d >= 1.0f) return b;
  return a + n * d;
}

V closest_on_quad(const Quad& a, V p) {
  V n = normalized(cross(a.q[1] - a.q[0], a.q[3] - a.q[0]));
  V on_plane = p - n * dot(n, p - a.q[0]);
  if (inside(a, n, on_plane)) return on_plane;
  V best = a.q[0];
  for (int i = 0; i < 4; i++) {
    V c = closest_to_segment(p, a.q[i], a.q[(i + 1) % 4]);
    V dc = c - p, db = best - p;
    if (dot(dc, dc) < dot(db, db)) best = c;
  }
  return best;
}

// Vector2(distance, s on the first segment), float32.
struct V2 {
  float x, y;
};

V2 between_segments(V p1, V q1, V p2, V q2) {
  float a[3], b[3];
  const float A0[3] = {p1.x, p1.y, p1.z}, A1[3] = {q1.x, q1.y, q1.z};
  const float B0[3] = {p2.x, p2.y, p2.z}, B1[3] = {q2.x, q2.y, q2.z};
  closest_points_between_segments(A0, A1, B0, B1, a, b);
  V pa = v3(a[0], a[1], a[2]), pb = v3(b[0], b[1], b[2]);
  V seg = q1 - p1;
  double len_sq = seg.x * seg.x + seg.y * seg.y + seg.z * seg.z;
  double s = 0.0;
  if (!(len_sq < AIM_EPS)) {
    s = (double)dot(pa - p1, seg) / len_sq;
    s = s < 0.0 ? 0.0 : (s > 1.0 ? 1.0 : s);
  }
  return V2{dist(pa, pb), (float)s};
}

V2 segment_quad(const Quad& a, V p, V q) {
  double t = ray_hits_quad(a, p, q - p, 1.0);
  if (t != INF) return V2{0.0f, (float)t};
  V2 best{dist(p, closest_on_quad(a, p)), 0.0f};
  float d_b = dist(q, closest_on_quad(a, q));
  if (d_b < best.x) best = V2{d_b, 1.0f};
  for (int i = 0; i < 4; i++) {
    V2 c = between_segments(p, q, a.q[i], a.q[(i + 1) % 4]);
    if (c.x < best.x) best = c;
  }
  return best;
}

// Vector3.move_toward.
V move_toward(V from, V to, float delta) {
  V vd = to - from;
  float len = length(vd);
  return len <= delta || len < 0.00001f ? to : from + vd / len * delta;
}

struct Piece {
  V key;
  int kind, rdir;
};

struct Near {
  Piece p[MAX_SLOTS + PENDING];
  int n;
};

// PlacementRules.pieces_near, in registry order; builds still unanswered come last.
void gather(M m, int player, V o, double radius, Near* out) {
  const int16_t* slots;
  int n = world_ordered(m, &slots);
  out->n = 0;
  auto put = [&](const i64* c, int kind, int rdir) {
    V key = v3((float)c[0], (float)c[1], (float)c[2]);
    if ((double)dist(key, o) <= radius) out->p[out->n++] = Piece{key, kind, rdir};
  };
  for (int i = 0; i < n; i++) put(m.cell(slots[i]), (int)m.kind(slots[i]), (int)m.rdir(slots[i]));
  for (int k = 0; k < PENDING; k++)
    if (m.pend_kind(player)[k] != EMPTY)
      put(m.pend_cell(player) + k * 3, (int)m.pend_kind(player)[k], (int)m.pend_rdir(player)[k]);
}

// PlacementRules._is_along: some of the piece's surface may be within SNAP_DISTANCE.
bool is_along(int kind, V pos, V from, V to) {
  V middle = kind == FLOOR ? pos : pos + v3(0.0f, -1.0f, 0.0f) * 0.5f;
  return (double)dist(closest_to_segment(middle, from, to), middle) <= SNAP_DISTANCE + SURFACE_RADIUS;
}

struct Blockers {
  Quad q[MAX_SLOTS + PENDING];
  int n;
};

// PlacementRules.can_see: no piece surface between the eye and `point`.
bool can_see(const Blockers& bl, V eye, V point, const Quad& quad) {
  V cen = (quad.q[0] + quad.q[1] + quad.q[2] + quad.q[3]) * 0.25f;
  V ray = move_toward(point, cen, (float)SIGHT_INSET) - eye;
  for (int i = 0; i < bl.n; i++)
    if (ray_hits_quad(bl.q[i], eye, ray, 1.0 - RULE_EPS) != INF) return false;
  return true;
}

// cell_box(kind, pos).grow(EPS).has_point(p): the camera's own cell.
bool own_cell(int kind, V pos, V p) {
  float bottom = kind == FLOOR ? pos.y : (float)(pos.y - 1.0);
  const float e = (float)RULE_EPS;
  float lo[3] = {(float)(pos.x - 0.5) - e, bottom - e, (float)(pos.z - 0.5) - e};
  float size = 1.0f + 2.0f * e;
  float pt[3] = {p.x, p.y, p.z};
  for (int i = 0; i < 3; i++)
    if (pt[i] < lo[i] || pt[i] > lo[i] + size) return false;
  return true;
}

}  // namespace

void closest_on_floor(const float cell[3], const float at[3], float out[3]) {
  V c = closest_on_quad(surface(FLOOR, v3(cell[0], cell[1], cell[2]), v3(0, 0, 0)), v3(at[0], at[1], at[2]));
  out[0] = c.x;
  out[1] = c.y;
  out[2] = c.z;
}

// PlacementRules.find_placement: the candidates in registry order (then each
// rule's order), skipping taken cells and the camera's own cell. A surface the
// ray crosses wins (nearest first, in plain view); until one does, the near
// miss rule keeps the closest surface within SNAP_DISTANCE (a TIE window,
// then nearest along the ray), in reach and in plain view. Spots over or under
// another piece are kept apart: one is the answer (stacked, never built) only
// when there is no free one of the same kind.
bool find_placement(M m, int p, int build, const float origin[3], const float dir[3], double max_t, const float facing[3],
                    float out[3], bool* inferred, bool* stacked) {
  static thread_local Near nr;
  static thread_local Blockers bl;
  V o = v3(origin[0], origin[1], origin[2]), d = v3(dir[0], dir[1], dir[2]);
  V f = v3(facing[0], facing[1], facing[2]);
  gather(m, p, o, max_t + SEARCH_MARGIN, &nr);
  double hit_t[2] = {INF, INF};  // free, stacked
  V hit_pos[2] = {}, near_pos[2] = {};
  V2 near[2] = {{HUGE_VALF, HUGE_VALF}, {HUGE_VALF, HUGE_VALF}};
  V near_start = o + d * (float)(NEAR_T < max_t ? NEAR_T : max_t);
  V end = o + d * (float)max_t;
  bl.n = 0;
  for (int i = 0; i < nr.n; i++) {
    const Piece& a = nr.p[i];
    V e = a.kind == RAMP ? v3((float)AXES[a.rdir][0], 0.0f, (float)AXES[a.rdir][1]) : v3(0, 0, 0);
    if (is_along(a.kind, a.key, o, end)) bl.q[bl.n++] = surface(a.kind, a.key, e);
  }
  for (int i = 0; i < nr.n; i++) {
    const Piece& pc = nr.p[i];
    float key[3] = {pc.key.x, pc.key.y, pc.key.z}, cand[4][3];
    int k = piece_candidates(build, facing, key, pc.kind, pc.rdir, cand);
    if (k < 0) {
      for (int a = 0; a < 4; a++) {
        cand[a][0] = key[0] + (float)AXES[a][0];
        cand[a][1] = key[1];
        cand[a][2] = key[2] + (float)AXES[a][1];
      }
      k = 4;
    }
    for (int j = 0; j < k; j++) {
      V pos = v3(cand[j][0], cand[j][1], cand[j][2]);
      i64 y = (i64)pos.y;  // PlacementRules.in_height_limit
      if ((build == RAMP ? y - 1 : y) < LINE_Y || y > LINE_Y + BUILD_LEVELS) continue;
      if (is_taken(m, p, (i64)pos.x, y, (i64)pos.z) || !is_along(build, pos, o, end)) continue;
      if (own_cell(build, pos, o)) continue;
      const int s = column_taken(m, p, (i64)pos.x, (i64)pos.z);
      Quad quad = surface(build, pos, f);
      double t = ray_hits_quad(quad, o, d, max_t);
      if (t < hit_t[s] && can_see(bl, o, o + d * (float)t, quad)) {
        hit_t[s] = t;
        hit_pos[s] = pos;
      }
      if (!(hit_t[0] == INF && hit_t[1] == INF && max_t > NEAR_T)) continue;
      V2 dd = segment_quad(quad, near_start, end);
      double along = NEAR_T + (double)dd.y * (max_t - NEAR_T);
      bool better = dd.x < (double)near[s].x - TIE || (dd.x < (double)near[s].x + TIE && along < (double)near[s].y);
      if (!((double)dd.x <= SNAP_DISTANCE && better)) continue;
      V seen = closest_on_quad(quad, near_start + (end - near_start) * dd.y);
      bool in_reach = (double)dist(o, closest_on_quad(quad, o)) <= max_t;
      if (in_reach && can_see(bl, o, seen, quad)) {
        near[s] = V2{dd.x, (float)along};
        near_pos[s] = pos;
      }
    }
  }
  *inferred = hit_t[0] == INF && hit_t[1] == INF;
  *stacked = *inferred ? near[0].x == HUGE_VALF : hit_t[0] == INF;
  if (*inferred && *stacked && near[1].x == HUGE_VALF) return false;
  V best = (*inferred ? near_pos : hit_pos)[*stacked];
  out[0] = best.x;
  out[1] = best.y;
  out[2] = best.z;
  return true;
}

}  // namespace irr
