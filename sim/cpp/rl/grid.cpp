// The walk graph around each player (rl/nav.py Grid): a window of cells around
// the cell under its feet, nodes are floors (with no ramp above) and ramps,
// edges the moves a body makes without jumping. Breadth-first search with a
// small queue on the stack instead of nav.py's shifted boolean grids.
#include "rl.h"

namespace irr {
namespace rl {

void py_camera_pos(const float* pos, float yaw, float out[3]) {
  float s = fsin(yaw), c = fcos(yaw);
  float ox = (float)CAMERA_OFFSET[0], oy = (float)CAMERA_OFFSET[1], oz = (float)CAMERA_OFFSET[2];
  out[0] = pos[0] + (ox * c + oz * s);
  out[1] = pos[1] + oy;
  out[2] = pos[2] + ((-ox) * s + oz * c);
}

void py_target_center(const float* pos, float yaw, float out[3]) {
  float s = fsin(yaw), c = fcos(yaw);
  float ox = (float)SHAPE_OFFSET[0], oy = (float)SHAPE_OFFSET[1], oz = (float)SHAPE_OFFSET[2];
  out[0] = pos[0] + (ox * c + oz * s);
  out[1] = pos[1] + oy;
  out[2] = pos[2] + ((-ox) * s + oz * c);
}

void base_cell(const float* pos, i64 out[3]) {
  out[0] = rint64(pos[0] - 0.0f);
  out[1] = rint64(pos[1] - 0.5f);
  out[2] = rint64(pos[2] - 0.0f);
}

void grid_build(M m, R r, int p) {
  i64 c[3];
  base_cell(m.pos(p), c);
  i64* o = r.origin();
  o[0] = c[0] - HX;
  o[1] = c[1] - HY;
  o[2] = c[2] - HZ;
  u8* g = r.g();
  for (int i = 0; i < NG; i++) g[i] = 0;
  for (int s = 0; s < m.b->P; s++) {
    i64 kind = m.kind(s);
    if (kind == EMPTY) continue;
    const i64* w = m.cell(s);
    i64 dx = w[0] - o[0], dy = w[1] - o[1], dz = w[2] - o[2];
    if (dx < 0 || dx >= NX || dy < 0 || dy >= NY || dz < 0 || dz >= NZ) continue;
    g[gi((int)dx, (int)dy, (int)dz)] |= kind == RAMP ? (u8)(G_RAMP0 << m.rdir(s)) : G_FLOOR;
  }
  for (int x = 0; x < NX; x++)
    for (int y = 0; y < NY; y++)
      for (int z = 0; z < NZ; z++) {
        u8& f = g[gi(x, y, z)];
        bool ramp_above = y + 1 < NY && (g[gi(x, y + 1, z)] & G_RAMPS);
        if ((f & G_FLOOR) && !ramp_above) f |= G_NODE;
      }
}

bool grid_index(R r, const i64* cell, int idx[3]) {
  const i64* o = r.origin();
  const int n[3] = {NX, NY, NZ};
  bool inside = true;
  for (int i = 0; i < 3; i++) {
    i64 v = cell[i] - o[i];
    if (v < 0 || v >= n[i]) inside = false;
    idx[i] = (int)(v < 0 ? 0 : (v > n[i] - 1 ? n[i] - 1 : v));
  }
  return inside;
}

bool node_of(R r, const float* pos, int idx[3]) {
  i64 bc[3];
  base_cell(pos, bc);
  int i[3];
  bool inside = grid_index(r, bc, i);
  const u8* g = r.g();
  bool here = inside && (g[gi(i[0], i[1], i[2])] & G_ANY);
  int uy = i[1] + 1;
  bool up_in = uy < NY;
  if (uy > NY - 1) uy = NY - 1;
  bool ramp_up = up_in && inside && !here && (g[gi(i[0], uy, i[2])] & G_RAMPS);
  idx[0] = i[0];
  idx[1] = ramp_up ? uy : i[1];
  idx[2] = i[2];
  return here || ramp_up;
}

static inline bool inw(int x, int y, int z) { return x >= 0 && x < NX && y >= 0 && y < NY && z >= 0 && z < NZ; }

// Moves from node u (forward), or moves into u (backward: only the drop differs).
static int edges(const u8* g, int u, bool forward, int* out) {
  int x = u / (NY * NZ), y = (u / NZ) % NY, z = u % NZ;
  u8 fu = g[u];
  int n = 0;
  auto add = [&](int a, int b, int c, u8 need) {
    if (inw(a, b, c) && (g[gi(a, b, c)] & need)) out[n++] = gi(a, b, c);
  };
  if (fu & G_NODE) {
    for (int k = 0; k < 4; k++) {
      int dx = AXES[k][0], dz = AXES[k][1];
      add(x + dx, y, z + dz, G_NODE);
      if (forward) {
        bool side = inw(x + dx, y, z + dz) && (g[gi(x + dx, y, z + dz)] & G_ANY);
        if (!side) add(x + dx, y - 1, z + dz, G_NODE);
      } else {
        // v = u + (-dx, 1, -dz) drops onto u when the cell beside v (toward u) is open.
        int vx = x - dx, vy = y + 1, vz = z - dz;
        bool side = inw(vx + dx, vy, vz + dz) && (g[gi(vx + dx, vy, vz + dz)] & G_ANY);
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

int neighbours(R r, int u, int* out) { return edges(r.g(), u, true, out); }

void distances(R r, int start, bool valid, bool forward, u8* dist) {
  for (int i = 0; i < NG; i++) dist[i] = FAR;
  if (!valid) return;
  const u8* g = r.g();
  int16_t queue[NG];
  int head = 0, tail = 0;
  dist[start] = 0;
  queue[tail++] = (int16_t)start;
  int nb[32];
  while (head < tail) {
    int u = queue[head++];
    int d = dist[u];
    if (d >= STEPS) continue;
    int n = edges(g, u, forward, nb);
    for (int j = 0; j < n; j++) {
      int v = nb[j];
      if (dist[v] != FAR) continue;
      dist[v] = (u8)(d + 1);
      queue[tail++] = (int16_t)v;
    }
  }
}

void centre(R r, const int idx[3], float out[3]) {
  const i64* o = r.origin();
  bool ramp = r.g()[gi(idx[0], idx[1], idx[2])] & G_RAMPS;
  out[0] = (float)(idx[0] + o[0]);
  out[1] = ((float)(idx[1] + o[1]) + 0.5f) - (ramp ? 0.5f : 0.0f);
  out[2] = (float)(idx[2] + o[2]);
}

}  // namespace rl
}  // namespace irr
