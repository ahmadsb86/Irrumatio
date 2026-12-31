// The C interface sim/native.py loads with ctypes. A batch of E matches is
// stepped one match per thread (OpenMP); the per-match state lives in numpy
// buffers bound with irr_bind in IRR_FIELDS order.
#include <omp.h>

#include <cstdlib>
#include <cstring>
#include <string>

#include "irr.h"

using namespace irr;

#define API extern "C" __declspec(dllexport)

API const char* irr_fields() {
  static std::string s;
  if (s.empty()) {
#define IRR_DESC(name, T, dt, shape) s += std::string(#name) + ":" + dt + ":" + shape + ";";
    IRR_FIELDS(IRR_DESC)
#undef IRR_DESC
  }
  return s.c_str();
}

API Batch* irr_new(int E, int P) {
  if (P > MAX_SLOTS) return nullptr;
  Batch* b = new Batch();
  b->E = E;
  b->P = P;
  b->hash = (int16_t*)malloc(sizeof(int16_t) * (size_t)E * HASH_SIZE);
  b->order = (int16_t*)malloc(sizeof(int16_t) * (size_t)E * P);
  b->order_n = (int16_t*)calloc((size_t)E, sizeof(int16_t));
  b->order_ok = (u8*)calloc((size_t)E, 1);
  return b;
}

API void irr_free(Batch* b) {
  free(b->hash);
  free(b->order);
  free(b->order_n);
  free(b->order_ok);
  delete b;
}

API void irr_bind(Batch* b, void** ptrs) {
  int i = 0;
#define IRR_BIND(name, T, dt, shape) b->name = (T*)ptrs[i++];
  IRR_FIELDS(IRR_BIND)
#undef IRR_BIND
}

API void irr_set_threads(int n) { omp_set_num_threads(n > 0 ? n : omp_get_num_procs()); }
API void irr_set_bhop(Batch* b, int on) { b->bhop = on != 0; }
API void irr_set_line(Batch* b, int on) { b->line = on != 0; }
// PlayerShopNet.free_items, PlayerHealth.respawn_delay, MatchRules.buy_time.
API void irr_set_rules(Batch* b, int free_items, double respawn_delay, double buy_time) {
  b->free_items = free_items != 0;
  b->respawn_delay = respawn_delay;
  b->buy_time = buy_time;
}

// After Python changed world slots directly.
API void irr_reindex(Batch* b) {
#pragma omp parallel for schedule(static)
  for (int e = 0; e < b->E; e++) world_reindex(M{b, e});
}

API void irr_reset(Batch* b, const u8* mask) {
#pragma omp parallel for schedule(static)
  for (int e = 0; e < b->E; e++)
    if (!mask || mask[e]) match_reset(M{b, e});
}

// T whole frames (step + run_timers): bits (T, E, 2), dyaw / dpitch (T, E, 2) float64.
// `stride` is the element step between ticks (E * 2, or 0 to repeat one action).
API void irr_run(Batch* b, int T, const i64* bits, const double* dyaw, const double* dpitch, i64 stride) {
#pragma omp parallel for schedule(dynamic, 16)
  for (int e = 0; e < b->E; e++) {
    M m{b, e};
    for (int t = 0; t < T; t++) {
      i64 o = stride * t + e * 2;
      match_step(m, bits + o, dyaw + o, dpitch + o);
      run_timers(m);
    }
  }
}

// One physics tick without the idle frame (Match.step), then (Match.run_timers).
API void irr_step_only(Batch* b, const i64* bits, const double* dyaw, const double* dpitch) {
#pragma omp parallel for schedule(dynamic, 16)
  for (int e = 0; e < b->E; e++) match_step(M{b, e}, bits + e * 2, dyaw + e * 2, dpitch + e * 2);
}

API void irr_run_timers(Batch* b) {
#pragma omp parallel for schedule(static)
  for (int e = 0; e < b->E; e++) run_timers(M{b, e});
}

// World edits per masked match: cells (E, 3), kind / rdir / owner (E,); ok (E,) out.
API void irr_world_add(Batch* b, const u8* mask, const i64* cells, const i64* kind, const i64* rdir, const i64* owner,
                       u8* ok) {
  for (int e = 0; e < b->E; e++) {
    bool r = false;
    if (mask[e]) r = world_add(M{b, e}, cells[e * 3], cells[e * 3 + 1], cells[e * 3 + 2], (int)kind[e], (int)rdir[e], (int)owner[e]);
    if (ok) ok[e] = r;
  }
}

API void irr_world_remove(Batch* b, const u8* mask, const i64* cells, const i64*, u8* ok) {
  for (int e = 0; e < b->E; e++) {
    bool r = false;
    if (mask[e]) r = world_remove(M{b, e}, cells[e * 3], cells[e * 3 + 1], cells[e * 3 + 2]);
    if (ok) ok[e] = r;
  }
}

API void irr_visible(Batch* b, u8* out) {
#pragma omp parallel for schedule(static)
  for (int e = 0; e < b->E; e++)
    for (int p = 0; p < 2; p++) out[e * 2 + p] = visible(M{b, e}, p);
}

API void irr_purse(Batch* b, i64* out) {
  for (int e = 0; e < b->E; e++)
    for (int p = 0; p < 2; p++) out[e * 2 + p] = purse(M{b, e}, p);
}

API void irr_memory_reset(Batch* b, const u8* mask) {
  for (int e = 0; e < b->E; e++)
    if (!mask || mask[e]) memory_reset(M{b, e});
}

API void irr_memory_update(Batch* b, double seconds) {
#pragma omp parallel for schedule(static)
  for (int e = 0; e < b->E; e++) memory_update(M{b, e}, seconds);
}

// Test hooks for parity checks against the Python sim.
API double irr_test_piece_hit(Batch* b, int e, int s, const double* o, const double* d) {
  return piece_hit(M{b, e}, s, o, d);
}
API void irr_test_build_ray(Batch* b, int e, int p) { update_build_ray(M{b, e}, p); }
