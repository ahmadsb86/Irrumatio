// What each player sees of the other (sim/sight.py): line of sight past builds
// and smoke clouds to the opponent's feet, middle or head, and the last-seen
// memory the bot plays from (mem_* fields).
#include "irr.h"

namespace irr {

static bool box_hits_segment(const double a[3], const double b[3], const double lo[3], const double hi[3]) {
  double t_near = -INF, t_far = INF;
  for (int i = 0; i < 3; i++) {
    double d = b[i] - a[i];
    if (fabs(d) < 1e-9) d = 1e-9;
    double inv = 1.0 / d;
    double t1 = (lo[i] - a[i]) * inv, t2 = (hi[i] - a[i]) * inv;
    double mn = t1 < t2 ? t1 : t2, mx = t1 < t2 ? t2 : t1;
    if (mn > t_near) t_near = mn;
    if (mx < t_far) t_far = mx;
  }
  return t_near <= t_far && t_far >= 0.0 && t_near <= 1.0;
}

bool visible(M m, int p) {
  int q = 1 - p;
  if (m.respawn_left(q) > 0.0) return false;
  double eye[3];
  cam_pos(m, p, eye);
  const double heights[3] = {CORE_BOTTOM, (CORE_BOTTOM + CORE_TOP) * 0.5, CORE_TOP};
  const float* tp = m.pos(q);
  const double half = CLOUD_SIZE * 0.5;
  for (int h = 0; h < 3; h++) {
    double point[3] = {tp[0], (float)(tp[1] + (float)heights[h]), tp[2]};
    bool smoke = false;
    for (int k = 0; k < CLOUDS && !smoke; k++) {
      if (!m.cloud_on(k)) continue;
      const i64* c = m.cloud_base(k);
      double lo[3] = {c[0] - half, c[1] + 0.5 - half, c[2] - half};
      double hi[3] = {c[0] + half, c[1] + 0.5 + half, c[2] + half};
      smoke = box_hits_segment(eye, point, lo, hi);
    }
    if (!smoke && segment_clear(m, eye, point)) return true;
  }
  return false;
}

void memory_reset(M m) {
  for (int p = 0; p < 2; p++) {
    int q = 1 - p;
    for (int i = 0; i < 3; i++) {
      m.mem_pos(p)[i] = m.pos(q)[i];
      m.mem_vel(p)[i] = m.vel(q)[i];
    }
    m.mem_yaw(p) = m.yaw(q);
    m.mem_age(p) = 0.0f;
    m.mem_seen(p) = 1;
  }
}

void memory_update(M m, double seconds) {
  bool seen[2] = {visible(m, 0), visible(m, 1)};
  for (int p = 0; p < 2; p++) {
    int q = 1 - p;
    m.mem_age(p) = m.mem_age(p) + (float)seconds;
    bool away = m.respawn_left(q) > 0.0;
    if (seen[p] || away) {
      float sp[3];
      spawn_pos(q, sp);
      for (int i = 0; i < 3; i++) {
        m.mem_pos(p)[i] = away ? sp[i] : m.pos(q)[i];
        m.mem_vel(p)[i] = away ? 0.0f : m.vel(q)[i];
      }
      m.mem_yaw(p) = away ? (float)SPAWN_YAW[q] : m.yaw(q);
      m.mem_age(p) = 0.0f;
    }
    m.mem_seen(p) = seen[p];
  }
}

}  // namespace irr
