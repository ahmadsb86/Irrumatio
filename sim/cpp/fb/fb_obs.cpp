// The free bot's observation and action masks for one player row: a flat
// vector (self, plan, opponent as remembered, score), a local voxel grid
// around the cell under its feet and a column map of the whole arena, all
// mirrored for player 1 so both sides play toward +x. The opponent is only
// known through sight memory (mem_*: last seen spot and age), like a client.
#include <cmath>

#include "fb.h"

namespace irr {
namespace fb {

static inline float clampf(float v, float lo, float hi) { return v < lo ? lo : (v > hi ? hi : v); }

// Mirrored ramp axis: AXES {+x, -x, +z, -z} swap pairwise under a 180 degree turn.
static inline int mirror_rdir(int rdir, int p) { return p == 0 ? rdir : rdir ^ 1; }

static void flat_obs(M m, const FB& fb, int e, int p, const Row& r, float* o) {
  int q = 1 - p, s = sgn(p);
  const float* pos = m.pos(p);
  const float* vel = m.vel(p);
  float yaw = m.yaw(p) + (p == 0 ? 0.0f : (float)PI);
  int n = 0;
  auto put = [&](float v) { o[n++] = v; };
  // Me.
  put(mirror_x(pos[0], p) / (float)LAST);
  put((pos[1] - (float)LINE_Y) / 5.0f);
  put(s * pos[2] / 5.0f);
  put(s * vel[0] / 8.0f);
  put(vel[1] / 8.0f);
  put(s * vel[2] / 8.0f);
  put(std::sin(yaw));
  put(std::cos(yaw));
  put(m.pitch(p));
  put(m.health(p) / (float)MAX_HEALTH);
  put((float)m.stun_left(p));
  put((float)m.stun_heavy(p));
  for (int k = 0; k < 4; k++) put(m.item(p) == k ? 1.0f : 0.0f);
  put((float)m.has_bat(p));
  put((float)m.smoke_left(p) / (float)SMOKE_PER_LIFE);
  put((float)m.impulse_left(p) / (float)IMPULSE_PER_LIFE);
  bool charging = m.charge_time(p) >= 0;
  put(charging ? 1.0f : 0.0f);
  put(charging ? (float)(m.charge_time(p) / MAX_CHARGE_TIME) : 0.0f);
  for (int k = 0; k < 4; k++) put(charging && m.charge_item(p) == k ? 1.0f : 0.0f);
  put((float)m.w_quota(p) / (float)PLAYER_SHARE);
  put((float)m.w_quota(q) / (float)PLAYER_SHARE);
  put((float)m.on_floor(p));
  put(clampf((float)m.grounded(p), 0.0f, 1.0f));
  put((float)m.can_attack(p));
  put((float)(m.respawn_left(p) / RESPAWN_DELAY));
  put((float)m.pending(p));
  put(m.kb_timer(p) > 0 ? 1.0f : 0.0f);
  // My plan.
  i64 c[3];
  feet_cell(pos, c);
  put((float)r.has_tgt);
  put(r.has_tgt ? s * (float)(r.tgt[0] - c[0]) / 8.0f : 0.0f);
  put(r.has_tgt ? (float)(r.tgt[1] - c[1]) / 4.0f : 0.0f);
  put(r.has_tgt ? s * (float)(r.tgt[2] - c[2]) / 8.0f : 0.0f);
  put((float)r.goal_is_tgt);
  // The opponent as I remember it.
  const float* op = m.mem_pos(p);
  const float* ov = m.mem_vel(p);
  float age = m.mem_age(p);
  put((float)m.mem_seen(p));
  put(clampf(age / 5.0f, 0.0f, 2.0f));
  float d[3] = {op[0] - pos[0], op[1] - pos[1], op[2] - pos[2]};
  float fx = -std::sin(m.yaw(p)), fz = -std::cos(m.yaw(p)), rx = std::cos(m.yaw(p)), rz = -std::sin(m.yaw(p));
  put((d[0] * fx + d[2] * fz) / 10.0f);
  put((d[0] * rx + d[2] * rz) / 10.0f);
  put(d[1] / 5.0f);
  float dist = std::sqrt(d[0] * d[0] + d[1] * d[1] + d[2] * d[2]);
  put(dist / 20.0f);
  // Where the crosshair is from them: the turn that would point at them.
  double eye[3];
  cam_pos(m, p, eye);
  float t[3] = {op[0] - (float)eye[0], op[1] + (float)SHAPE_OFFSET[1] - (float)eye[1], op[2] - (float)eye[2]};
  float want_yaw = std::atan2(-t[0], -t[2]);
  float h = std::sqrt(t[0] * t[0] + t[2] * t[2]);
  float want_pitch = std::atan2(t[1], h < 1e-4f ? 1e-4f : h);
  float ey = wrapf(want_yaw - m.yaw(p));
  put(std::sin(ey));
  put(std::cos(ey));
  put(want_pitch - m.pitch(p));
  float oyaw = wrapf(m.mem_yaw(p) - m.yaw(p));
  put(std::sin(oyaw));
  put(std::cos(oyaw));
  put((ov[0] * fx + ov[2] * fz) / 8.0f);
  put((ov[0] * rx + ov[2] * rz) / 8.0f);
  put(ov[1] / 8.0f);
  put(mirror_x(op[0], p) / (float)LAST);
  put((op[1] - (float)LINE_Y) / 5.0f);
  put(s * op[2] / 5.0f);
  put(m.health(q) / (float)MAX_HEALTH);
  put((float)(m.respawn_left(q) / RESPAWN_DELAY));
  put((float)m.stun_left(q));
  put((float)m.has_bat(q));
  // Score and time.
  const Env& ev = fb.envs[e];
  float target = (float)fb.cfg.target_points;
  put((float)m.points(p) / target);
  put((float)m.points(q) / target);
  put(target / 7.0f);
  put((float)ev.ticks / (float)(fb.cfg.max_seconds * TICKS_PER_SECOND));
  // My own thrown bat and grenades in flight.
  put((float)m.bat_fly(p));
  put((float)m.bat_fly(q));
  put((float)(m.gren_fly(q, 0) || m.gren_fly(q, 1)));
  while (n < FLAT) put(0.0f);
}

static void local_obs(M m, int p, const Row& r, u8* g) {
  int q = 1 - p, s = sgn(p);
  for (int i = 0; i < LOCAL; i++) g[i] = 0;
  i64 c[3];
  feet_cell(m.pos(p), c);
  auto idx = [&](i64 wx, i64 wy, i64 wz, int* out) {
    i64 lx = s * (wx - c[0]) - LX0, ly = (wy - c[1]) - LY0, lz = s * (wz - c[2]) - LZ0;
    if (lx < 0 || lx >= LXN || ly < 0 || ly >= LYN || lz < 0 || lz >= LZN) return false;
    *out = (int)((lx * LYN + ly) * LZN + lz);
    return true;
  };
  int k;
  for (int sl = 0; sl < m.b->P; sl++) {
    i64 kind = m.kind(sl);
    if (kind == EMPTY) continue;
    const i64* w = m.cell(sl);
    if (!idx(w[0], w[1], w[2], &k)) continue;
    if (kind == FLOOR)
      g[0 * LCELLS + k] = 1;
    else
      g[(1 + mirror_rdir((int)m.rdir(sl), p)) * LCELLS + k] = 1;
    if (m.owner(sl) == p + 1) g[5 * LCELLS + k] = 1;
    if (m.owner(sl) == q + 1) g[6 * LCELLS + k] = 1;
    if (m.damaged(sl)) g[7 * LCELLS + k] = 1;
  }
  for (int cl = 0; cl < CLOUDS; cl++) {
    if (!m.cloud_on(cl)) continue;
    const i64* b = m.cloud_base(cl);
    if (idx(b[0], b[1], b[2], &k)) g[8 * LCELLS + k] = 1;
  }
  for (int u = 0; u < NW; u++) {
    if (r.from_me[u] == FAR) continue;
    int x = u / (NY * NZ), y = (u / NZ) % NY, z = u % NZ;
    if (idx(x + r.origin[0], y + r.origin[1], z + r.origin[2], &k)) g[9 * LCELLS + k] = 1;
  }
  i64 oc[3];
  feet_cell(m.mem_pos(p), oc);
  if (idx(oc[0], oc[1], oc[2], &k)) g[10 * LCELLS + k] = m.mem_seen(p) ? 2 : 1;
}

static void arena_obs(M m, int p, u8* a) {
  int q = 1 - p, s = sgn(p);
  for (int i = 0; i < ARENA; i++) a[i] = 0;
  auto col = [&](float wx, float wz, int* out) {
    long x = std::lround(mirror_x(wx, p)) - AX0, z = std::lround(s * wz) - AZ0;
    if (x < 0 || x >= AXN || z < 0 || z >= AZN) return false;
    *out = (int)(x * AZN + z);
    return true;
  };
  int k;
  for (int sl = 0; sl < m.b->P; sl++) {
    if (m.kind(sl) == EMPTY) continue;
    const i64* w = m.cell(sl);
    if (!col((float)w[0], (float)w[2], &k)) continue;
    bool mine = m.owner(sl) == p + 1;
    u8 hgt = (u8)std::max<i64>(1, std::min<i64>(255, (w[1] - LINE_Y + 4) * 16));
    int ch = mine ? 0 : 1;
    if (hgt > a[ch * ACELLS + k]) a[ch * ACELLS + k] = hgt;
    a[(mine ? 2 : 3) * ACELLS + k] = 1;
  }
  if (col(m.pos(p)[0], m.pos(p)[2], &k)) a[4 * ACELLS + k] = 1;
  if (col(m.mem_pos(p)[0], m.mem_pos(p)[2], &k)) a[5 * ACELLS + k] = m.mem_seen(p) ? 2 : 1;
  (void)q;
}

static void masks(M m, const Row& r, int p, u8* mk) {
  for (int i = 0; i < MASK_SIZE; i++) mk[i] = 1;
  bool frozen = m.respawn_left(p) > 0.0;
  u8* act = mk + N_MOVE + N_TDX + N_TDZ + N_TDY + N_YAW + N_PITCH;
  u8* bld = act + N_ACT;
  if (!r.has_tgt) mk[MV_KEEP] = 0;  // nothing to keep going to: "stop" covers it
  bool stunned = m.stun_left(p) > 0;
  bool hstun = heavy_stunned(m, p);
  bool charging = m.charge_time(p) >= 0;
  bool ready = m.can_attack(p) && !hstun;
  act[A_LIGHT] = ready && !charging;
  act[A_HEAVY] = ready && !charging;
  act[A_BAT] = m.has_bat(p) && !charging && !hstun;
  act[A_SMOKE] = m.smoke_left(p) > 0 && !charging && !hstun;
  act[A_DROP] = m.smoke_left(p) > 0 && !charging && !hstun;
  act[A_IMPULSE] = m.impulse_left(p) > 0 && !charging && !hstun;
  act[A_RELEASE] = charging;
  bool any_build = false;
  for (int b = 0; b < N_BUILD; b++) {
    i64 cell[3];
    float pt[3];
    build_target(m, p, b, cell, pt);
    bool ok = world_find(m, cell[0], cell[1], cell[2]) < 0 && m.w_quota(p) >= build_cost(cell[1]);
    bld[b] = ok;
    any_build = any_build || ok;
  }
  act[A_BUILD] = any_build && !stunned && m.on_floor(p);
  if (!any_build) bld[0] = 1;  // keep one choice so the head stays valid
  if (frozen) {
    for (int i = 1; i < N_ACT; i++) act[i] = 0;
    mk[MV_GOTO] = mk[MV_JUMP] = 0;
    mk[MV_KEEP] = 0;
    mk[MV_STOP] = 1;
  }
}

void observe(M m, FB& fb, int e, int p, float* flat, u8* local, u8* arena, u8* mask) {
  Row& r = fb.rows[e * 2 + p];
  nav_plan(m, r, p);  // reachability and the plan's state from where I stand now
  flat_obs(m, fb, e, p, r, flat);
  local_obs(m, p, r, local);
  arena_obs(m, p, arena);
  masks(m, r, p, mask);
}

}  // namespace fb
}  // namespace irr
