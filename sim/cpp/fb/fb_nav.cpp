// The free bot's walk graph: the same nodes and moves as the macro bot's
// (sim/cpp/rl/grid.cpp: floors with no ramp above, ramps, steps without a
// jump) in a bigger window, and the path to a chosen target cell.
#include <cmath>

#include "fb.h"

namespace irr {
namespace fb {

void feet_cell(const float* pos, i64 out[3]) {
  out[0] = (i64)std::nearbyint(pos[0]);
  out[1] = (i64)std::nearbyint(pos[1] - 0.5f);
  out[2] = (i64)std::nearbyint(pos[2]);
}

void nav_build(M m, Row& r, int p) {
  i64 c[3];
  feet_cell(m.pos(p), c);
  r.origin[0] = c[0] - WX;
  r.origin[1] = c[1] - WY;
  r.origin[2] = c[2] - WZ;
  u8* g = r.g;
  for (int i = 0; i < NW; i++) g[i] = 0;
  for (int s = 0; s < m.b->P; s++) {
    i64 kind = m.kind(s);
    if (kind == EMPTY) continue;
    const i64* w = m.cell(s);
    i64 dx = w[0] - r.origin[0], dy = w[1] - r.origin[1], dz = w[2] - r.origin[2];
    if (dx < 0 || dx >= NX || dy < 0 || dy >= NY || dz < 0 || dz >= NZ) continue;
    g[wi((int)dx, (int)dy, (int)dz)] |= kind == RAMP ? (u8)(G_RAMP0 << m.rdir(s)) : G_FLOOR;
  }
  for (int x = 0; x < NX; x++)
    for (int y = 0; y < NY; y++)
      for (int z = 0; z < NZ; z++) {
        u8& f = g[wi(x, y, z)];
        bool ramp_above = y + 1 < NY && (g[wi(x, y + 1, z)] & G_RAMPS);
        if ((f & G_FLOOR) && !ramp_above) f |= G_NODE;
      }
}

bool nav_index(const Row& r, const i64* cell, int idx[3]) {
  const int n[3] = {NX, NY, NZ};
  bool inside = true;
  for (int i = 0; i < 3; i++) {
    i64 v = cell[i] - r.origin[i];
    if (v < 0 || v >= n[i]) inside = false;
    idx[i] = (int)(v < 0 ? 0 : (v > n[i] - 1 ? n[i] - 1 : v));
  }
  return inside;
}

bool nav_node_of(const Row& r, const float* pos, int idx[3]) {
  i64 bc[3];
  feet_cell(pos, bc);
  int i[3];
  bool inside = nav_index(r, bc, i);
  bool here = inside && (r.g[wi(i[0], i[1], i[2])] & G_ANY);
  bool ramp_up = inside && !here && i[1] + 1 < NY && (r.g[wi(i[0], i[1] + 1, i[2])] & G_RAMPS);
  idx[0] = i[0];
  idx[1] = ramp_up ? i[1] + 1 : i[1];
  idx[2] = i[2];
  return here || ramp_up;
}

static inline bool inw(int x, int y, int z) { return x >= 0 && x < NX && y >= 0 && y < NY && z >= 0 && z < NZ; }

// Moves out of node u (forward), or into u (backward: only the drop differs).
static int edges(const u8* g, int u, bool forward, int* out) {
  int x = u / (NY * NZ), y = (u / NZ) % NY, z = u % NZ;
  u8 fu = g[u];
  int n = 0;
  auto add = [&](int a, int b, int c, u8 need) {
    if (inw(a, b, c) && (g[wi(a, b, c)] & need)) out[n++] = wi(a, b, c);
  };
  if (fu & G_NODE) {
    for (int k = 0; k < 4; k++) {
      int dx = AXES[k][0], dz = AXES[k][1];
      add(x + dx, y, z + dz, G_NODE);
      if (forward) {
        bool side = inw(x + dx, y, z + dz) && (g[wi(x + dx, y, z + dz)] & G_ANY);
        if (!side) add(x + dx, y - 1, z + dz, G_NODE);
      } else {
        int vx = x - dx, vy = y + 1, vz = z - dz;
        bool side = inw(vx + dx, vy, vz + dz) && (g[wi(vx + dx, vy, vz + dz)] & G_ANY);
        if (!side) add(vx, vy, vz, G_NODE);
      }
    }
    for (int k = 0; k < 4; k++) {
      int ex = AXES[k][0], ez = AXES[k][1];
      u8 rk = (u8)(G_RAMP0 << k);
      add(x - ex, y, z - ez, rk);
      add(x + ex, y + 1, z + ez, rk);
    }
  }
  for (int k = 0; k < 4; k++) {
    u8 rk = (u8)(G_RAMP0 << k);
    if (!(fu & rk)) continue;
    int ex = AXES[k][0], ez = AXES[k][1];
    add(x + ex, y, z + ez, G_NODE);
    add(x - ex, y - 1, z - ez, G_NODE);
    add(x + ex, y + 1, z + ez, rk);
    add(x - ex, y - 1, z - ez, rk);
  }
  return n;
}

int nav_neighbours(const Row& r, int u, int* out) { return edges(r.g, u, true, out); }

void nav_dist(const Row& r, int start, bool forward, u8* dist) {
  for (int i = 0; i < NW; i++) dist[i] = FAR;
  if (start < 0) return;
  int16_t queue[NW];
  int head = 0, tail = 0;
  dist[start] = 0;
  queue[tail++] = (int16_t)start;
  int nb[32];
  while (head < tail) {
    int u = queue[head++];
    int d = dist[u];
    if (d >= STEPS) continue;
    int n = edges(r.g, u, forward, nb);
    for (int j = 0; j < n; j++) {
      int v = nb[j];
      if (dist[v] != FAR) continue;
      dist[v] = (u8)(d + 1);
      queue[tail++] = (int16_t)v;
    }
  }
}

void nav_centre(const Row& r, int u, float out[3]) {
  int x = u / (NY * NZ), y = (u / NZ) % NY, z = u % NZ;
  bool ramp = r.g[u] & G_RAMPS;
  out[0] = (float)(x + r.origin[0]);
  out[1] = (float)(y + r.origin[1]) + 0.5f - (ramp ? 0.5f : 0.0f);
  out[2] = (float)(z + r.origin[2]);
}

// The node to walk to: the target cell's node when reachable, else the
// reachable node nearest to it (fewest steps on a tie).
void nav_plan(M m, Row& r, int p) {
  nav_build(m, r, p);
  int me[3];
  bool on = nav_node_of(r, m.pos(p), me);
  nav_dist(r, on ? wi(me[0], me[1], me[2]) : -1, true, r.from_me);
  r.goal = -1;
  r.goal_is_tgt = 0;
  if (!r.has_tgt || !on) {
    for (int i = 0; i < NW; i++) r.to_goal[i] = FAR;
    return;
  }
  int ti[3];
  bool inside = nav_index(r, r.tgt, ti);
  int t = wi(ti[0], ti[1], ti[2]);
  if (inside && r.from_me[t] < FAR) {
    r.goal = t;
    r.goal_is_tgt = 1;
  } else {
    float best = 1e30f;
    for (int u = 0; u < NW; u++) {
      if (r.from_me[u] == FAR) continue;
      int x = u / (NY * NZ), y = (u / NZ) % NY, z = u % NZ;
      float dx = (float)(x + r.origin[0] - r.tgt[0]), dy = (float)(y + r.origin[1] - r.tgt[1]);
      float dz = (float)(z + r.origin[2] - r.tgt[2]);
      float d = std::sqrt(dx * dx + dy * dy + dz * dz) + 0.01f * (float)r.from_me[u];
      if (d < best) {
        best = d;
        r.goal = u;
      }
    }
  }
  nav_dist(r, r.goal, false, r.to_goal);
}

}  // namespace fb
}  // namespace irr
