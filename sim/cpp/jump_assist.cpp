// feel/jump_assist.gd: a jump pressed a moment too late or too early.
#include "irr.h"

namespace irr {

namespace {
const double COYOTE_TIME = 0.05, BUFFER_TIME = 0.08, TELEPORT_DISTANCE = 0.01, JUMP_REACH = 2.3;
const double JUMP_RISE = JUMP_VELOCITY * JUMP_VELOCITY / (2.0 * GRAVITY) + 0.02;
const double FEET = 0.3760095, HEIGHT = 0.6, SLAB = 0.1, GROUND_EPS = 0.001;

// The jump from the edge could hit its head on a piece the late one passes under.
bool open_above(M m, int p) {
  const float* at = m.pos(p);
  double feet = (double)m.ja_edge(p)[1] - FEET;
  double head = feet + HEIGHT + JUMP_RISE;
  i64 low = (i64)floor(feet + GROUND_EPS) + 1, top = (i64)ceil(head + 1.0 + SLAB);
  for (i64 x = llround(at[0] - JUMP_REACH); x <= llround(at[0] + JUMP_REACH); x++)
    for (i64 z = llround(at[2] - JUMP_REACH); z <= llround(at[2] + JUMP_REACH); z++)
      for (i64 y = low; y < top; y++) {
        int s = world_find(m, x, y, z);
        if (s < 0) continue;
        if ((double)y - (SLAB + (m.kind(s) == RAMP ? 1.0 : 0.0)) < head) return false;
      }
  return true;
}
}  // namespace

bool assist_tick(M m, int p, bool down, double ground_time, bool pushed, bool* just_pressed) {
  bool just = down && !m.ja_down(p);
  m.ja_buffer(p) = fmax(m.ja_buffer(p) - DT, 0.0);
  if (just) {
    m.ja_unused(p) = 1;
    m.ja_buffer(p) = 0.0;
  } else if (m.ja_down(p) && !down && m.ja_unused(p)) {
    m.ja_unused(p) = 0;
    m.ja_buffer(p) = BUFFER_TIME;
  }
  m.ja_down(p) = down;
  const float *at = m.pos(p), *was = m.grid_pos(p);
  float dx = was[0] - at[0], dy = was[1] - at[1], dz = was[2] - at[2];
  bool on_floor = m.on_floor(p) != 0;
  if (pushed || (double)sqrtf(dx * dx + dy * dy + dz * dz) > TELEPORT_DISTANCE) {
    m.ja_late(p) = 0;
  } else if (on_floor) {
    m.ja_late(p) = 1;
    for (int k = 0; k < 3; k++) m.ja_edge(p)[k] = at[k];
    m.ja_edge_time(p) = ground_time;
  }
  m.ja_air(p) = on_floor ? 0.0 : m.ja_air(p) + DT;
  *just_pressed = just;
  return on_floor && m.ja_buffer(p) > 0.0;
}

bool assist_late(M m, int p, bool just_pressed) {
  if (!just_pressed || !m.ja_late(p) || m.on_floor(p) || m.ja_air(p) > COYOTE_TIME) return false;
  return ground_at(m, m.ja_edge(p)) && open_above(m, p);
}

void assist_on_jump(M m, int p) {
  m.ja_late(p) = 0;
  m.ja_unused(p) = 0;
  m.ja_buffer(p) = 0.0;
}

}  // namespace irr
