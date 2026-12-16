// rl/mobs.py: what a macro player sees, in its own mirrored frame. Layout
// [flat | grid | arena | mask], OBS_SIZE floats per row.
#include "rl.h"

namespace irr {
namespace rl {

static const float LAST_X = (float)(LINE_LENGTH - 1.0);

static float mirror_x(float x, int p) { return p == 0 ? x : LAST_X - x; }

// obs._self (22) + mobs._self_extra (9).
static float* self_part(M m, int p, float* o) {
  float s = (float)sgn(p);
  const float* pos = m.pos(p);
  const float* vel = m.vel(p);
  float yaw = p == 0 ? m.yaw(p) : m.yaw(p) + (float)PI;
  i64 bc[3];
  base_cell(pos, bc);
  *o++ = mirror_x(pos[0], p) / LAST_X;
  *o++ = (pos[1] - (float)LINE_Y) / 5.0f;
  *o++ = s * pos[2] / 3.0f;
  *o++ = s * vel[0] / 5.0f;
  *o++ = vel[1] / 10.0f;
  *o++ = s * vel[2] / 5.0f;
  *o++ = fsin(yaw);
  *o++ = fcos(yaw);
  *o++ = m.pitch(p) / (float)(PI / 2);
  *o++ = m.on_floor(p) ? 1.0f : 0.0f;
  *o++ = m.grounded(p) >= GROUND_TIME_TO_BUILD ? 1.0f : 0.0f;
  *o++ = m.health(p) / (float)MAX_HEALTH;
  *o++ = (float)m.w_quota(p) / (float)PLAYER_SHARE;
  *o++ = m.can_attack(p) ? 1.0f : 0.0f;
  *o++ = m.item(p) == BUILD ? 1.0f : 0.0f;
  *o++ = m.last_build(p) == RAMP ? 1.0f : 0.0f;
  *o++ = (float)m.kb_timer(p) / (float)KNOCKBACK_TIME;
  *o++ = (float)m.respawn_left(p) / (float)RESPAWN_DELAY;
  *o++ = m.pending(p) ? 1.0f : 0.0f;
  *o++ = s * (pos[0] - (float)bc[0]);
  *o++ = pos[1] - (float)bc[1];
  *o++ = s * (pos[2] - (float)bc[2]);
  i64 item = m.item(p) < 0 ? 0 : (m.item(p) > 3 ? 3 : m.item(p));
  for (int i = 0; i < 4; i++) *o++ = item == i ? 1.0f : 0.0f;
  *o++ = (float)m.stun_left(p) / (float)STUN_TIME;
  *o++ = (m.stun_left(p) > 0 && m.stun_heavy(p)) ? 1.0f : 0.0f;
  *o++ = (float)m.smoke_left(p) / (float)SMOKE_PER_LIFE;
  *o++ = (float)m.impulse_left(p) / (float)IMPULSE_PER_LIFE;
  *o++ = m.charge_time(p) >= 0 ? 1.0f : 0.0f;
  return o;
}

// mobs._opponent: the opponent as last seen (21).
static float* opp_part(M m, int p, float* o) {
  int q = 1 - p;
  const float* mp = m.mem_pos(p);
  const float* pos = m.pos(p);
  float d[3] = {mp[0] - pos[0], mp[1] - pos[1], mp[2] - pos[2]};
  float sn = fsin(m.yaw(p)), cs = fcos(m.yaw(p));
  float fx = -sn, fz = -cs, rx = cs, rz = -sn;
  float rel_f = d[0] * fx + d[2] * fz, rel_r = d[0] * rx + d[2] * rz;
  float horiz = std::sqrt(rel_f * rel_f + rel_r * rel_r);
  float dist = fnorm3(d);
  const float* v = m.mem_vel(p);
  float v_f = v[0] * fx + v[2] * fz, v_r = v[0] * rx + v[2] * rz;
  float aim = fatan2(rel_r, rel_f);
  float pitch_err = fatan2(d[1], horiz < 1e-3f ? 1e-3f : horiz) - m.pitch(p);
  float gx = -fsin(m.mem_yaw(p)), gz = -fcos(m.mem_yaw(p));
  float their = fatan2(-(gx * -d[2] - gz * -d[0]), gx * -d[0] + gz * -d[2]);
  *o++ = rel_f / 10.0f;
  *o++ = rel_r / 10.0f;
  *o++ = d[1] / 5.0f;
  *o++ = (dist > 20.0f ? 20.0f : dist) / 10.0f;
  *o++ = v_f / 5.0f;
  *o++ = v_r / 5.0f;
  *o++ = v[1] / 10.0f;
  *o++ = fsin(aim);
  *o++ = fcos(aim);
  *o++ = pitch_err / (float)PI;
  *o++ = fsin(their);
  *o++ = fcos(their);
  *o++ = m.health(q) / (float)MAX_HEALTH;
  *o++ = m.pending(q) ? 1.0f : 0.0f;
  *o++ = (float)m.w_quota(q) / (float)PLAYER_SHARE;
  *o++ = (float)m.respawn_left(q) / (float)RESPAWN_DELAY;
  *o++ = mirror_x(mp[0], p) / LAST_X;
  *o++ = m.mem_seen(p) ? 1.0f : 0.0f;
  float age = m.mem_age(p) / 6.0f;
  *o++ = age > 1.0f ? 1.0f : age;
  *o++ = (float)m.stun_left(q) / (float)STUN_TIME;
  *o++ = (m.stun_left(q) > 0 && m.stun_heavy(q)) ? 1.0f : 0.0f;
  return o;
}

// obs._bridge (48).
static float* bridge_part(M m, int p, float* o) {
  const int n = LINE_LENGTH;
  float line[LINE_LENGTH] = {}, extra[LINE_LENGTH] = {};
  for (int s = 0; s < m.b->P; s++) {
    i64 kind = m.kind(s);
    if (kind == EMPTY) continue;
    const i64* c = m.cell(s);
    if (c[0] < 0 || c[0] >= n) continue;
    bool on_line = kind == FLOOR && c[1] == LINE_Y && c[2] == 0;
    if (on_line)
      line[c[0]] += 1.0f;
    else if (c[2] >= -2 && c[2] <= 2)
      extra[c[0]] += 1.0f;
  }
  for (int i = 0; i < n; i++) {
    float v = line[p == 0 ? i : n - 1 - i];
    *o++ = v > 1.0f ? 1.0f : v;
  }
  for (int i = 0; i < n; i++) {
    float v = extra[p == 0 ? i : n - 1 - i] / 3.0f;
    *o++ = v > 1.0f ? 1.0f : v;
  }
  return o;
}

static bool in_cloud(M m, i64 x, i64 y, i64 z) {
  for (int k = 0; k < CLOUDS; k++) {
    if (!m.cloud_on(k)) continue;
    const i64* c = m.cloud_base(k);
    i64 dx = x - c[0], dy = y - c[1], dz = z - c[2];
    if (dx >= -CLOUD_HALF_CELLS && dx <= CLOUD_HALF_CELLS && dz >= -CLOUD_HALF_CELLS && dz <= CLOUD_HALF_CELLS && dy >= 0 &&
        dy < CLOUD_LAYERS)
      return true;
  }
  return false;
}

// mobs._grid (7 x 225) and mobs._arena (2016 + 252); `o` is zeroed.
static void grid_part(M m, int p, float* o) {
  int s = sgn(p);
  i64 bc[3];
  base_cell(m.pos(p), bc);
  for (int sl = 0; sl < m.b->P; sl++) {
    i64 kind = m.kind(sl);
    if (kind == EMPTY) continue;
    const i64* c = m.cell(sl);
    i64 ix = s * (c[0] - bc[0]) - GX0, iy = (c[1] - bc[1]) - GY0, iz = s * (c[2] - bc[2]) - GZ0;
    if (ix < 0 || ix >= GX || iy < 0 || iy >= GY || iz < 0 || iz >= GZ) continue;
    i64 at = (ix * GY + iy) * GZ + iz;
    i64 ch = kind == RAMP ? 1 + (p == 0 ? m.rdir(sl) : (m.rdir(sl) ^ 1)) : 0;
    o[ch * CELLS + at] = 1.0f;
    if (m.damaged(sl)) o[5 * CELLS + at] = 1.0f;
  }
  for (int gx = 0; gx < GX; gx++)
    for (int gy = 0; gy < GY; gy++)
      for (int gz = 0; gz < GZ; gz++)
        if (in_cloud(m, bc[0] + s * (gx + GX0), bc[1] + gy + GY0, bc[2] + s * (gz + GZ0)))
          o[6 * CELLS + (gx * GY + gy) * GZ + gz] = 1.0f;
}

static void arena_part(M m, int p, float* o) {
  int s = sgn(p);
  auto mx = [p](i64 x) { return p == 0 ? x : (i64)(LINE_LENGTH - 1) - x; };
  for (int sl = 0; sl < m.b->P; sl++) {
    if (m.kind(sl) == EMPTY) continue;
    const i64* c = m.cell(sl);
    i64 ix = mx(c[0]) - AX0, iy = c[1] - AY0, iz = s * c[2] - AZ0;
    if (ix < 0 || ix >= AXN || iy < 0 || iy >= AYN || iz < 0 || iz >= AZN) continue;
    o[(ix * AZN + iz) * AYN + iy] = 1.0f;
  }
  const int half = CLOUD_HALF_CELLS;
  for (int k = 0; k < CLOUDS; k++) {
    if (!m.cloud_on(k)) continue;
    i64 cx = mx(m.cloud_base(k)[0]), cz = s * m.cloud_base(k)[2];
    for (int x = 0; x < AXN; x++) {
      i64 gx = x + AX0;
      if (gx - cx > half || cx - gx > half) continue;
      for (int z = 0; z < AZN; z++) {
        i64 gz = z + AZ0;
        if (gz - cz > half || cz - gz > half) continue;
        o[ARENA_CELLS + x * AZN + z] = 1.0f;
      }
    }
  }
}

void mobs_observe(M m, R r, int p, float round_frac, i64 last_option, float* out) {
  float* o = self_part(m, p, out);
  o = opp_part(m, p, o);
  *o++ = round_frac;
  o = bridge_part(m, p, o);
  int cat = category(last_option);
  for (int i = 0; i < NCAT; i++) *o++ = i == cat ? 1.0f : 0.0f;
  for (int i = 0; i < GRID_SIZE + ARENA_SIZE; i++) o[i] = 0.0f;
  grid_part(m, p, o);
  o += GRID_SIZE;
  arena_part(m, p, o);
  o += ARENA_SIZE;
  const u8* mask = r.mask();
  for (int i = 0; i < COUNT; i++) *o++ = mask[i] ? 1.0f : 0.0f;
}

}  // namespace rl
}  // namespace irr
