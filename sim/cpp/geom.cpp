// Camera and ray casts (sim/combat.py camera_*, sim/rays.py). Camera vectors
// are float32 like the game's transforms; ray maths is double.
#include "irr.h"

namespace irr {

static const double R_HALF = 0.70710678118654752440;

void camera_pos(const float* pos, float yaw, double out[3]) {
  float s = sinf(yaw), c = cosf(yaw);
  float ox = (float)CAMERA_OFFSET[0], oy = (float)CAMERA_OFFSET[1], oz = (float)CAMERA_OFFSET[2];
  out[0] = (float)(pos[0] + (float)(ox * c + oz * s));
  out[1] = (float)(pos[1] + oy);
  out[2] = (float)(pos[2] + (float)(-ox * s + oz * c));
}

void cam_pos(M m, int p, double out[3]) {
  sync_basis(m, p);
  const float* b = m.basis(p);
  const float* pos = m.pos(p);
  float ox = (float)CAMERA_OFFSET[0], oy = (float)CAMERA_OFFSET[1], oz = (float)CAMERA_OFFSET[2];
  // Transform3D.xform: rows dotted with the offset, plus the origin.
  out[0] = (float)((b[0] * ox + 0.0f * oy + b[1] * oz) + pos[0]);
  out[1] = (float)((0.0f * ox + 1.0f * oy + 0.0f * oz) + pos[1]);
  out[2] = (float)((b[2] * ox + 0.0f * oy + b[3] * oz) + pos[2]);
}

// camera.global_basis: a Camera3D drops the scale its parent's basis has drifted to
// (Node3D.disable_scale), with Basis::orthonormalize's own steps and roundings.
void cam_axes(M m, int p, float x[3], float y[3], float z[3]) {
  sync_basis(m, p);
  const float* b = m.basis(p);
  float s = sinf(m.pitch(p)), c = cosf(m.pitch(p));
  const float right[3] = {b[0], 0.0f, b[2]}, up[3] = {b[1] * s, c, b[3] * s}, back[3] = {b[1] * c, -s, b[3] * c};
  auto dot = [](const float* a, const float* o) { return a[0] * o[0] + a[1] * o[1] + a[2] * o[2]; };
  auto unit = [&](float* a) {
    float n = sqrtf(dot(a, a));
    for (int i = 0; i < 3; i++) a[i] /= n;
  };
  for (int i = 0; i < 3; i++) x[i] = right[i];
  unit(x);
  float xy = dot(x, up);
  for (int i = 0; i < 3; i++) y[i] = up[i] - x[i] * xy;
  unit(y);
  float xz = dot(x, back), yz = dot(y, back);
  for (int i = 0; i < 3; i++) z[i] = back[i] - x[i] * xz - y[i] * yz;
  unit(z);
}

void cam_look(M m, int p, double out[3]) {
  float x[3], y[3], z[3];
  cam_axes(m, p, x, y, z);
  for (int i = 0; i < 3; i++) out[i] = -z[i];
}

void body_forward(M m, int p, double out[3]) {
  sync_basis(m, p);
  out[0] = -m.basis(p)[1];
  out[1] = 0.0;
  out[2] = -m.basis(p)[3];
}

void shape_offset(float yaw, double out[3]) {
  float s = sinf(yaw), c = cosf(yaw);
  float ox = (float)SHAPE_OFFSET[0], oy = (float)SHAPE_OFFSET[1], oz = (float)SHAPE_OFFSET[2];
  out[0] = (float)(ox * c + oz * s);
  out[1] = oy;
  out[2] = (float)(-ox * s + oz * c);
}

void camera_basis(float yaw, float pitch, double right[3], double up[3], double back[3]) {
  float sy = sinf(yaw), cy = cosf(yaw), sp = sinf(pitch), cp = cosf(pitch);
  right[0] = cy;
  right[1] = 0.0;
  right[2] = -sy;
  up[0] = (float)(sy * sp);
  up[1] = cp;
  up[2] = (float)(cy * sp);
  back[0] = (float)(sy * cp);
  back[1] = -sp;
  back[2] = (float)(cy * cp);
}

void look_dir(float yaw, float pitch, double out[3]) {
  double r[3], u[3], b[3];
  camera_basis(yaw, pitch, r, u, b);
  out[0] = -b[0];
  out[1] = -b[1];
  out[2] = -b[2];
}

double piece_hit(M m, int s, const double origin[3], const double d[3]) {
  int kind = (int)m.kind(s);
  if (kind == EMPTY) return INF;
  const i64* c = m.cell(s);
  double o[3] = {origin[0] - (double)c[0], origin[1] - (double)c[1], origin[2] - (double)c[2]};
  bool ramp = kind == RAMP;
  double ex = 0.0, ez = 0.0;
  if (ramp) {
    ex = AXES[m.rdir(s)][0];
    ez = AXES[m.rdir(s)][1];
  }
  double wx = ramp ? -ez : 0.0, wz = ramp ? ex : 1.0;
  double n[6][3] = {
      {ramp ? ex * R_HALF : 1.0, ramp ? R_HALF : 0.0, ramp ? ez * R_HALF : 0.0},  // the ends: square to a ramp's slope
      {ramp ? -ex * R_HALF : -1.0, ramp ? -R_HALF : 0.0, ramp ? -ez * R_HALF : 0.0},
      {wx, 0.0, wz},
      {-wx, 0.0, -wz},
      {ramp ? -ex * R_HALF : 0.0, ramp ? R_HALF : 1.0, ramp ? -ez * R_HALF : 0.0},
      {0, 0, 0},
  };
  for (int i = 0; i < 3; i++) n[5][i] = -n[4][i];
  double off[6] = {ramp ? 0.5 * R_HALF : 0.5, ramp ? 1.5 * R_HALF : 0.5, 0.5, 0.5, ramp ? -0.5 * R_HALF : 0.0,
                   ramp ? (0.5 + FLOOR_THICKNESS) * R_HALF : FLOOR_THICKNESS};
  double t_enter = -INF, t_exit = INF;
  bool parallel_out = false, inside = true;
  for (int i = 0; i < 6; i++) {
    double no = n[i][0] * o[0] + n[i][1] * o[1] + n[i][2] * o[2] - off[i];
    double nd = n[i][0] * d[0] + n[i][1] * d[1] + n[i][2] * d[2];
    if (no > 0) inside = false;
    if (fabs(nd) < 1e-12) {
      if (no > 0) parallel_out = true;
      continue;
    }
    double t = -no / nd;
    if (nd < 0) {
      if (t > t_enter) t_enter = t;
    } else if (t < t_exit) {
      t_exit = t;
    }
  }
  if (inside) return t_exit < INF ? t_exit : INF;
  if (t_enter <= t_exit && t_enter >= 0 && !parallel_out) return t_enter;
  return INF;
}

double cylinder_hit(const double center[3], const double origin[3], const double d[3]) {
  const double r = RADIUS, hh = HALF_HEIGHT;
  double o[3] = {origin[0] - center[0], origin[1] - center[1], origin[2] - center[2]};
  if (o[0] * o[0] + o[2] * o[2] <= r * r && fabs(o[1]) <= hh) return 0.0;
  double a = d[0] * d[0] + d[2] * d[2];
  double b = 2 * (o[0] * d[0] + o[2] * d[2]);
  double c = o[0] * o[0] + o[2] * o[2] - r * r;
  double disc = b * b - 4 * a * c;
  double sq = sqrt(disc > 0 ? disc : 0.0);
  double t_side = (-b - sq) / (2 * a > 1e-12 ? 2 * a : 1e-12);
  double y_side = o[1] + d[1] * t_side;
  double best = INF;
  if (disc >= 0 && a > 1e-12 && t_side >= 0 && fabs(y_side) <= hh) best = t_side;
  for (int k = 0; k < 2; k++) {
    double cap = k == 0 ? hh : -hh;
    double dy = d[1];
    if (fabs(dy) < 1e-12) continue;
    double t_cap = (cap - o[1]) / dy;
    double px = o[0] + d[0] * t_cap, pz = o[2] + d[2] * t_cap;
    if (t_cap >= 0 && px * px + pz * pz <= r * r && t_cap < best) best = t_cap;
  }
  return best;
}

// Can a piece in slot s be touched by o + t d, t in [0, tmax]? A cheap box test
// around the piece's cell (pieces fit in their cell's unit cube, ramps one below).
static inline bool maybe_near(M m, int s, const double o[3], const double d[3], double tmax) {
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

int first_piece(M m, const double o[3], const double d[3], double length, double* dist) {
  const int16_t* slots;
  int n = world_ordered(m, &slots);
  double best = INF;
  int idx = -1;
  for (int i = 0; i < n; i++) {
    int s = slots[i];
    if (!maybe_near(m, s, o, d, length + 1e-6)) continue;
    double t = piece_hit(m, s, o, d);
    if (t < best) {
      best = t;
      idx = s;
    }
  }
  if (dist) *dist = best;
  return best <= length ? idx : -1;
}

double nearest_piece_t(M m, const double o[3], const double d[3]) {
  const int16_t* slots;
  int n = world_ordered(m, &slots);
  double best = INF;
  for (int i = 0; i < n; i++) {
    double t = piece_hit(m, slots[i], o, d);
    if (t < best) best = t;
  }
  const Box* walls;
  int count = walls_of(m, &walls);
  for (int i = 0; i < count; i++) best = fmin(best, box_hit(walls[i], o, d, nullptr));
  return best;
}

bool segment_clear(M m, const double a[3], const double b[3]) {
  double d[3] = {b[0] - a[0], b[1] - a[1], b[2] - a[2]};
  const int16_t* slots;
  int n = world_ordered(m, &slots);
  for (int i = 0; i < n; i++) {
    int s = slots[i];
    if (!maybe_near(m, s, a, d, 1.0 + 1e-6)) continue;
    if (piece_hit(m, s, a, d) <= 1.0) return false;
  }
  const Box* walls;
  int count = walls_of(m, &walls);
  for (int i = 0; i < count; i++)
    if (box_hit(walls[i], a, d, nullptr) <= 1.0) return false;
  return true;
}

}  // namespace irr
