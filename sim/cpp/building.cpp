// Building: the build ray, the client's placement, holding a button down and the
// server's checks (building/build_controller.gd, player._build_now,
// request_floor / request_ramp). The aim itself is in building_aim.cpp.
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

// BuildRayCast's own physics frame: it runs after its player's, so whoever reads it
// sees where the crosshair was at the end of the last tick.
void update_build_ray(M m, int p) {
  double cam[3], d[3], dist;
  cam_pos(m, p, cam);
  cam_look(m, p, d);
  int s = ray_first_piece(m, cam, d, BUILD_REACH, false, &dist);
  m.ray_kind(p) = s >= 0 ? 1 : (s == WALL ? 2 : 0);
  if (s == -1) return;
  for (int k = 0; k < 3; k++) {
    m.ray_point(p)[k] = f32(cam[k] + d[k] * dist);
    m.ray_cell(p)[k] = s >= 0 ? m.cell(s)[k] : 0;
  }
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

// The kind standing at a cell; with p >= 0, p's unanswered builds count too.
static int look_up(M m, int p, i64 x, i64 y, i64 z, int* rdir) {
  int s = world_find(m, x, y, z);
  if (s >= 0) {
    if (rdir) *rdir = (int)m.rdir(s);
    return (int)m.kind(s);
  }
  for (int k = 0; p >= 0 && k < PENDING; k++) {
    const i64* c = m.pend_cell(p) + k * 3;
    if (m.pend_kind(p)[k] == EMPTY || c[0] != x || c[1] != y || c[2] != z) continue;
    if (rdir) *rdir = (int)m.pend_rdir(p)[k];
    return (int)m.pend_kind(p)[k];
  }
  return EMPTY;
}

bool is_taken(M m, int p, i64 x, i64 y, i64 z) { return look_up(m, p, x, y, z, nullptr) != EMPTY; }

static bool has(M m, int p, i64 x, i64 y, i64 z, int kind, int rdir) {
  int r = 0;
  return look_up(m, p, x, y, z, &r) == kind && (kind != RAMP || r == rdir);
}

// PlacementRules.is_allowed: the cell is free, in the height limit, and a
// neighbouring piece's connection rule offers it. Looked up from the cell instead
// of scanning pieces: every rule's source is next to the cell.
static bool is_allowed(M m, int p, int build, const i64 c[3], const float f[3]) {
  i64 x = c[0], y = c[1], z = c[2];
  if (is_taken(m, p, x, y, z)) return false;
  if ((build == RAMP ? y - 1 : y) < LINE_Y || y > LINE_Y + BUILD_LEVELS) return false;
  if (build == FLOOR) {
    for (int a = 0; a < 4; a++) {
      i64 ex = AXES[a][0], ez = AXES[a][1];
      if (has(m, p, x - ex, y, z - ez, FLOOR, 0)) return true;     // next floor tile
      if (has(m, p, x - ex, y, z - ez, RAMP, a)) return true;      // a ramp's high end
      if (has(m, p, x + ex, y + 1, z + ez, RAMP, a)) return true;  // a ramp's low end
    }
    return false;
  }
  i64 fx = (i64)f[0], fz = (i64)f[2];
  if ((fx != 0) == (fz != 0)) return false;                        // not a grid axis
  int a = axis_index(f);
  return has(m, p, x, y - 1, z, FLOOR, 0) ||                       // standing on a floor
         has(m, p, x - fx, y - 1, z - fz, FLOOR, 0) ||             // foot on a floor's edge
         has(m, p, x - fx, y - 1, z - fz, RAMP, a) ||              // continue upward
         has(m, p, x + fx, y + 1, z + fz, RAMP, a);                // continue downward
}

struct Spot {
  bool found = false, inferred = false;
  float cell[3] = {0, 0, 0};
  float dir[3] = {0, 0, 0};
};

// camera.global_basis.z
static void eye_back(M m, int p, float out[3]) {
  double look[3];
  cam_look(m, p, look);
  for (int k = 0; k < 3; k++) out[k] = -(float)look[k];
}

// BuildController._forget_answered
static void forget_answered(M m, int p) {
  for (int k = 0; k < PENDING; k++) {
    const i64* c = m.pend_cell(p) + k * 3;
    if (m.pend_kind(p)[k] == EMPTY) continue;
    if (world_find(m, c[0], c[1], c[2]) >= 0 || now_ms(m) > m.pend_until(p)[k]) m.pend_kind(p)[k] = EMPTY;
  }
}

static bool can_pay(M m, int p) {
  forget_answered(m, p);
  i64 n = 1;
  for (int k = 0; k < PENDING; k++) n += m.pend_kind(p)[k] != EMPTY;
  return m.bricks(p) >= build_price(m) * n;
}

i64 purse(M m, int p) {
  i64 price = build_price(m);
  return price == 0 || m.bricks(p) / price > PURSE ? PURSE : m.bricks(p) / price;
}

// BuildController.placement_for
static Spot placement_for(M m, int p, int kind) {
  Spot r;
  double cam[3];
  cam_pos(m, p, cam);
  float back[3];
  eye_back(m, p, back);
  float o[3] = {(float)cam[0], (float)cam[1], (float)cam[2]};
  float full[3];
  for (int i = 0; i < 3; i++) full[i] = (o[i] + back[i] * (float)-BUILD_REACH) - o[i];
  float l2 = full[0] * full[0] + full[1] * full[1] + full[2] * full[2];
  float len = sqrtf(l2);
  double max_t = len;
  if (m.ray_kind(p) != 0) {
    const float* h = m.ray_point(p);
    float x = h[0] - o[0], y = h[1] - o[1], z = h[2] - o[2];
    max_t = fmin(max_t, (double)sqrtf(x * x + y * y + z * z));
  }
  float d[3] = {0, 0, 0};
  if (l2 != 0.0f)
    for (int i = 0; i < 3; i++) d[i] = full[i] / len;
  facing_of(m, p, r.dir);
  forget_answered(m, p);
  r.found = find_placement(m, p, kind, o, d, max_t, r.dir, r.cell, &r.inferred);
  if (!r.found || kind != RAMP) return r;
  // PlacementRules.ramp_behind, TeleportWorld.would_bury
  float ox = r.cell[0] - m.pos(p)[0], oz = r.cell[2] - m.pos(p)[2];
  if (ox * r.dir[0] + 0.0f * r.dir[1] + oz * r.dir[2] < 0.0f ||
      tp_at(m, (i64)r.cell[0], (i64)r.cell[1] - 1, (i64)r.cell[2]))
    r.found = false;
  return r;
}

// BuildController._path_placement with PlacementRules.floor_on_path: the first gap in
// the floor under the way a player is running.
static Spot path_placement(M m, int p) {
  const double MIN_SPEED = 1.0, MIN_LOOK = 0.5, STEP = 0.05;
  Spot r;
  if (m.last_build(p) != FLOOR) return r;
  double cam[3], fw[3];
  cam_pos(m, p, cam);
  body_forward(m, p, fw);
  const float eye[3] = {(float)cam[0], (float)cam[1], (float)cam[2]};
  const float* pos = m.pos(p);
  const float feet[3] = {pos[0], pos[1] - f32(0.3760095), pos[2]};
  float wx = m.vel(p)[0], wz = m.vel(p)[2];
  float speed = sqrtf(wx * wx + 0.0f + wz * wz);
  if ((double)speed < MIN_SPEED) return r;
  wx /= speed;
  wz /= speed;
  if ((double)(wx * (float)fw[0] + 0.0f + wz * (float)fw[2]) < MIN_LOOK) return r;
  i64 level = (i64)floor((double)feet[1] + STEP);
  i64 lx = llroundf(feet[0]), lz = llroundf(feet[2]);
  const int n = (int)ceil(BUILD_REACH / STEP);
  for (int i = 0; i < n; i++) {
    float ax = feet[0] + wx * f32(STEP) * (float)i, az = feet[2] + wz * f32(STEP) * (float)i;
    i64 x = llroundf(ax), z = llroundf(az);
    int here = look_up(m, p, x, level, z, nullptr);
    if (look_up(m, p, x, level + 1, z, nullptr) == RAMP || here == RAMP) return r;
    if (here == FLOOR) {
      lx = x;
      lz = z;
      continue;
    }
    if (x != lx && z != lz) {
      i64 straight = x;
      x = lx;
      if (is_taken(m, p, x, level, z)) x = straight;
    }
    const float cell[3] = {(float)x, (float)level, (float)z};
    float near[3];
    closest_on_floor(cell, eye, near);
    float dx = near[0] - eye[0], dy = near[1] - eye[1], dz = near[2] - eye[2];
    if ((double)sqrtf(dx * dx + dy * dy + dz * dz) > BUILD_REACH) return r;
    const i64 c[3] = {x, level, z};
    const float zero[3] = {0, 0, 0};
    r.found = is_allowed(m, p, FLOOR, c, zero);
    for (int k = 0; k < 3; k++) r.cell[k] = cell[k];
    return r;
  }
  return r;
}

// The server's request_floor / request_ramp.
static void request(M m, int p, int kind, const Spot& r) {
  if (m.stun_left(p) > 0.0) return;
  i64 c[3] = {llroundf(r.cell[0]), llroundf(r.cell[1]), llroundf(r.cell[2])};
  const float* pos = m.pos(p);
  float dx = (float)c[0] - pos[0], dy = (float)c[1] - pos[1], dz = (float)c[2] - pos[2];
  if (!((double)sqrtf(dx * dx + dy * dy + dz * dz) <= SERVER_REACH + BUILD_REACH_SLACK)) return;
  if (kind == RAMP && tp_at(m, c[0], c[1] - 1, c[2])) return;
  if (!is_allowed(m, -1, kind, c, r.dir)) return;
  i64 price = build_price(m);
  if (m.bricks(p) < price) return;
  if (!world_add(m, c[0], c[1], c[2], kind, kind == RAMP ? axis_index(r.dir) : 0, p + 1)) return;
  m.bricks(p) -= price;
  m.builds(p) += 1;
}

// player._build_now with BuildController.placement_to_build; `current` is the
// placement worked out this tick while a button is held.
static void build_now(M m, int p, int kind, const Spot* current) {
  equip(m, p, BUILD);
  if (m.stun_left(p) > 0.0) return;
  m.last_build(p) = kind;
  Spot r = current ? *current : placement_for(m, p, kind);
  if (!can_pay(m, p)) r.found = false;
  double cam[3];
  cam_pos(m, p, cam);
  float* eye = m.sent_eye(p);
  for (int k = 0; k < 3; k++) eye[k] = (float)cam[k];
  eye_back(m, p, eye + 3);
  m.sent_on(p) = r.found;
  if (!r.found) return;
  int slot = 0;
  for (int k = 0; k < PENDING; k++) {
    if (m.pend_kind(p)[k] == EMPTY) {
      slot = k;
      break;
    }
    if (m.pend_until(p)[k] < m.pend_until(p)[slot]) slot = k;
  }
  for (int k = 0; k < 3; k++) m.sent_cell(p)[k] = m.pend_cell(p)[slot * 3 + k] = (i64)r.cell[k];
  m.pend_kind(p)[slot] = kind;
  m.pend_rdir(p)[slot] = kind == RAMP ? axis_index(r.dir) : 0;
  m.pend_until(p)[slot] = now_ms(m) + PENDING_MS;
  request(m, p, kind, r);
}

void press_build(M m, int p, int kind) { build_now(m, p, kind, nullptr); }

// BuildController._ready_for_next
static bool ready_for_next(M m, int p, const Spot& current) {
  const i64* sent = m.sent_cell(p);
  if (current.found && (i64)current.cell[0] == sent[0] && (i64)current.cell[1] == sent[1] && (i64)current.cell[2] == sent[2])
    return true;
  double cam[3];
  float a[3];
  cam_pos(m, p, cam);
  eye_back(m, p, a);
  const float *eye = m.sent_eye(p), *b = eye + 3;
  float dx = eye[0] - (float)cam[0], dy = eye[1] - (float)cam[1], dz = eye[2] - (float)cam[2];
  if ((double)sqrtf(dx * dx + dy * dy + dz * dz) >= DRAG_MOVE) return true;
  float cx = a[1] * b[2] - a[2] * b[1], cy = a[2] * b[0] - a[0] * b[2], cz = a[0] * b[1] - a[1] * b[0];
  float turned = atan2f(sqrtf(cx * cx + cy * cy + cz * cz), a[0] * b[0] + a[1] * b[1] + a[2] * b[2]);
  return (double)turned >= DRAG_TURN_DEG * (3.14159265358979323846 / 180.0);
}

// BuildController.update_preview and drag_build_kind, then player._build_now.
void drag_build(M m, int p, i64 bits) {
  const bool tool = m.item(p) == BUILD;
  int kind = EMPTY;  // _held_kind
  if (bits & HOLD_FLOOR)
    kind = FLOOR;
  else if (bits & HOLD_RAMP)
    kind = RAMP;
  else if (tool && ((m.clicked(p) == RAMP && (bits & HOLD_RIGHT)) || (m.clicked(p) == FLOOR && (bits & HOLD_LEFT))))
    kind = (int)m.clicked(p);
  if (tool) forget_answered(m, p);
  if (kind == EMPTY || kind != m.last_build(p)) {
    m.sent_on(p) = 0;  // the outline is only for show then
    return;
  }
  if (!tool) return;
  Spot r = placement_for(m, p, kind);
  const bool dragging = m.sent_on(p) != 0;
  if (!r.found || (dragging && r.inferred)) {
    r = path_placement(m, p);
  } else if (dragging && !m.on_floor(p)) {
    Spot under = path_placement(m, p);  // in a hop the next landing comes before the crosshair
    if (under.found) r = under;
  }
  if (!r.found || !can_pay(m, p)) return;
  if (!dragging || ready_for_next(m, p, r)) build_now(m, p, kind, &r);
}

}  // namespace irr

// Test hook: where a press would build now. Flags: 1 found, 2 inferred.
extern "C" __declspec(dllexport) int irr_test_placement(irr::Batch* b, int e, int p, int kind, float* cell) {
  irr::Spot r = irr::placement_for(irr::M{b, e}, p, kind);
  for (int i = 0; i < 3; i++) cell[i] = r.cell[i];
  return (r.found ? 1 : 0) | (r.inferred ? 2 : 0);
}
