// Pieces of one match (sim/world.py World): P slots holding a cell, kind, ramp
// direction, owner, insertion order (seq) and damage, plus build points per
// player. A private hash finds a cell's slot; registry order (seq order) is
// cached until the pieces change.
#include "irr.h"

namespace irr {

i64 build_cost(i64 cell_y) {
  i64 layer = cell_y - LINE_Y;
  i64 q = layer >= 0 ? layer / LAYERS_PER_COST : -((-layer + LAYERS_PER_COST - 1) / LAYERS_PER_COST);
  return (q < 0 ? 0 : q) + 1;
}

static inline uint32_t key_of(i64 x, i64 y, i64 z) {
  return (uint32_t)((x + 512) & 1023) | ((uint32_t)((y + 512) & 1023) << 10) | ((uint32_t)((z + 512) & 1023) << 20);
}

static inline uint32_t hash_of(uint32_t k) {
  k ^= k >> 15;
  k *= 0x2c1b3c6dU;
  k ^= k >> 12;
  return k & (HASH_SIZE - 1);
}

static inline int16_t* table(M m) { return m.b->hash + (i64)m.e * HASH_SIZE; }

static void hash_insert(M m, int slot) {
  int16_t* t = table(m);
  const i64* c = m.cell(slot);
  uint32_t h = hash_of(key_of(c[0], c[1], c[2]));
  while (t[h] >= 0) h = (h + 1) & (HASH_SIZE - 1);
  t[h] = (int16_t)slot;
}

void world_reindex(M m) {
  int16_t* t = table(m);
  for (int i = 0; i < HASH_SIZE; i++) t[i] = -1;
  for (int s = 0; s < m.b->P; s++)
    if (m.kind(s) != EMPTY) hash_insert(m, s);
  m.b->order_ok[m.e] = 0;
}

int world_find(M m, i64 x, i64 y, i64 z) {
  const int16_t* t = table(m);
  uint32_t k = key_of(x, y, z);
  uint32_t h = hash_of(k);
  while (t[h] >= 0) {
    int s = t[h];
    const i64* c = m.cell(s);
    if (c[0] == x && c[1] == y && c[2] == z && m.kind(s) != EMPTY) return s;
    h = (h + 1) & (HASH_SIZE - 1);
  }
  return -1;
}

int world_kind_at(M m, i64 x, i64 y, i64 z) {
  int s = world_find(m, x, y, z);
  return s < 0 ? EMPTY : (int)m.kind(s);
}

void world_reset(M m) {
  int P = m.b->P;
  for (int s = 0; s < P; s++) {
    m.kind(s) = EMPTY;
    m.damaged(s) = 0;
    m.owner(s) = 0;
    m.rdir(s) = 0;
    i64* c = m.cell(s);
    c[0] = c[1] = c[2] = 0;
    m.seq(s) = s;
  }
  // SeedLayout.pieces(): the two spawn floors, or the whole old line (Batch::line).
  int n = 0;
  for (int i = 0; i < LINE_LENGTH && n < P; i++) {
    if (!seed_cell(m.b->line, i, LINE_Y, 0)) continue;
    i64* c = m.cell(n);
    c[0] = i;
    c[1] = LINE_Y;
    c[2] = 0;
    m.kind(n) = FLOOR;
    n++;
  }
  m.w_quota(0) = m.w_quota(1) = PLAYER_SHARE;
  world_reindex(m);
}

bool world_add(M m, i64 x, i64 y, i64 z, int kind, int rdir, int owner) {
  if (world_find(m, x, y, z) >= 0) return false;
  int P = m.b->P;
  int slot = -1;
  i64 top = 0;
  for (int s = 0; s < P; s++) {
    if (slot < 0 && m.kind(s) == EMPTY) slot = s;
    if (s == 0 || m.seq(s) > top) top = m.seq(s);
  }
  if (slot < 0) return false;
  i64* c = m.cell(slot);
  c[0] = x;
  c[1] = y;
  c[2] = z;
  m.kind(slot) = kind;
  m.rdir(slot) = rdir;
  m.owner(slot) = owner;
  m.damaged(slot) = 0;
  m.seq(slot) = top + 1;
  if (owner > 0) m.w_quota(owner - 1) -= build_cost(y);
  // A slot can't be both empty in the table and refilled: rebuild keeps it simple
  // and exact (removed slots leave tombstones otherwise).
  world_reindex(m);
  return true;
}

bool world_remove(M m, i64 x, i64 y, i64 z, int breaker) {
  int s = world_find(m, x, y, z);
  if (s < 0) return false;
  if (m.owner(s) > 0 && breaker >= 1 && breaker <= 2) m.w_quota(breaker - 1) += build_cost(y);
  m.kind(s) = EMPTY;
  m.owner(s) = 0;
  m.damaged(s) = 0;
  world_reindex(m);
  return true;
}

void world_hit(M m, i64 x, i64 y, i64 z, bool heavy, int breaker) {
  int s = world_find(m, x, y, z);
  if (s < 0) return;
  bool was = m.damaged(s) != 0;
  if (!(heavy || was)) {
    m.damaged(s) = 1;
    return;
  }
  world_remove(m, x, y, z, breaker);
}

int world_ordered(M m, const int16_t** slots) {
  int16_t* o = m.b->order + (i64)m.e * m.b->P;
  if (!m.b->order_ok[m.e]) {
    int n = 0;
    for (int s = 0; s < m.b->P; s++) {
      if (m.kind(s) == EMPTY) continue;
      // Insertion sort by seq (few pieces, nearly sorted).
      int j = n++;
      while (j > 0 && m.seq(o[j - 1]) > m.seq(s)) {
        o[j] = o[j - 1];
        j--;
      }
      o[j] = (int16_t)s;
    }
    m.b->order_n[m.e] = (int16_t)n;
    m.b->order_ok[m.e] = 1;
  }
  *slots = o;
  return m.b->order_n[m.e];
}

}  // namespace irr
