// The match: flags, captures, mints and the clock (player_match_net.gd,
// match/match_state.gd, match/match_rules.gd, building/mint_network.gd). A flag's
// or mint's team is the player's index: 0 the host's side, 1 the other.
#include "irr.h"

namespace irr {

static float* flag_at(M m, int team) { return &m.flag_pos(team * 3); }

static void set_flag(M m, int team, int state, int carrier, const float at[3], double left) {
  m.flag_state(team) = state;
  m.flag_carrier(team) = carrier;
  for (int k = 0; k < 3; k++) flag_at(m, team)[k] = at[k];
  m.flag_left(team) = left;
}

static void home_of(int team, float out[3]) {
  out[0] = team == 0 ? 0.0f : (float)(LINE_LENGTH - 1);
  out[1] = (float)LINE_Y;
  out[2] = 0.0f;
}

static void send_home(M m, int team) {
  float home[3];
  home_of(team, home);
  set_flag(m, team, FLAG_HOME, 0, home, 0.0);
}

static bool touches(const float body[3], const float ground[3]) {
  float x = body[0] - ground[0], y = body[1] - ground[1], z = body[2] - ground[2];
  return (double)sqrtf(x * x + z * z) <= TOUCH_RADIUS && (double)y >= TOUCH_BELOW && (double)y <= TOUCH_ABOVE;
}

// MatchRules.touches_home_flag: any floor of the row.
static bool touches_home_flag(M m, const float body[3], int team) {
  float ground[3];
  home_of(team, ground);
  for (int i = -FLAG_FLOORS / 2; i <= FLAG_FLOORS / 2; i++) {
    if (m.b->line && i != 0) continue;
    ground[2] = (float)(i * FLAG_STEP);
    if (touches(body, ground)) return true;
  }
  return false;
}

// MatchRules.resting_place; false: nothing below holds it.
static bool resting_place(M m, const float from[3], float out[3]) {
  i64 x = llroundf(from[0]), z = llroundf(from[2]);
  for (i64 y = (i64)ceil((double)from[1]); y >= LINE_Y; y--) {
    int kind = world_kind_at(m, x, y, z);
    if (kind == EMPTY || (double)(kind == RAMP ? y - 1 : y) > (double)from[1]) continue;
    out[0] = (float)x;
    out[1] = kind == RAMP ? (float)y - 0.5f : (float)y;
    out[2] = (float)z;
    return true;
  }
  return false;
}

void drop_flag(M m, int p) {
  for (int team = 0; team < 2; team++) {
    if (m.flag_state(team) != FLAG_CARRIED || m.flag_carrier(team) != p + 1) continue;
    float at[3];
    if (resting_place(m, m.sync_pos(p), at))
      set_flag(m, team, FLAG_DROPPED, 0, at, FLAG_RETURN_TIME);
    else
      send_home(m, team);
    return;
  }
}

static void capture(M m, int p) {
  send_home(m, 0);
  send_home(m, 1);
  m.points(p) += 1;
  double wait = m.b->capture_wait;
  if (m.points(p) >= CAPTURES_TO_WIN) {
    m.win_left() = WIN_TIME;
    wait = WIN_TIME * 2.0;
  }
  server_respawn(m, 0, true, wait);
  server_respawn(m, 1, true, wait);
}

static void touch_flags(M m, int p) {
  const int enemy = 1 - p;
  const float* at = m.sync_pos(p);
  if (m.flag_state(p) == FLAG_DROPPED && touches(at, flag_at(m, p))) send_home(m, p);
  if (m.flag_state(enemy) != FLAG_CARRIED) {
    if (m.flag_state(enemy) == FLAG_HOME ? touches_home_flag(m, at, enemy) : touches(at, flag_at(m, enemy)))
      set_flag(m, enemy, FLAG_CARRIED, p + 1, at, 0.0);
    return;
  }
  float home[3];
  home_of(p, home);
  if (m.flag_carrier(enemy) == p + 1 && touches(at, home)) capture(m, p);
}

static bool approx(float a, float b) {
  if (a == b) return true;
  float tolerance = 0.00001f * fabsf(a);
  return fabsf(a - b) < (tolerance < 0.00001f ? 0.00001f : tolerance);
}

static void watch_flags(M m) {
  for (int team = 0; team < 2; team++) {
    if (m.flag_state(team) != FLAG_DROPPED) continue;
    const float* lies = flag_at(m, team);
    float rests[3];
    if (m.flag_left(team) <= 0.0 || !resting_place(m, lies, rests))
      send_home(m, team);
    else if (!(approx(rests[0], lies[0]) && approx(rests[1], lies[1]) && approx(rests[2], lies[2])))
      set_flag(m, team, FLAG_DROPPED, 0, rests, m.flag_left(team));
  }
}

// --- mints (MintNetwork) --------------------------------------------------------

static int mint_index(M m, int s) {
  const i64* c = m.cell(s);
  if (m.b->line) return -1;
  for (int i = 0; i < MINTS; i++)
    if (MINT[i][0] == c[0] && MINT[i][1] == c[1] && MINT[i][2] == c[2]) return i;
  return -1;
}

// MintNetwork.linked: the slots of the pieces one piece is joined to.
static int linked(M m, int s, int out[13]) {
  const i64* c = m.cell(s);
  int n = 0;
  auto add = [&](i64 x, i64 y, i64 z, int kind, int rdir) {
    int t = world_find(m, x, y, z);
    if (t >= 0 && m.kind(t) == kind && (rdir < 0 || m.rdir(t) == rdir)) out[n++] = t;
  };
  if (m.kind(s) == RAMP) {
    int a = (int)m.rdir(s), ux = AXES[a][0], uz = AXES[a][1];
    add(c[0] + ux, c[1], c[2] + uz, FLOOR, -1);
    add(c[0] - ux, c[1] - 1, c[2] - uz, FLOOR, -1);
    add(c[0], c[1] - 1, c[2], FLOOR, -1);
    add(c[0] + ux, c[1] + 1, c[2] + uz, RAMP, a);
    add(c[0] - ux, c[1] - 1, c[2] - uz, RAMP, a);
    return n;
  }
  for (int a = 0; a < 4; a++) {
    int ux = AXES[a][0], uz = AXES[a][1];
    add(c[0] + ux, c[1], c[2] + uz, FLOOR, -1);
    add(c[0] + ux, c[1], c[2] + uz, RAMP, a ^ 1);  // AXES pairs: a ^ 1 is the other way
    add(c[0] + ux, c[1] + 1, c[2] + uz, RAMP, a);
  }
  add(c[0], c[1] + 1, c[2], RAMP, -1);
  return n;
}

// Which mints a team's own builds connect to its flag floors.
static void reach(M m, int team, bool got[MINTS]) {
  static thread_local u8 seen[MAX_SLOTS];
  static thread_local int16_t open[MAX_SLOTS];
  for (int i = 0; i < MINTS; i++) got[i] = false;
  for (int s = 0; s < m.b->P; s++) seen[s] = 0;
  int n = 0;
  for (int i = -FLAG_FLOORS / 2; i <= FLAG_FLOORS / 2; i++) {
    int start = world_find(m, team == 0 ? 0 : LINE_LENGTH - 1, LINE_Y, i * FLAG_STEP);
    if (start < 0) continue;
    open[n++] = (int16_t)start;
    seen[start] = 1;
  }
  while (n > 0) {
    int next[13];
    int k = linked(m, open[--n], next);
    for (int i = 0; i < k; i++) {
      int s = next[i], mint = mint_index(m, s);
      if (seen[s] || (mint < 0 && m.owner(s) != team + 1)) continue;
      seen[s] = 1;
      if (mint >= 0) got[mint] = true;
      if (mint < 0 || m.mint_owner(mint) != 1 - team) open[n++] = (int16_t)s;
    }
  }
}

static void settle_mints(M m) {
  if (m.settled() == m.w_version()) return;
  m.settled() = m.w_version();
  if (m.b->line) return;
  bool got[2][MINTS];
  reach(m, 0, got[0]);
  reach(m, 1, got[1]);
  for (int i = 0; i < MINTS; i++) {
    i64 holder = m.mint_owner(i);
    if (holder != NO_TEAM && got[holder][i]) continue;
    holder = got[0][i] ? 0 : (got[1][i] ? 1 : NO_TEAM);
    if (holder == m.mint_owner(i)) continue;
    m.mint_owner(i) = holder;
    m.mint_clock(i) = 0.0;
  }
}

// --- the match ---------------------------------------------------------------------

void start_match(M m) {
  m.win_left() = 0.0;
  world_reset(m);
  m.match_time() = 0.0;
  m.match_on() = 1;
  for (int i = 0; i < TP_MAX; i++)
    if (m.tp_state(i) == TP_PLACED) m.tp_state(i) = TP_NONE;
  send_home(m, 0);
  send_home(m, 1);
  for (int i = 0; i < MINTS; i++) {
    m.mint_owner(i) = NO_TEAM;
    m.mint_clock(i) = 0.0;
  }
  for (int p = 0; p < 2; p++) {
    m.points(p) = 0;
    reset_wallet(m, p);
    server_respawn(m, p, true, m.b->buy_time);
  }
}

void match_tick(M m) {
  if (m.win_left() > 0.0) {
    m.win_left() -= DT;
    if (m.win_left() <= 0.0) start_match(m);
    return;
  }
  settle_mints(m);
  for (int p = 0; p < 2; p++)
    if (!m.pending(p)) touch_flags(m, p);
  watch_flags(m);
}

void match_clock(M m) {
  if (m.match_on()) m.match_time() += DT;
  for (int team = 0; team < 2; team++)
    if (m.flag_state(team) == FLAG_DROPPED) m.flag_left(team) = fmax(m.flag_left(team) - DT, 0.0);
  for (int i = 0; i < MINTS; i++) {
    i64 holder = m.mint_owner(i);
    if (holder == NO_TEAM) continue;
    m.mint_clock(i) += DT;
    if (m.mint_clock(i) < MINT_PAY_TIME) continue;
    m.mint_clock(i) -= MINT_PAY_TIME;
    m.credits((int)holder) += MINT_PAY;
    if (++m.mint_pays((int)holder) % PAYS_PER_BRICK == 0) m.bricks((int)holder) += MINT_BRICKS;
  }
}

}  // namespace irr
