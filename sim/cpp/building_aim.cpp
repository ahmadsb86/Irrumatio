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

// The pieces in registry order with key.distance_to(o) <= radius.
int gather(M m, V o, float radius, Piece* out, float* d) {
  const int16_t* slots;
  int n = world_ordered(m, &slots), k = 0;
  for (int i = 0; i < n; i++) {
    int s = slots[i];
    const i64* c = m.cell(s);
    V key = v3((float)c[0], (float)c[1], (float)c[2]);
    float dd = dist(key, o);
    if (!(dd <= radius)) continue;
    out[k] = Piece{key, (int)m.kind(s), (int)m.rdir(s)};
    d[k++] = dd;
  }
  return k;
}

struct Near {
  Piece p[MAX_SLOTS];
  float d[MAX_SLOTS];
  int n;
};

// Gathered once per build. Every rule looks closer than this (candidate keys
// within max_t + 2, sight blockers within its reach); can_see falls back to
// every piece if its reach is longer.
const float NEAR_R = 8.0f;

// PlacementRules.can_see: no piece surface between the eye and `point`.
bool can_see(M m, const Near& nr, V eye, V point, const Quad& quad) {
  V cen = (quad.q[0] + quad.q[1] + quad.q[2] + quad.q[3]) * 0.25f;
  V target = move_toward(point, cen, (float)SIGHT_INSET);
  double reach = (double)dist(eye, target) + 2.0;
  V ray = target - eye;
  Piece all[MAX_SLOTS];
  float all_d[MAX_SLOTS];
  const Piece* ps = nr.p;
  const float* ds = nr.d;
  int n = nr.n;
  if (reach >= NEAR_R) {
    n = gather(m, eye, HUGE_VALF, all, all_d);
    ps = all;
    ds = all_d;
  }
  for (int i = 0; i < n; i++) {
    if ((double)ds[i] > reach) continue;
    V e = ps[i].kind == RAMP ? v3((float)AXES[ps[i].rdir][0], 0.0f, (float)AXES[ps[i].rdir][1]) : v3(0, 0, 0);
    if (ray_hits_quad(surface(ps[i].kind, ps[i].key, e), eye, ray, 1.0 - RULE_EPS) != INF) return false;
  }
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

// PlacementRules.find_placement: the candidates in registry order (then each
// rule's order), skipping taken cells and the camera's own cell. A surface the
// ray crosses wins (nearest first, in plain view); until one does, the near
// miss rule keeps the closest surface within SNAP_DISTANCE (a TIE window,
// then nearest along the ray), in reach and in plain view.
bool find_placement(M m, int build, const float origin[3], const float dir[3], double max_t, const float facing[3],
                    float out[3], bool* inferred) {
  static thread_local Near nr;
  V o = v3(origin[0], origin[1], origin[2]), d = v3(dir[0], dir[1], dir[2]);
  V f = v3(facing[0], facing[1], facing[2]);
  nr.n = gather(m, o, NEAR_R, nr.p, nr.d);
  double hit_t = INF;
  V hit_pos = v3(0, 0, 0), near_pos = v3(0, 0, 0);
  V2 near{HUGE_VALF, HUGE_VALF};
  V near_start = o + d * (float)(NEAR_T < max_t ? NEAR_T : max_t);
  V end = o + d * (float)max_t;
  double radius = max_t + 2.0;
  for (int i = 0; i < nr.n; i++) {
    if ((double)nr.d[i] > radius) continue;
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
      if (world_find(m, (i64)nearbyintf(pos.x), (i64)nearbyintf(pos.y), (i64)nearbyintf(pos.z)) >= 0) continue;
      if (own_cell(build, pos, o)) continue;
      Quad quad = surface(build, pos, f);
      double t = ray_hits_quad(quad, o, d, max_t);
      if (t < hit_t && can_see(m, nr, o, o + d * (float)t, quad)) {
        hit_t = t;
        hit_pos = pos;
      }
      if (!(hit_t == INF && max_t > NEAR_T)) continue;
      V2 dd = segment_quad(quad, near_start, end);
      double along = NEAR_T + (double)dd.y * (max_t - NEAR_T);
      bool better = dd.x < (double)near.x - TIE || (dd.x < (double)near.x + TIE && along < (double)near.y);
      if (!((double)dd.x <= SNAP_DISTANCE && better)) continue;
      V seen = closest_on_quad(quad, near_start + (end - near_start) * dd.y);
      bool in_reach = (double)dist(o, closest_on_quad(quad, o)) <= max_t;
      if (in_reach && can_see(m, nr, o, seen, quad)) {
        near = V2{dd.x, (float)along};
        near_pos = pos;
      }
    }
  }
  *inferred = hit_t == INF;
  if (hit_t == INF && near.x == HUGE_VALF) return false;
  V best = hit_t != INF ? hit_pos : near_pos;
  out[0] = best.x;
  out[1] = best.y;
  out[2] = best.z;
  return true;
}

}  // namespace irr
