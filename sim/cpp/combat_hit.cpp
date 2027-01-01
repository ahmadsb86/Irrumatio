// The server's hit path every hit takes, a swing or a thrown bat
// (player_combat_net.gd _server_apply_hit and knockback_multiplier; no slam
// damage). Vectors are float32 like Vector3.
#include "irr.h"

namespace irr {

// PlayerHealth.knockback_multiplier: hurt players fly further.
static double knockback_multiplier(double health) {
  double h = health / MAX_HEALTH;
  double lost = 1.0 - (h < 0.0 ? 0.0 : (h > 1.0 ? 1.0 : h));
  return KNOCKBACK_MIN_MULTIPLIER + (KNOCKBACK_MAX_MULTIPLIER - KNOCKBACK_MIN_MULTIPLIER) * lost;
}

// _server_apply_hit: p hits q with knockback `kb`. Nothing on a player waiting
// to respawn or just spawned. The push is capped at KNOCKBACK_STRENGTH (limit_length), grown
// by q's lost health; every hit stuns. No slam damage.
void apply_hit(M m, int p, int q, const float kb[3], double damage, bool heavy) {
  if (m.pending(q) || m.protect(q) > 0.0) return;
  float push[3] = {kb[0], kb[1], kb[2]};
  float len = sqrtf(push[0] * push[0] + push[1] * push[1] + push[2] * push[2]);
  const float cap = (float)KNOCKBACK_STRENGTH;
  if (len > 0.0f && cap < len)
    for (int i = 0; i < 3; i++) push[i] = push[i] / len * cap;
  float mult = (float)knockback_multiplier((double)m.health(q));
  for (int i = 0; i < 3; i++) push[i] *= mult;
  float* vel = m.vel(q);
  for (int i = 0; i < 3; i++) vel[i] += push[i];
  start_knockback(m, q);
  m.hits(p) += 1;
  stun(m, q, heavy);
  take_damage(m, q, damage);
}

}  // namespace irr
