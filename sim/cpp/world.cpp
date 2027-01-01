// Pieces of one match: P slots holding a cell, kind, ramp
// direction, owner, insertion order (seq) and damage. A private hash finds a cell's slot; registry order (seq order) is
// cached until the pieces change.
#include "irr.h"

namespace irr {

// SeedLayout: the mints, in mint_cells() order (the host's, then its twin; the centre one last).
const i64 MINT[MINTS][3] = {{9, LINE_Y, -5}, {LINE_LENGTH - 1 - 9, LINE_Y, 5}, {16, LINE_Y, 6}, {LINE_LENGTH - 1 - 16, LINE_Y, -6}, {LINE_LENGTH / 2, LINE_Y + 1, 0}};

bool flag_cell(M m, i64 x, i64 y, i64 z) {
  const i64 far_ = m.b->line ? 0 : FLAG_FLOORS / 2 * FLAG_STEP;
  return y == LINE_Y && (x == 0 || x == LINE_LENGTH - 1) && llabs(z) <= far_ && z % FLAG_STEP == 0;
}

bool fixed_cell(M m, i64 x, i64 y, i64 z) {
  if (flag_cell(m, x, y, z)) return true;
  if (m.b->line) return false;
  for (int i = 0; i < MINTS; i++)
    if (MINT[i][0] == x && MINT[i][1] == y && MINT[i][2] == z) return true;
  return false;
}

bool seed_cell(M m, i64 x, i64 y, i64 z) {
  if (m.b->line) return y == LINE_Y && z == 0 && x >= 0 && x < LINE_LENGTH;
  return fixed_cell(m, x, y, z);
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
  // SeedLayout.pieces(): the flag floors and the mints, or the whole old line (Batch::line).
  int n = 0;
  auto put = [&](i64 x, i64 y, i64 z) {
    i64* c = m.cell(n);
    c[0] = x;
    c[1] = y;
    c[2] = z;
    m.kind(n++) = FLOOR;
  };
  if (m.b->line) {
    for (int i = 0; i < LINE_LENGTH; i++) put(i, LINE_Y, 0);
  } else {
    for (int team = 0; team < 2; team++)
      for (int i = -FLAG_FLOORS / 2; i <= FLAG_FLOORS / 2; i++) put(team == 0 ? 0 : LINE_LENGTH - 1, LINE_Y, i * FLAG_STEP);
    for (int i = 0; i < MINTS; i++) put(MINT[i][0], MINT[i][1], MINT[i][2]);
  }
  m.w_version() += 1;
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
  if (slot < 0) {
    m.near_overflow(owner == 2 ? 1 : 0) += 1;  // no room: give the batch more slots
    return false;
  }
  i64* c = m.cell(slot);
  c[0] = x;
  c[1] = y;
  c[2] = z;
  m.kind(slot) = kind;
  m.rdir(slot) = rdir;
  m.owner(slot) = seed_cell(m, x, y, z) ? 0 : owner;
  m.damaged(slot) = 0;
  m.seq(slot) = top + 1;
  m.w_version() += 1;
  hash_insert(m, slot);  // removals rebuild the table, so there are no tombstones
  m.b->order_ok[m.e] = 0;
  return true;
}

bool world_remove(M m, i64 x, i64 y, i64 z) {
  int s = world_find(m, x, y, z);
  if (s < 0) return false;
  m.kind(s) = EMPTY;
  m.owner(s) = 0;
  m.damaged(s) = 0;
  m.w_version() += 1;
  world_reindex(m);
  return true;
}

// _server_hit_piece: never a flag floor, a mint or a floor with a teleport;
// whoever breaks a piece is paid the price of one build.
void world_hit(M m, i64 x, i64 y, i64 z, bool heavy, int breaker) {
  int s = world_find(m, x, y, z);
  if (s < 0 || fixed_cell(m, x, y, z) || tp_at(m, x, y, z)) return;
  if (!(heavy || m.damaged(s))) {
    m.damaged(s) = 1;
    return;
  }
  world_remove(m, x, y, z);
  m.breaks(breaker - 1) += 1;
  m.bricks(breaker - 1) += build_price(m);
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
