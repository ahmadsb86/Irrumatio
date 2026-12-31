// Bat swings (match_actions._swing, sim/combat.py: MeleeHitArea and
// player.gd's perform_attack_attempt / handle_hit / request_deletion). A swing
// hits the opponent when any of the 11 x 7 rays through the centre-screen box
// reaches it before a piece; otherwise it hits the piece at the crosshair.
// Camera vectors are float32 (the game's transforms); ray maths is double.
#include "irr.h"

namespace irr {

namespace {

struct Grid {
  float sx[HIT_COLS * HIT_ROWS], sy[HIT_COLS * HIT_ROWS];
  Grid() {
    int i = 0;
    for (int row = 0; row < HIT_ROWS; row++)
      for (int col = 0; col < HIT_COLS; col++, i++) {
        sx[i] = (float)(-HIT_BOX_W / 2 + HIT_BOX_W * col / (HIT_COLS - 1));
        sy[i] = (float)(-HIT_BOX_H / 2 + HIT_BOX_H * row / (HIT_ROWS - 1));
      }
  }
};
const Grid GRID;

struct Swing {
  bool targeted = false, lands = false;
  float push[3] = {0, 0, 0};
};

// Where the physics server has the body (as of its last step) + its collision
// shape's offset.
void target_center(M m, int q, double out[3]) {
  const float* b = m.body_basis(q);
  const float* pos = m.body_pos(q);
  float ox = (float)SHAPE_OFFSET[0], oy = (float)SHAPE_OFFSET[1], oz = (float)SHAPE_OFFSET[2];
  out[0] = (float)(pos[0] + (b[0] * ox + b[1] * oz));
  out[1] = (float)(pos[1] + oy);
  out[2] = (float)(pos[2] + (b[2] * ox + b[3] * oz));
}

// combat.swing_hits: a ray reaches the target's cylinder within HIT_RANGE before
// any piece, and the body axis at that height is in clear view.
bool swing_hits(M m, int p, int q, const double cam[3]) {
  if (m.respawn_left(q) > 0.0) return false;  // RemotePresence: nobody hits a player that is not there
  double look[3];
  cam_look(m, p, look);  // syncs the basis
  const float* b = m.basis(p);
  float sp = sinf(m.pitch(p)), cp = cosf(m.pitch(p));
  float right[3] = {b[0], 0.0f, b[2]}, up[3] = {b[1] * sp, cp, b[3] * sp}, back[3] = {b[1] * cp, -sp, b[3] * cp};
  float tan_h = tanf(m.fov(p) * (float)(3.14159265358979323846 / 180.0) * 0.5f);
  double center[3];
  target_center(m, q, center);
  const float* tpos = m.pos(q);
  float lo = tpos[1] + (float)CORE_BOTTOM, hi = tpos[1] + (float)CORE_TOP;
  for (int r = 0; r < HIT_COLS * HIT_ROWS; r++) {
    float lx = 2.0f * GRID.sx[r] * tan_h, ly = -2.0f * GRID.sy[r] * tan_h, lz = -1.0f;
    float n = sqrtf(lx * lx + ly * ly + lz * lz);
    lx /= n;
    ly /= n;
    lz /= n;
    double d[3];
    for (int i = 0; i < 3; i++) d[i] = (float)((float)(lx * right[i] + ly * up[i]) + lz * back[i]);
    double t = cylinder_hit(center, cam, d);
    if (!(t <= HIT_RANGE)) continue;
    double t_piece;
    ray_first_piece(m, cam, d, t, true, &t_piece);  // the swing's rays hit from inside
    if (!(t < t_piece)) continue;
    float y = (float)(cam[1] + d[1] * t);
    y = y < lo ? lo : (y > hi ? hi : y);
    double core[3] = {tpos[0], y, tpos[2]};
    if (ray_clear(m, cam, core)) return true;
  }
  return false;
}

// MeleeHitArea.server_sight_ok: the feet, middle or head of the target's body
// axis is in clear view of the camera.
bool sight_ok(M m, const double cam[3], const float tpos[3]) {
  for (int k = 0; k < 3; k++) {
    float y = (float)(CORE_BOTTOM + (CORE_TOP - CORE_BOTTOM) * (0.5 * k));
    double at[3] = {tpos[0], (float)(tpos[1] + y), tpos[2]};
    if (ray_clear(m, cam, at)) return true;
  }
  return false;
}

// MeleeHitArea.server_facing_ok (the attacker's yaw as last reported).
bool facing_ok(const float pos[3], float yaw, const float tpos[3]) {
  float tx = tpos[0] - pos[0], tz = tpos[2] - pos[2];
  float len = sqrtf(tx * tx + tz * tz);
  float fx = -sinf(yaw), fz = -cosf(yaw);
  float angle = atan2f(fabsf(fz * tx - fx * tz), fx * tx + fz * tz);
  return (double)len < SERVER_POINT_BLANK || (double)angle <= SERVER_MAX_HIT_ANGLE;
}

// MeleeHitArea.knockback_for: away from the attacker, lifted a bit.
void knockback_for(M m, int p, const float tpos[3], float out[3]) {
  const float* pos = m.pos(p);
  float a[3] = {tpos[0] - pos[0], 0.0f, tpos[2] - pos[2]};
  if (sqrtf(a[0] * a[0] + a[2] * a[2]) < 0.01f) {
    double fw[3];
    body_forward(m, p, fw);
    a[0] = (float)fw[0];
    a[2] = (float)fw[2];
  }
  float n = sqrtf(a[0] * a[0] + a[1] * a[1] + a[2] * a[2]);
  n = n > 1e-30f ? n : 1e-30f;
  float v[3] = {a[0] / n, a[1] / n + (float)KNOCKBACK_LIFT, a[2] / n};
  float vn = sqrtf(v[0] * v[0] + v[1] * v[1] + v[2] * v[2]);
  for (int i = 0; i < 3; i++) out[i] = v[i] / vn * (float)KNOCKBACK_STRENGTH;
}

// The swing as the server sees it; `apply` also lands it (or breaks a piece).
void swing(M m, int p, bool heavy, bool apply, Swing* r) {
  int q = 1 - p;
  double cam[3];
  cam_pos(m, p, cam);
  const float* pos = m.pos(p);
  const float* tpos = m.pos(q);
  r->targeted = swing_hits(m, p, q, cam);
  bool can_hit = !heavy_stunned(m, p);
  if (r->targeted) {
    float dx = pos[0] - tpos[0], dy = pos[1] - tpos[1], dz = pos[2] - tpos[2];
    bool in_reach = sqrtf(dx * dx + dy * dy + dz * dz) <= (float)SERVER_REACH;
    r->lands = can_hit && in_reach && facing_ok(pos, m.sync_yaw(p), tpos) && !m.pending(q) && sight_ok(m, cam, tpos);
    if (!r->lands) return;
    knockback_for(m, p, tpos, r->push);
    if (!apply) return;
    apply_hit(m, p, q, r->push, m.has_bat(p) ? HIT_DAMAGE : FIST_DAMAGE, heavy);
    return;
  }
  // No player in the box: the piece at the crosshair (request_deletion).
  double look[3], dist;
  cam_look(m, p, look);
  int s = ray_first_piece(m, cam, look, BREAK_RANGE, false, &dist);
  if (s < 0 || !can_hit) return;
  const i64* c = m.cell(s);
  float dx = pos[0] - (float)c[0], dy = pos[1] - (float)c[1], dz = pos[2] - (float)c[2];
  bool near = sqrtf(dx * dx + dy * dy + dz * dz) <= (float)(SERVER_REACH + BUILD_REACH_SLACK);
  if (near && apply) world_hit(m, c[0], c[1], c[2], heavy, p + 1);
}

}  // namespace

void try_swing(M m, int p, bool heavy) {
  if (charging(m, p) || heavy_stunned(m, p)) return;
  if (m.can_attack(p)) {
    do_swing(m, p, heavy);
  } else if (m.b->bhop && m.cd_ends_ms(p) - now_ms(m) <= SWING_BUFFER_MS) {
    m.swing_kept(p) = 1;
    m.kept_heavy(p) = heavy;
    m.kept_item(p) = m.item(p);
  }
}

bool may_swing_kept(M m, int p) {
  return m.swing_kept(p) && m.respawn_left(p) <= 0.0 && m.item(p) == m.kept_item(p) && !charging(m, p) &&
         !heavy_stunned(m, p);
}

void do_swing(M m, int p, bool heavy) {
  m.can_attack(p) = 0;
  m.swing_kept(p) = 0;
  m.cooldown(p) = heavy ? HEAVY_COOLDOWN : LIGHT_COOLDOWN;
  m.cool_seq(p) = ++m.seq();
  m.cd_ends_ms(p) = now_ms(m) + (heavy ? 750 : 400);
  Swing r;
  swing(m, p, heavy, true, &r);
}

}  // namespace irr

// Test hooks (sim/test_native_build.py): a swing's verdict without applying it
// (flags: 1 targeted, 2 lands; push = the knockback before the
// health multiplier), and a whole swing.
extern "C" __declspec(dllexport) int irr_test_plan_swing(irr::Batch* b, int e, int p, int heavy, float* push) {
  irr::Swing r;
  irr::M m{b, e};
  irr::swing(m, p, heavy != 0, false, &r);
  for (int i = 0; i < 3; i++) push[i] = r.push[i];
  return (r.targeted ? 1 : 0) | (r.lands ? 2 : 0);
}

extern "C" __declspec(dllexport) void irr_test_do_swing(irr::Batch* b, int e, int p, int heavy) {
  irr::do_swing(irr::M{b, e}, p, heavy != 0);
}
