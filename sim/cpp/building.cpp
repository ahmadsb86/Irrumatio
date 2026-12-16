// Building: the build ray, the client's placement and the server's checks
// (match_actions.build_ray_lengths / _build, building.is_allowed / snap_axis;
// player._build_now, BuildController.placement_for, request_floor / _ramp).
// The aim itself is in building_aim.cpp.
#include "irr.h"

namespace irr {

// Spots the connection rules offer next to piece (key, kind, rdir) for a
// `build` piece facing `f` (building.candidates); returns how many (0..2).
int piece_candidates(int build, const float f[3], const float key[3], int kind, int rdir, float out[2][3]) {
  float e[3] = {0, 0, 0};
  if (kind == RAMP) {
    e[0] = (float)AXES[rdir][0];
    e[2] = (float)AXES[rdir][1];
  }
  int n = 0;
  auto put = [&](float x, float y, float z) {
    out[n][0] = x;
    out[n][1] = y;
    out[n][2] = z;
    n++;
  };
  if (build == FLOOR) {
    if (kind == FLOOR) return -1;  // the four axes: the caller expands them
    put(key[0] + e[0], key[1] + e[1], key[2] + e[2]);
    put(key[0] - e[0] - 0.0f, key[1] - e[1] - 1.0f, key[2] - e[2] - 0.0f);
  } else if (kind == FLOOR) {
    put(key[0] + 0.0f, key[1] + 1.0f, key[2] + 0.0f);
    put(key[0] + 0.0f + f[0], key[1] + 1.0f + f[1], key[2] + 0.0f + f[2]);
  } else {
    float same = fabsf(e[0] - f[0]) + fabsf(e[1] - f[1]) + fabsf(e[2] - f[2]);
    if (!(same < 1e-3f)) return 0;
    put(key[0] + e[0] + 0.0f, key[1] + e[1] + 1.0f, key[2] + e[2] + 0.0f);
    put(key[0] - e[0] - 0.0f, key[1] - e[1] - 1.0f, key[2] - e[2] - 0.0f);
  }
  return n;
}

double build_ray_length(M m, int p) {
  double cam[3], d[3], dist;
  cam_pos(m, p, cam);
  cam_look(m, p, d);
  int s = ray_first_piece(m, cam, d, BUILD_REACH, false, &dist);  // RayCast3D
  return s >= 0 ? (float)(dist < BUILD_REACH ? dist : BUILD_REACH) : (float)BUILD_REACH;
}

// PlacementRules.snap_axis of the body's forward vector (a grid axis).
static void facing_of(M m, int p, float f[3]) {
  double fw[3];
  body_forward(m, p, fw);
  float x = (float)fw[0], z = (float)fw[2];
  bool use_x = fabsf(x) > fabsf(z);
  auto sign = [](float v) { return v > 0.0f ? 1.0f : (v < 0.0f ? -1.0f : 0.0f); };
  f[0] = use_x ? sign(x) : 0.0f;
  f[1] = 0.0f;
  f[2] = use_x ? 0.0f : sign(z);
}

static int axis_index(const float f[3]) {
  return f[0] > 0.5f ? 0 : (f[0] < -0.5f ? 1 : (f[2] > 0.5f ? 2 : 3));
}

static bool has(M m, i64 x, i64 y, i64 z, int kind, int rdir) {
  int s = world_find(m, x, y, z);
  return s >= 0 && m.kind(s) == kind && (kind != RAMP || m.rdir(s) == rdir);
}

// building.is_allowed (server): the cell is free and a neighbouring piece's
// connection rule offers it. Looked up from the cell instead of scanning
// pieces: every rule's source is next to the cell (well inside its 3 m).
static bool is_allowed(M m, int build, const i64 c[3], const float f[3]) {
  i64 x = c[0], y = c[1], z = c[2];
  if (world_find(m, x, y, z) >= 0) return false;
  if (build == FLOOR) {
    for (int a = 0; a < 4; a++) {
      i64 ex = AXES[a][0], ez = AXES[a][1];
      if (has(m, x - ex, y, z - ez, FLOOR, 0)) return true;      // next floor tile
      if (has(m, x - ex, y, z - ez, RAMP, a)) return true;       // a ramp's high end
      if (has(m, x + ex, y + 1, z + ez, RAMP, a)) return true;   // a ramp's low end
    }
    return false;
  }
  i64 fx = (i64)f[0], fz = (i64)f[2];
  if (has(m, x, y - 1, z, FLOOR, 0)) return true;                // standing on a floor
  if (has(m, x - fx, y - 1, z - fz, FLOOR, 0)) return true;      // foot on a floor's edge
  if ((fx != 0) == (fz != 0)) return false;                      // not a grid axis
  int a = axis_index(f);
  if (has(m, x - fx, y - 1, z - fz, RAMP, a)) return true;       // continue upward
  if (has(m, x + fx, y + 1, z + fz, RAMP, a)) return true;       // continue downward
  return false;
}

struct BuildPlan {
  bool found = false, inferred = false, behind = false, allowed = false, ok = false, line = false;
  float cell[3] = {0, 0, 0};
  float facing[3] = {0, 0, 0};
};

// More pieces near the camera than the Python sim's NEAR_K (32 within
// NEAR_RADIUS) looks at: counted for comparison, the result is exact anyway.
static bool crowded(M m, const double cam[3]) {
  const int16_t* slots;
  int n = world_ordered(m, &slots), k = 0;
  for (int i = 0; i < n; i++) {
    const i64* c = m.cell(slots[i]);
    float drop = m.kind(slots[i]) == RAMP ? 0.55f : 0.05f;
    float dx = (float)c[0] - (float)cam[0], dy = ((float)c[1] - drop) - (float)cam[1], dz = (float)c[2] - (float)cam[2];
    if (dx * dx + dy * dy + dz * dz <= 36.0f) k++;
  }
  return k > 32;
}

static void plan_build(M m, int p, int kind, double ray_max, BuildPlan* r) {
  if (BUILD_NEEDS_GROUND && !(m.on_floor(p) && m.grounded(p) >= GROUND_TIME_TO_BUILD)) return;
  // BuildController.placement_for: the build ray from the camera, target
  // (0, 0, -BUILD_REACH) in its frame, cut short at the first piece it touches.
  double cam[3], look[3];
  cam_pos(m, p, cam);
  cam_look(m, p, look);  // syncs the body basis
  const float* bs = m.basis(p);
  float sp = sinf(m.pitch(p)), cp = cosf(m.pitch(p));
  float back[3] = {bs[1] * cp, -sp, bs[3] * cp};  // camera.global_basis.z
  float o[3] = {(float)cam[0], (float)cam[1], (float)cam[2]};
  float full[3];
  for (int i = 0; i < 3; i++) full[i] = (o[i] + back[i] * (float)-BUILD_REACH) - o[i];
  float l2 = full[0] * full[0] + full[1] * full[1] + full[2] * full[2];
  float len = sqrtf(l2);
  double max_t = len;
  if (ray_max < BUILD_REACH && ray_max < max_t) max_t = ray_max;
  float d[3] = {0, 0, 0};
  if (l2 != 0.0f)
    for (int i = 0; i < 3; i++) d[i] = full[i] / len;
  facing_of(m, p, r->facing);
  if (crowded(m, cam)) m.near_overflow(p) += 1;
  r->found = find_placement(m, kind, o, d, max_t, r->facing, r->cell, &r->inferred);
  if (!r->found) return;
  const float* pos = m.pos(p);
  const float* f = r->facing;
  // PlacementRules.ramp_behind: never a ramp whose centre is behind the feet.
  float ox = r->cell[0] - pos[0], oz = r->cell[2] - pos[2];
  r->behind = kind == RAMP && ox * f[0] + 0.0f * f[1] + oz * f[2] < 0.0f;
  // Server: request_floor / request_ramp.
  i64 c[3] = {(i64)nearbyintf(r->cell[0]), (i64)nearbyintf(r->cell[1]), (i64)nearbyintf(r->cell[2])};
  float dx = (float)c[0] - pos[0], dy = (float)c[1] - pos[1], dz = (float)c[2] - pos[2];
  bool in_reach = (double)sqrtf(dx * dx + dy * dy + dz * dz) <= SERVER_REACH + BUILD_REACH_SLACK;
  r->line = seed_cell(m.b->line, c[0], c[1], c[2]);  // rebuilding the start is free
  bool quota_ok = r->line || m.w_quota(p) >= build_cost(c[1]);
  float zero[3] = {0, 0, 0};
  r->allowed = is_allowed(m, kind, c, kind == RAMP ? f : zero);
  r->ok = !r->behind && in_reach && quota_ok && r->allowed && !(m.stun_left(p) > 0);
}

void do_build(M m, int p, int kind, double ray_max) {
  BuildPlan r;
  plan_build(m, p, kind, ray_max, &r);
  if (!r.ok) return;
  int rdir = kind == RAMP ? axis_index(r.facing) : 0;
  // Rebuilding the line is free and unowned (BuildWorld.add_piece).
  world_add(m, (i64)nearbyintf(r.cell[0]), (i64)nearbyintf(r.cell[1]), (i64)nearbyintf(r.cell[2]), kind, rdir,
            r.line ? 0 : p + 1);
}

}  // namespace irr

// Test hooks (sim/test_native_build.py). A build press's placement and checks
// without building; flags: 1 found, 2 inferred, 4 behind, 8 allowed, 16 ok.
extern "C" __declspec(dllexport) int irr_test_plan_build(irr::Batch* b, int e, int p, int kind, double ray_max,
                                                         float* cell) {
  irr::BuildPlan r;
  irr::plan_build(irr::M{b, e}, p, kind, ray_max, &r);
  for (int i = 0; i < 3; i++) cell[i] = r.cell[i];
  return (r.found ? 1 : 0) | (r.inferred ? 2 : 0) | (r.behind ? 4 : 0) | (r.allowed ? 8 : 0) | (r.ok ? 16 : 0);
}

extern "C" __declspec(dllexport) void irr_test_do_build(irr::Batch* b, int e, int p, int kind, double ray_max) {
  irr::do_build(irr::M{b, e}, p, kind, ray_max);
}
