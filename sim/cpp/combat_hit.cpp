// The server's hit path every hit takes, a swing or a thrown bat
// (player_combat_net.gd _server_apply_hit, player/slam_rule.gd = sim/combat.py
// slams and knockback_multiplier). Vectors are float32 like Vector3.
#include "irr.h"

namespace irr {

// SlamRule.slams: a piece in the way of the push's horizontal direction, as
// far as it carries the player while it overrides control.
bool slams(M m, const float tpos[3], const float push[3]) {
  float fx = push[0], fz = push[2];
  float speed = sqrtf(fx * fx + 0.0f * 0.0f + fz * fz);
  if (!(speed > 0.0f)) return false;
  double d[3] = {fx / speed, 0.0, fz / speed};
  double reach = (double)speed * KNOCKBACK_TIME + RADIUS;
  const float heights[3] = {-0.3f, -0.076f, 0.15f};
  for (int k = 0; k < 3; k++) {
    double o[3] = {tpos[0], (float)(tpos[1] + heights[k]), tpos[2]};
    double dist;
    first_piece(m, o, d, reach, &dist);
    if (dist <= reach) return true;
  }
  return false;
}

// PlayerHealth.knockback_multiplier: hurt players fly further.
static double knockback_multiplier(double health) {
  double h = health / MAX_HEALTH;
  double lost = 1.0 - (h < 0.0 ? 0.0 : (h > 1.0 ? 1.0 : h));
  return 1.0 + (KNOCKBACK_MAX_MULTIPLIER - 1.0) * lost;
}

// _server_apply_hit: p hits q with knockback `kb`. Nothing on a player waiting
// to respawn. The push is capped at KNOCKBACK_STRENGTH (limit_length), grown
// by q's lost health; a slam adds SLAM_DAMAGE; every hit stuns.
void apply_hit(M m, int p, int q, const float kb[3], double damage, bool heavy) {
  if (m.pending(q)) return;
  float push[3] = {kb[0], kb[1], kb[2]};
  float len = sqrtf(push[0] * push[0] + push[1] * push[1] + push[2] * push[2]);
  const float cap = (float)KNOCKBACK_STRENGTH;
  if (len > 0.0f && cap < len)
    for (int i = 0; i < 3; i++) push[i] = push[i] / len * cap;
  float mult = (float)knockback_multiplier((double)m.health(q));
  for (int i = 0; i < 3; i++) push[i] *= mult;
  bool slam = slams(m, m.pos(q), push);
  if (slam) damage += SLAM_DAMAGE;
  float* vel = m.vel(q);
  for (int i = 0; i < 3; i++) vel[i] += push[i];
  start_knockback(m, q);
  m.hits(p) += 1;
  if (slam) m.slams(p) += 1;
  stun(m, q, heavy);
  take_damage(m, q, damage);
}

}  // namespace irr
