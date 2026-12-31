// The free bot's training game: one decision of both players (pilot ->
// DECISION_TICKS match ticks), the reward terms it earned, and the game's end
// (first to cfg.target_points, or a draw after cfg.max_seconds). Builds and
// build points carry over between points; a new game resets the world, now
// and then with a few random free pieces in the middle so openings vary.
#include <cmath>

#include "fb.h"

namespace irr {
namespace fb {

static const i64 RING_OUT_TICKS = (i64)(4.0 * TICKS_PER_SECOND);
static const int BUILT_USED_CAP = 10;
static const double SMOKE_SIGHT_SECONDS = CLOUD_TIME + 2.0;

static uint64_t next(uint64_t& s) {
  s ^= s << 13;
  s ^= s >> 7;
  s ^= s << 17;
  return s;
}
static double unit(uint64_t& s) { return (double)(next(s) >> 11) * (1.0 / 9007199254740992.0); }
static int range(uint64_t& s, int lo, int hi) { return lo + (int)(next(s) % (uint64_t)(hi - lo + 1)); }

static void reset_row(M m, Row& r) {
  r.has_tgt = r.jump = 0;
  r.act = A_NONE;
  r.yaw_left = r.pitch_left = 0;
  r.goal = -1;
  r.goal_is_tgt = 0;
  for (int i = 0; i < 3; i++) r.utility_used[i] = 0;
  r.built_used = 0;
  for (int s = 0; s < MAX_SLOTS; s++) {
    r.stood[s] = 0;
    r.seen_seq[s] = s < m.b->P ? m.seq(s) : -1;
  }
  r.smoke_until = -1;
  r.smoke_paid = 0;
  r.last_hit_tick = -1000000;
}

void env_reset(M m, FB& fb, int e) {
  Env& ev = fb.envs[e];
  match_reset(m);
  if (unit(ev.rng) < fb.cfg.random_start) {
    int strips = range(ev.rng, 1, 3);
    for (int k = 0; k < strips; k++) {
      int x = range(ev.rng, 3, LAST - 3), y = range(ev.rng, LINE_Y, LINE_Y + 2), z = range(ev.rng, -3, 3);
      int ax = range(ev.rng, 0, 3), len = range(ev.rng, 2, 6);
      for (int i = 0; i < len; i++) {
        world_add(m, x, y, z, FLOOR, 0, 0);
        x += AXES[ax][0];
        z += AXES[ax][1];
      }
    }
  }
  ev.ticks = 0;
  for (int p = 0; p < 2; p++) reset_row(m, fb.rows[e * 2 + p]);
}

// Advance potential: minus the horizontal distance to the opponent's spawn
// floor, a whole crossing = 1.
static float potential(M m, int p) {
  float gx = p == 0 ? (float)LAST : 0.0f;
  float dx = m.pos(p)[0] - gx, dz = m.pos(p)[2];
  return -std::sqrt(dx * dx + dz * dz) / (float)LAST;
}

static void built_used(M m, Row& r, int p, float* t) {
  for (int s = 0; s < m.b->P; s++)
    if (r.seen_seq[s] != m.seq(s)) {
      r.seen_seq[s] = m.seq(s);
      r.stood[s] = 0;
    }
  if (!m.on_floor(p) || r.built_used >= BUILT_USED_CAP) return;
  i64 c[3];
  feet_cell(m.pos(p), c);
  int s = world_find(m, c[0], c[1], c[2]);
  if (s < 0 || m.owner(s) != p + 1 || r.stood[s]) return;
  r.stood[s] = 1;
  r.built_used += 1;
  t[T_BUILT_USED] += 1;
}

// My smoke hides me: the opponent can't see me, though at one of the sight
// heights no piece is in the way (so a cloud is).
static bool smoke_hides(M m, int p) {
  int q = 1 - p;
  if (m.pending(p) || m.pending(q) || visible(m, q)) return false;
  double eye[3];
  cam_pos(m, q, eye);
  const double heights[3] = {CORE_BOTTOM, (CORE_BOTTOM + CORE_TOP) * 0.5, CORE_TOP};
  const float* tp = m.pos(p);
  for (int h = 0; h < 3; h++) {
    double point[3] = {tp[0], (float)(tp[1] + (float)heights[h]), tp[2]};
    if (segment_clear(m, eye, point)) return true;
  }
  return false;
}

int env_step(M m, FB& fb, int e, const int* actions, float* terms, int* winner) {
  Env& ev = fb.envs[e];
  Row* rows = &fb.rows[e * 2];
  float phi0[2];
  bool jumped[2] = {false, false}, knocked[2] = {false, false};
  i64 hits0[2], deaths0[2], falls0[2], points0[2];
  for (int p = 0; p < 2; p++) {
    pilot_begin(m, rows[p], p, actions + p * N_HEADS);
    phi0[p] = potential(m, p);
    hits0[p] = m.hits(p);
    deaths0[p] = m.deaths(p);
    falls0[p] = m.falls(p);
    points0[p] = m.points(p);
  }
  int result = 0;
  *winner = -1;
  for (int k = 0; k < DECISION_TICKS; k++) {
    i64 bits[2];
    double dy[2], dp[2];
    u8 bat_fly0[2], pend0[2], has_bat0[2];
    i64 smoke0[2], imp0[2], builds0[2], breaks0[2], h0[2];
    double stun0[2];
    for (int p = 0; p < 2; p++) {
      pilot_tick(m, rows[p], p, k, &bits[p], &dy[p], &dp[p]);
      bat_fly0[p] = m.bat_fly(p);
      pend0[p] = m.pending(p);
      has_bat0[p] = m.has_bat(p);
      smoke0[p] = m.smoke_left(p);
      imp0[p] = m.impulse_left(p);
      builds0[p] = m.builds(p);
      breaks0[p] = m.breaks(p);
      h0[p] = m.hits(p);
      stun0[p] = m.stun_left(p);
    }
    match_step(m, bits, dy, dp);
    run_timers(m);
    ev.ticks += 1;
    ev.clock += 1;
    for (int p = 0; p < 2; p++) {
      int q = 1 - p;
      float* t = terms + p * N_TERMS;
      Row& r = rows[p];
      if (m.hits(p) > h0[p]) {
        rows[q].last_hit_tick = ev.clock;
        if (bat_fly0[p] && !m.bat_fly(p)) t[T_BAT_HIT] += 1, terms[q * N_TERMS + T_BAT_HIT] -= 1;
      }
      if (m.stun_heavy(q) && m.stun_left(q) > stun0[q]) t[T_STUN] += 1, terms[q * N_TERMS + T_STUN] -= 1;
      if (m.pending(p) || m.respawn_left(p) > 0) jumped[p] = true;
      if (m.kb_timer(p) > 0) knocked[p] = true;
      if (m.pending(p) && !pend0[p]) {  // a new life: grenades and the bat came back
        for (int i = 0; i < 3; i++) r.utility_used[i] = 0;
      }
      if (m.smoke_left(p) < smoke0[p]) {
        if (!r.utility_used[0]) t[T_UTILITY] += 1;
        r.utility_used[0] = 1;
        r.smoke_until = (double)ev.clock / TICKS_PER_SECOND + SMOKE_SIGHT_SECONDS;
        r.smoke_paid = 0;
      }
      if (m.impulse_left(p) < imp0[p]) {
        if (!r.utility_used[1]) t[T_UTILITY] += 1;
        r.utility_used[1] = 1;
      }
      if (has_bat0[p] && !m.has_bat(p)) {
        if (!r.utility_used[2]) t[T_UTILITY] += 1;
        r.utility_used[2] = 1;
      }
      if (m.builds(p) > builds0[p]) {
        t[S_BUILDS] += 1;
        if (m.last_build(p) == RAMP) t[S_RAMPS] += 1;
      }
      if (m.breaks(p) > breaks0[p]) t[S_BREAKS] += 1;
    }
    if (m.points(0) >= fb.cfg.target_points || m.points(1) >= fb.cfg.target_points) {
      *winner = m.points(0) >= fb.cfg.target_points ? 0 : 1;
      result = 1;
      break;
    }
    if ((double)ev.ticks >= fb.cfg.max_seconds * TICKS_PER_SECOND) {
      result = 2;
      break;
    }
  }
  // Events counted over the decision.
  float dphi[2], back[2];
  for (int p = 0; p < 2; p++) {
    dphi[p] = jumped[p] ? 0.0f : potential(m, p) - phi0[p];
    back[p] = knocked[p] && dphi[p] < 0 ? -dphi[p] : 0.0f;
  }
  for (int p = 0; p < 2; p++) {
    int q = 1 - p;
    float* t = terms + p * N_TERMS;
    Row& r = rows[p];
    t[T_ADVANCE] += dphi[p] - dphi[q];
    t[T_PUSH] += back[q] - back[p];
    float dh = (float)(m.hits(p) - hits0[p]) - (float)(m.hits(q) - hits0[q]);
    t[T_HIT] += dh;
    // A death by damage is the other's knockout; a fall soon after their hit is a ring out.
    float ko = (float)(m.deaths(q) - deaths0[q]) - (float)(m.deaths(p) - deaths0[p]);
    i64 fq = m.falls(q) - falls0[q], fp = m.falls(p) - falls0[p];
    bool ring_q = fq > 0 && ev.clock - rows[q].last_hit_tick <= RING_OUT_TICKS;
    bool ring_p = fp > 0 && ev.clock - r.last_hit_tick <= RING_OUT_TICKS;
    ko += (ring_q ? (float)fq : 0.0f) - (ring_p ? (float)fp : 0.0f);
    t[T_KO] += ko;
    if (fp > 0 && !ring_p) t[T_SUICIDE] += (float)fp;
    t[T_POINT] += (float)(m.points(p) - points0[p]) - (float)(m.points(q) - points0[q]);
    if (m.points(p) > points0[p] || m.points(q) > points0[q]) r.built_used = 0;
    built_used(m, r, p, t);
    double now = (double)ev.clock / TICKS_PER_SECOND;
    if (now < r.smoke_until && !r.smoke_paid && smoke_hides(m, p)) {
      t[T_SMOKE_SIGHT] += 1;
      r.smoke_paid = 1;
    }
    t[S_ABS_Z] += std::fabs(m.pos(p)[2]);
    t[S_HEIGHT] += m.pos(p)[1] - (float)LINE_Y;
    if (result == 1) t[T_WIN] += *winner == p ? 1.0f : -1.0f;
  }
  if (result) env_reset(m, fb, e);
  return result;
}

}  // namespace fb
}  // namespace irr
