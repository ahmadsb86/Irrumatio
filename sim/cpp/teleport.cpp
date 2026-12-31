// Teleport pieces (teleport/teleport_rules.gd, teleport_world.gd): placing and
// picking them up (player/teleport_aim.gd, player_teleport_net.gd) and stepping
// through a link (player/teleport_step.gd).
#include "irr.h"

namespace irr {

static const i64* cell_at(M m, int i) { return &m.tp_cell(i * 3); }

static int placed_at(M m, i64 x, i64 y, i64 z) {
  for (int i = 0; i < TP_MAX; i++) {
    const i64* c = cell_at(m, i);
    if (m.tp_state(i) == TP_PLACED && c[0] == x && c[1] == y && c[2] == z) return i;
  }
  return -1;
}

bool tp_at(M m, i64 x, i64 y, i64 z) { return placed_at(m, x, y, z) >= 0; }

static bool reaches(i64 kind, const i64* from, const i64* at) {
  i64 x = llabs(at[0] - from[0]), z = llabs(at[2] - from[2]);
  if (x == 0 && z == 0) return false;
  if (kind == ORTHO - CROSS) return x == 0 || z == 0;
  if (kind == 0) return x == z;
  return x <= 1 && z <= 1;
}

// TeleportAim.aimed_floor and _server_can_move_teleports.
static bool aimed_floor(M m, int p, i64 c[3]) {
  if (m.ray_kind(p) != 1) return false;
  for (int k = 0; k < 3; k++) c[k] = m.ray_cell(p)[k];
  if (world_kind_at(m, c[0], c[1], c[2]) != FLOOR || m.stun_left(p) > 0.0 || m.pending(p)) return false;
  const float* at = m.pos(p);
  float x = at[0] - (float)c[0], y = at[1] - (float)c[1], z = at[2] - (float)c[2];
  return (double)sqrtf(x * x + y * y + z * z) <= SERVER_REACH + BUILD_REACH_SLACK;
}

// TeleportRules.near_spawn
static bool near_spawn(const i64* c) {
  for (int team = 0; team < 2; team++) {
    i64 x = llabs(c[0] - (team == 0 ? 0 : LINE_LENGTH - 1)), z = llabs(c[2]);
    if (x <= SPAWN_BAN && z <= SPAWN_BAN) return true;
  }
  return false;
}

void place_teleport(M m, int p) {
  i64 c[3];
  if (!aimed_floor(m, p, c)) return;
  if (m.owner(world_find(m, c[0], c[1], c[2])) != p + 1 || world_kind_at(m, c[0], c[1] + 1, c[2]) == RAMP) return;
  if (near_spawn(c)) return;
  int pick = -1;
  for (int i = 0; i < TP_MAX; i++) {
    if (m.tp_state(i) == TP_PLACED && cell_at(m, i)[0] == c[0] && cell_at(m, i)[2] == c[2]) return;
    if (m.tp_state(i) == TP_STOCK && m.tp_owner(i) == p + 1 && m.tp_kind(i) == m.item(p) - CROSS &&
        (pick < 0 || m.tp_seq(i) < m.tp_seq(pick)))
      pick = i;
  }
  if (pick < 0) return;
  m.tp_state(pick) = TP_PLACED;
  for (int k = 0; k < 3; k++) m.tp_cell(pick * 3 + k) = c[k];
  share_teleports(m, p);
}

void lift_teleport(M m, int p) {
  i64 c[3];
  if (!aimed_floor(m, p, c)) return;
  int i = placed_at(m, c[0], c[1], c[2]);
  if (i < 0 || m.tp_owner(i) != p + 1) return;
  m.tp_state(i) = TP_STOCK;
  m.tp_seq(i) = ++m.seq();
  share_teleports(m, p);
}

// TeleportRules.capture_target, from the position the server knows.
static int capture_target(M m, int p) {
  const float* at = m.sync_pos(p);
  const i64* now = m.cap_cell(p);
  int best = -1;
  double best_gap = INF;
  for (int i = 0; i < TP_MAX; i++) {
    if (m.tp_state(i) != TP_PLACED || m.tp_owner(i) == p + 1) continue;
    const i64* c = cell_at(m, i);
    float x = at[0] - (float)c[0], y = at[1] - (float)c[1], z = at[2] - (float)c[2];
    double gap = (double)sqrtf(x * x + y * y + z * z);
    if (gap > CAPTURE_REACH) continue;
    if (m.cap_on(p) && c[0] == now[0] && c[1] == now[1] && c[2] == now[2]) return i;
    if (gap < best_gap || (gap == best_gap && m.tp_id(i) < m.tp_id(best))) {
      best = i;
      best_gap = gap;
    }
  }
  return best;
}

void capture_tick(M m, int p) {
  int i = m.cap_held(p) && m.stun_left(p) <= 0.0 && !m.pending(p) ? capture_target(m, p) : -1;
  i64* now = m.cap_cell(p);
  if (i < 0) {
    m.cap_on(p) = 0;
    m.cap_time(p) = 0.0;
    return;
  }
  const i64* c = cell_at(m, i);
  if (!m.cap_on(p) || c[0] != now[0] || c[1] != now[1] || c[2] != now[2]) {
    m.cap_on(p) = 1;
    m.cap_time(p) = 0.0;
    for (int k = 0; k < 3; k++) now[k] = c[k];
  }
  m.cap_time(p) += DT;
  if (m.cap_time(p) < CAPTURE_TIME) return;
  m.tp_owner(i) = p + 1;
  m.cap_on(p) = 0;
  m.cap_time(p) = 0.0;
  for (int q = 0; q < 2; q++) share_teleports(m, q);
}

// TeleportRules.destination: the linked piece most in line with the look.
static int destination(M m, int from, float lx, float lz) {
  const i64* c = cell_at(m, from);
  float l = lx * lx + lz * lz;
  if (l != 0.0f) {
    l = sqrtf(l);
    lx /= l;
    lz /= l;
  }
  int best = -1;
  double best_match = -INF;
  float best_gap = 0.0f;
  i64 after = 0;
  while (true) {  // the other pieces in id order, as the links are listed
    int i = -1;
    for (int k = 0; k < TP_MAX; k++)
      if (m.tp_state(k) == TP_PLACED && m.tp_id(k) > after && (i < 0 || m.tp_id(k) < m.tp_id(i))) i = k;
    if (i < 0) return best;
    after = m.tp_id(i);
    const i64* o = cell_at(m, i);
    if (i == from || m.tp_owner(i) != m.tp_owner(from) ||
        !(reaches(m.tp_kind(from), c, o) || reaches(m.tp_kind(i), o, c)))
      continue;
    float x = (float)o[0] - (float)c[0], z = (float)o[2] - (float)c[2];
    float gap = sqrtf(x * x + z * z);
    double in_line = lx * (x / gap) + lz * (z / gap);
    bool same = false;
    if (best >= 0) {
      double tolerance = fmax(0.00001 * fabs(in_line), 0.00001);
      same = in_line == best_match || fabs(in_line - best_match) < tolerance;
    }
    if (same && gap >= best_gap) continue;
    if (same || in_line > best_match) {
      best_match = in_line;
      best = i;
      best_gap = gap;
    }
  }
}

void teleport_step(M m, int p) {
  if (m.respawn_left(p) > 0.0) return;
  float* pos = m.pos(p);
  i64* spent = m.tp_spent(p);
  i64 x = llroundf(pos[0]), z = llroundf(pos[2]);
  double feet = (double)pos[1] - 0.3760095;
  double level = round(feet);
  if (!m.on_floor(p) || fabs(feet - level) > 0.02) {
    if (m.tp_spent_on(p) && (spent[0] != x || spent[2] != z)) m.tp_spent_on(p) = 0;
    return;
  }
  i64 y = (i64)level;
  if (m.tp_spent_on(p) && spent[0] == x && spent[1] == y && spent[2] == z) return;
  m.tp_spent_on(p) = 1;
  spent[0] = x;
  spent[1] = y;
  spent[2] = z;
  int from = placed_at(m, x, y, z);
  if (from < 0 || m.tp_owner(from) != p + 1) return;
  double forward[3];
  body_forward(m, p, forward);
  int to = destination(m, from, (float)forward[0], (float)forward[2]);
  if (to < 0) return;
  const i64* goal = cell_at(m, to);
  const float cell[3] = {(float)x, (float)y, (float)z};
  for (int k = 0; k < 3; k++) {
    float offset = pos[k] - cell[k];
    if (k != 1) offset = f32(fmin(fmax((double)offset, -0.3), 0.3));
    pos[k] = (float)goal[k] + offset;
    spent[k] = goal[k];
  }
}

}  // namespace irr
