// What is in the hand and in the purse: HeldItems' switching rules
// (player/held_items.gd), the shop (player/shop_rules.gd, player_shop_net.gd)
// and the teleport stock (player_teleport_net.gd).
#include "irr.h"

namespace irr {

// HeldItems.ORDER: the wheel's order.
static const int ORDER[ITEMS] = {BAT, BUILD, CROSS, ORTHO, ZONE, IMPULSE, SMOKE};

static inline bool is_teleport(i64 item) { return item >= CROSS; }

static i64 count(M m, int p, i64 item) {
  if (is_teleport(item)) return m.tp_seen_stock(p)[item - CROSS];
  return item == SMOKE ? m.smoke_left(p) : (item == IMPULSE ? m.impulse_left(p) : -1);
}

static bool has(M m, int p, i64 item) {
  return is_teleport(item) ? m.tp_seen_owned(p)[item - CROSS] > 0 : count(m, p, item) != 0;
}

void equip(M m, int p, int item) {
  if (item == m.item(p) || !has(m, p, item)) return;
  i64* b = m.before(p);
  i64 kept[8];
  int n = 0;
  kept[n++] = m.item(p);
  for (int i = 0; i < m.before_n(p) && n < 8; i++)
    if (b[i] != item) kept[n++] = b[i];
  for (int i = 0; i < n; i++) b[i] = kept[i];
  m.before_n(p) = n;
  m.item(p) = item;
}

void cycle(M m, int p, int step) {
  int at = 0;
  while (ORDER[at] != m.item(p)) at++;
  for (int i = 1; i < ITEMS; i++) {
    int item = ORDER[((at + step * i) % ITEMS + ITEMS) % ITEMS];
    if (!has(m, p, item)) continue;
    equip(m, p, item);
    return;
  }
}

static void go_back(M m, int p) {
  i64* b = m.before(p);
  while (m.before_n(p) > 0) {
    i64 item = b[0];
    m.before_n(p) -= 1;
    for (int i = 0; i < m.before_n(p); i++) b[i] = b[i + 1];
    if (item != m.item(p) && count(m, p, item) != 0) {
      m.item(p) = item;
      return;
    }
  }
  m.item(p) = BAT;
}

void set_smoke_left(M m, int p, i64 value) {
  m.smoke_left(p) = value < 0 ? 0 : value;
  if (!has(m, p, m.item(p))) go_back(m, p);
}

void set_impulse_left(M m, int p, i64 value) {
  m.impulse_left(p) = value < 0 ? 0 : value;
  if (!has(m, p, m.item(p))) go_back(m, p);
}

i64 tp_count(M m, int p, int kind, int state) {
  i64 n = 0;
  for (int i = 0; i < TP_MAX; i++) n += m.tp_state(i) == state && m.tp_kind(i) == kind && m.tp_owner(i) == p + 1;
  return n;
}

// _share_teleport_stock, then HeldItems.set_teleports.
void share_teleports(M m, int p) {
  i64 *stock = m.tp_seen_stock(p), *owned = m.tp_seen_owned(p);
  i64 held = m.item(p);
  int picked_up = -1;
  bool ran_out = false;
  for (int k = 0; k < TP_KINDS; k++) {
    i64 s = tp_count(m, p, k, TP_STOCK), o = s + tp_count(m, p, k, TP_PLACED);
    if (s > stock[k] && o == owned[k]) picked_up = CROSS + k;
    if (held == CROSS + k) ran_out = stock[k] > 0 && s == 0;
    stock[k] = s;
    owned[k] = o;
  }
  if (picked_up >= 0 && is_teleport(held)) equip(m, p, picked_up);
  if (ran_out || !has(m, p, m.item(p))) go_back(m, p);
}

void buy(M m, int p, int good) {
  i64 have = m.buy(p)[good];
  if (good >= BUY_CROSS)
    have += tp_count(m, p, good - BUY_CROSS, TP_STOCK) + tp_count(m, p, good - BUY_CROSS, TP_PLACED);
  if (m.credits(p) < PRICES[good] || have >= MOST[good]) return;
  m.credits(p) -= PRICES[good];
  m.buy(p)[good] += 1;
}

void refund(M m, int p, int good) {
  if (m.buy(p)[good] <= 0) return;
  m.credits(p) += PRICES[good];
  m.buy(p)[good] -= 1;
}

i64 build_price(M m) {
  if (m.b->free_items) return 0;
  int i = (int)(m.match_time() / BUILD_PRICE_STEP);
  return BUILD_PRICES[i < 0 ? 0 : (i > 11 ? 11 : i)];
}

// _server_reset_wallet, with _server_clear_teleport_stock.
void reset_wallet(M m, int p) {
  m.credits(p) = START_CREDITS;
  m.bricks(p) = START_BRICKS;
  m.mint_pays(p) = 0;
  for (int g = 0; g < GOODS; g++) m.buy(p)[g] = 0;
  for (int i = 0; i < TP_MAX; i++)
    if (m.tp_state(i) == TP_STOCK && m.tp_owner(i) == p + 1) m.tp_state(i) = TP_NONE;
  share_teleports(m, p);
}

// PlayerShopNet._server_equip, or with `more` (back from walking off) _server_equip_more.
void server_equip(M m, int p, bool more) {
  i64* pending = m.buy(p);
  const bool free = m.b->free_items;
  for (int k = 0; k < TP_KINDS; k++)
    for (i64 n = 0; n < pending[BUY_CROSS + k]; n++)
      for (int i = 0; i < TP_MAX; i++) {
        if (m.tp_state(i) != TP_NONE) continue;
        m.tp_state(i) = TP_STOCK;
        m.tp_kind(i) = k;
        m.tp_owner(i) = p + 1;
        m.tp_id(i) = ++m.tp_last();
        m.tp_seq(i) = ++m.seq();
        break;
      }
  share_teleports(m, p);
  i64 smokes = free ? SMOKE_PER_LIFE : pending[BUY_SMOKE], impulses = free ? IMPULSE_PER_LIFE : pending[BUY_IMPULSE];
  if (more) smokes = m.smoke_left(p) + pending[BUY_SMOKE], impulses = m.impulse_left(p) + pending[BUY_IMPULSE];
  m.slide_left(p) = pending[BUY_SLIDE] + (more ? m.slide_left(p) : 0);
  for (int g = 0; g < GOODS; g++) pending[g] = 0;
  m.has_bat(p) = 1;
  set_smoke_left(m, p, smokes);
  set_impulse_left(m, p, impulses);
}

}  // namespace irr
