// The C interface rl/free/fenv.py loads with ctypes: the free bot's whole
// decision loop over a batch, one match per thread (OpenMP).
#include <omp.h>

#include <cmath>
#include <string>

#include "fb.h"

using namespace irr;
using namespace irr::fb;

#define API extern "C" __declspec(dllexport)

// "flat,local,arena,mask,heads...,terms,reward_terms"
API const char* fb_sizes() {
  static std::string s;
  if (s.empty()) {
    s = std::to_string(FLAT) + "," + std::to_string(LOCAL) + "," + std::to_string(ARENA) + "," +
        std::to_string(MASK_SIZE);
    for (int h = 0; h < N_HEADS; h++) s += "," + std::to_string(HEAD_N[h]);
    s += "," + std::to_string(N_TERMS) + "," + std::to_string(REWARD_TERMS);
  }
  return s.c_str();
}

API FB* fb_new(int E, uint64_t seed) {
  FB* fb = new FB();
  fb->E = E;
  fb->rows = new Row[(size_t)E * 2];
  fb->envs = new Env[(size_t)E];
  for (int e = 0; e < E; e++) fb->envs[e].rng = seed * 0x9E3779B97F4A7C15ull + (uint64_t)e * 0xD1B54A32D192ED03ull + 1;
  return fb;
}

API void fb_free(FB* fb) {
  delete[] fb->rows;
  delete[] fb->envs;
  delete fb;
}

API void fb_config(FB* fb, int target_points, double max_seconds, double random_start) {
  fb->cfg.target_points = target_points;
  fb->cfg.max_seconds = max_seconds;
  fb->cfg.random_start = random_start;
}

// New games in the masked matches (all when mask is null).
API void fb_reset(Batch* b, FB* fb, const u8* mask) {
#pragma omp parallel for schedule(static)
  for (int e = 0; e < b->E; e++)
    if (!mask || mask[e]) env_reset(M{b, e}, *fb, e);
}

// Spread the games' clocks (a fresh batch would otherwise end every game on the same decision).
API void fb_stagger(Batch* b, FB* fb) {
  for (int e = 0; e < b->E; e++) {
    Env& ev = fb->envs[e];
    ev.rng ^= ev.rng << 13;
    ev.rng ^= ev.rng >> 7;
    ev.rng ^= ev.rng << 17;
    ev.ticks = (i64)(ev.rng % (uint64_t)(fb->cfg.max_seconds * TICKS_PER_SECOND * 0.9));
  }
}

// Sight memory for the decision, then every row's observation and masks.
API void fb_observe(Batch* b, FB* fb, float* flat, u8* local, u8* arena, u8* mask) {
#pragma omp parallel for schedule(dynamic, 16)
  for (int e = 0; e < b->E; e++) {
    M m{b, e};
    memory_update(m, DECISION_TICKS * DT);
    for (int p = 0; p < 2; p++) {
      i64 i = e * 2 + p;
      observe(m, *fb, e, p, flat + i * FLAT, local + i * LOCAL, arena + i * ARENA, mask + i * MASK_SIZE);
    }
  }
}

// One decision: actions (E, 2, N_HEADS) int32 -> terms (E, 2, N_TERMS) (zeroed
// here), result (E,) 0 going on / 1 won / 2 draw, winner (E,) 0 / 1 / -1.
API void fb_step(Batch* b, FB* fb, const int* actions, float* terms, int* result, int* winner) {
#pragma omp parallel for schedule(dynamic, 16)
  for (int e = 0; e < b->E; e++) {
    float* t = terms + (i64)e * 2 * N_TERMS;
    for (int i = 0; i < 2 * N_TERMS; i++) t[i] = 0;
    result[e] = env_step(M{b, e}, *fb, e, actions + (i64)e * 2 * N_HEADS, t, &winner[e]);
  }
}

// The pilot's chosen cell of a build head (tests).
API void fb_build_target(Batch* b, int e, int p, int build, i64* cell, float* pt) {
  build_target(M{b, e}, p, build, cell, pt);
}

// Parity probes (rl/free/fexport.py). Per row: has_tgt, tgt x y z, the game's
// ticks, and the camera position (x1000) the observation aimed from.
API void fb_probe(Batch* b, FB* fb, i64* out) {
  for (int e = 0; e < b->E; e++)
    for (int p = 0; p < 2; p++) {
      const Row& r = fb->rows[e * 2 + p];
      i64* o = out + (e * 2 + p) * 8;
      double c[3];
      cam_pos(M{b, e}, p, c);
      o[0] = r.has_tgt;
      o[1] = r.tgt[0];
      o[2] = r.tgt[1];
      o[3] = r.tgt[2];
      o[4] = fb->envs[e].ticks;
      for (int i = 0; i < 3; i++) o[5 + i] = (i64)std::llround(c[i] * 1e6);
    }
}

// The first tick a decision would play (keys, turn), on copies of the rows:
// nothing in the match or the rows changes.
API void fb_first_tick(Batch* b, FB* fb, const int* actions, i64* bits, double* dyaw, double* dpitch) {
  for (int e = 0; e < b->E; e++)
    for (int p = 0; p < 2; p++) {
      int i = e * 2 + p;
      Row* r = new Row(fb->rows[i]);
      pilot_begin(M{b, e}, *r, p, actions + (i64)i * N_HEADS);
      pilot_tick(M{b, e}, *r, p, 0, &bits[i], &dyaw[i], &dpitch[i]);
      delete r;
    }
}
