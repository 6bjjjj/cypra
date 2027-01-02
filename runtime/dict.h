/* dict[K, V], and the hash table shared with set.h.
   Parameters: D (struct typedef'd with CY_DICT_FIELDS(E)), E (typedef'd with CY_DICT_ENTRY), K, V, D_TID, E_TID (ARRAY buffer
   of entries), K_HASH(k), K_EQ(a, b), K_REPR(sb, k) (appends to the CySB* sb), optional V_EQ(a, b).

   Entries are stored in insertion order; `used` counts them including holes, `cap` is the limit before the next rehash. The last
   entry is never a hole. Entries that are not live are all zero.
   A table with room for at most CY_FEW entries has no index (NULL; mask is 0): byte e of `tags` holds bits of the hash of entry e and is never 0
   for a live one, 0 for all others, so that one comparison finds the entry. An empty table without entries looks the same.
   The index of a larger one is an open-addressing table of mask + 1 slots in groups of 4 that are compared at once. It is at most half full:
   fuller tables mispredict more branches, and entries take most of the memory anyway. A slot
   is 0 when empty, otherwise entry number + 1 in the bits of `mask` and hash bits 32.. in the bits above: almost every wrong
   entry is rejected without touching it. A key lives in the first group from its home group on that had an empty slot; removal
   restores this, so there are no tombstones and holes are never indexed. d->index points to two unused slots, which puts the
   groups that follow on 16-byte boundaries.

   K_EXACT(hash), when it is defined, says that keys with this hash are equal without a look at them. K_QUICK(a, b) and K_LONG(k), see textkey.h.
   K_HASH must mix well into all 64 bits (cy_mix). K_HASH, K_EQ and V_EQ may run user code that throws or changes the table:
   nothing is modified while they run, and a probe starts over if the table changed under it. h.flags counts the changes of
   the set of keys. */
#ifndef CY_CAT
#define CY_CAT_(a, b) a##b
#define CY_CAT(a, b) CY_CAT_(a, b)
#endif
/* GCC merges functions with equal code (-fipa-icf) but may then specialise the survivor for the arguments of only some of the
   callers: 16.2 at -O2 and -O3 made [1] * 1000 write as many elements as [0.5] * 100000 elsewhere in the program. */
#ifndef CY_FN
#if defined(__has_attribute)
#if __has_attribute(no_icf)
#define CY_FN __attribute__((unused, no_icf))
#endif
#endif
#ifndef CY_FN
#define CY_FN CY_UNUSED
#endif
#endif

#ifndef CY_DICT_COMMON_
#define CY_DICT_COMMON_
#define CY_DICT_MAX ((i64)1 << 31)
#define CY_FAR_SLOTS ((i64)1 << 16) /* loops over the entries of larger tables fetch what the round CY_AHEAD rounds later needs */
#define CY_AHEAD 16
#define CY_INDEX_BYTES(size) (16 + (size_t)(size) * sizeof(u32)) /* object header, 2 unused slots, slots */
#define CY_SLOTS(d) ((d)->index + 2)
#define CY_FEW 8
/* The byte of a hash in `tags`, and the bits 7 of the bytes that are equal to it: exact, a byte next to a match is not taken for one */
static inline CY_FN u64 cy_tag(u64 hash) { const u64 t = hash >> 56; return t + (t == 0); }
static inline CY_FN u64 cy_tag_lanes(u64 tags, u64 hash) {
  const u64 low = 0x7F7F7F7F7F7F7F7Full, x = tags ^ cy_tag(hash) * 0x0101010101010101ull;
  return ~(((x & low) + low) | x | low);
}
static inline CY_FN i64 cy_first_tag(u64 lanes) { return __builtin_ctzll(lanes) >> 3; }

/* Sets of slots in a group: bit i << CY_LANE stands for slot i. */
typedef u32 CyGroup __attribute__((vector_size(16), aligned(4), may_alias));
#if defined(__SSE2__) && !defined(CY_NO_SSE)
#define CY_LANE 0
static inline CY_FN u64 cy_lanes(CyGroup m) { return (u64)(u32)__builtin_ia32_movmskps((float __attribute__((vector_size(16))))m); }
#else
#define CY_LANE 4
static inline CY_FN u64 cy_lanes(CyGroup m) {
  u16 half __attribute__((vector_size(8))) = __builtin_convertvector(m, __typeof__(half));
  u64 bits;
  memcpy(&bits, &half, sizeof bits);
  return bits & 0x0001000100010001ull;
}
#endif
static inline CY_FN u64 cy_first_lane(u64 lanes) { return (u64)__builtin_ctzll(lanes) >> CY_LANE; }
static inline CY_FN u64 cy_empty_lanes(const u32* slots) { return cy_lanes((CyGroup)(*(const CyGroup*)slots == 0)); }

/* First empty slot for a hash */
static inline CY_FN u64 cy_free_slot(const u32* slots, u64 mask, u64 hash) {
  for (u64 g = hash & mask & ~3ull;; g = (g + 4) & mask) {
    u64 empty = cy_empty_lanes(slots + g);
    if (CY_LIKELY(empty)) return g + cy_first_lane(empty);
  }
}
static inline CY_FN u32 cy_slot_value(u64 mask, u64 hash, i64 e) { return ((u32)(hash >> 32) & ~(u32)mask) | (u32)(e + 1); }
#endif

#define D_(name) CY_CAT(D, _##name)
#ifndef K_EXACT
#define K_EXACT(hash) false
#endif

/* ------------------------------------------------------------------ hash table */

static inline CY_FN u64 D_(hash_)(K key) { u64 h = K_HASH(key); return h + (h == 0); }

/* Entry number of the key and its index slot, or -1 and the empty slot where it belongs. The slot means nothing without an index. */
static inline CY_FN i64 D_(probe_)(D* d, K key, u64 hash, u64* slot) {
restart:;
  E* ents = d->ents;
  const u32* index = d->index;
  const u32 version = d->h.flags;
  const u64 mask = (u64)d->mask;
  *slot = 0;
  if (!index) {
    for (u64 match = cy_tag_lanes(d->tags, hash); match; match &= match - 1) {
      const i64 e = cy_first_tag(match);
      if (CY_UNLIKELY(ents[e].hash != hash)) continue;
      if (K_EXACT(hash)) return e;
      const bool same = K_EQ(ents[e].key, key);
      if (CY_UNLIKELY(d->h.flags != version)) goto restart; /* K_EQ changed the table */
      if (CY_LIKELY(same)) return e;
    }
    return -1;
  }
  const u32 *slots = index + 2, tag = (u32)(hash >> 32) & ~(u32)mask, low = (u32)mask;
  for (u64 g = hash & mask & ~3ull;; g = (g + 4) & mask) {
    for (u64 match = cy_lanes((CyGroup)((*(const CyGroup*)(slots + g) & ~low) == tag)); match; match &= match - 1) {
      u64 i = g + cy_first_lane(match);
      u32 s = slots[i];
      i64 e = (i64)(s & low) - 1;
      if (CY_UNLIKELY(e < 0) || CY_UNLIKELY(ents[e].hash != hash)) continue; /* an empty slot, or the same tag by chance */
      if (K_EXACT(hash)) { *slot = i; return e; }
      bool same = K_EQ(ents[e].key, key);
      if (CY_UNLIKELY(d->h.flags != version)) goto restart; /* K_EQ changed the table */
      if (CY_LIKELY(same)) { *slot = i; return e; }
    }
    u64 empty = cy_empty_lanes(slots + g);
    if (CY_LIKELY(empty)) { *slot = g + cy_first_lane(empty); return -1; }
  }
}

/* Rebuilds the tables with room for `need` entries and without holes. An allocation failure changes nothing. */
static CY_FN __attribute__((noinline)) void D_(rehash_)(D* d, i64 need) {
  if (need > CY_DICT_MAX) cy_raise(CY_E_MEMORY, NULL, "too many entries");
  i64 size = 0, used = d->used, n = 0; /* slots */
  if (need > CY_FEW) for (size = 4 * CY_FEW; size / 2 < need;) size *= 2;
  const i64 cap = size ? size / 2 : need > 5 ? CY_FEW : 5;
  u32* index = NULL;
  E* from = d->ents;
  E* ents = from;
  if (cap != d->cap) {
    size_t bytes = 8 + (size_t)cap * sizeof(E);
    if (size) index = (u32*)((char*)cy_alloc(CY_INDEX_BYTES(size), CY_T_BYTES) + 8);
    if (cap > d->cap && from) from = ents = (E*)((char*)cy_grow((char*)ents - 8, 8 + (size_t)used * sizeof(E), bytes) + 8);
    else ents = (E*)((char*)cy_alloc(bytes, E_TID) + 8);
  } else if (size) {
    index = d->index;
    memset(index, 0, CY_INDEX_BYTES(size) - 8);
  }
  if (from == ents && d->count == used) n = used;
  else for (i64 i = 0; i < used; i++) if (from[i].hash) ents[n++] = from[i];
  if (from == ents && n < used) memset(ents + n, 0, (size_t)(used - n) * sizeof(E));
  u64 mask = size ? (u64)size - 1 : 0, tags = 0;
  if (!size) for (i64 i = 0; i < n; i++) tags |= cy_tag(ents[i].hash) << 8 * i;
  const i64 ahead = size > CY_FAR_SLOTS ? CY_AHEAD : CY_DICT_MAX;
  if (size) for (i64 i = 0; i < n; i++) {
    if (i + ahead < n) __builtin_prefetch(index + 2 + (ents[i + ahead].hash & mask & ~3ull), 1);
    index[2 + cy_free_slot(index + 2, mask, ents[i].hash)] = cy_slot_value(mask, ents[i].hash, i);
  }
  d->ents = ents; d->index = index;
  d->used = n; d->cap = (u32)cap; d->mask = (i64)mask; d->tags = tags; d->first = 0;
  d->h.flags++;
}
/* Entry e, which is new or was moved there, gets a slot of the index or its byte in `tags`. */
static inline CY_FN void D_(note_)(D* d, u64 slot, u64 hash, i64 e) {
  if (d->index) CY_SLOTS(d)[slot] = cy_slot_value((u64)d->mask, hash, e);
  else d->tags |= cy_tag(hash) << 8 * e;
}

/* Makes room for one more entry: the table doubles, stays or shrinks depending on the number of holes. */
static CY_FN __attribute__((noinline)) void D_(expand_)(D* d) {
  i64 need = d->count + d->count / 2 + 1;
  D_(rehash_)(d, need > CY_DICT_MAX && d->count < CY_DICT_MAX ? CY_DICT_MAX : need);
}

/* A lookup reads a group of slots and an entry, one after the other. A loop that can tell its next keys
   fetches these for each of them some rounds early (compiler/src/cgen/ahead.rs), each step with the help of the one before it. The functions
   return the address to fetch, look only at the first group, change nothing and never fail. K_HASH must not run user code here. The prefetch
   itself has to stand in the loop: for GCC, a function that does nothing else has no effect, and it drops the calls. */
static inline CY_FN const u32* D_(ahead_slots)(D* d, K key) {
  return d->index ? CY_SLOTS(d) + (D_(hash_)(key) & (u64)d->mask & ~3ull) : NULL;
}
/* The entry that seems to have a key with this hash, or NULL */
static inline CY_FN E* D_(ahead_guess_)(D* d, u64 hash) {
  if (!d->index) return NULL;
  const u32 low = (u32)d->mask, tag = (u32)(hash >> 32) & ~low, *slots = CY_SLOTS(d) + (hash & (u64)d->mask & ~3ull);
  const u64 match = cy_lanes((CyGroup)((*(const CyGroup*)slots & ~low) == tag));
  const u32 s = match ? slots[cy_first_lane(match)] & low : 0;
  return s ? &d->ents[s - 1] : NULL;
}
static inline CY_FN E* D_(ahead_entry)(D* d, K key) { return D_(ahead_guess_)(d, D_(hash_)(key)); }
static inline CY_FN E* D_(ahead_find)(D* d, K key) {
  const u64 hash = D_(hash_)(key);
  E* e = D_(ahead_guess_)(d, hash);
  return e && e->hash == hash ? e : NULL;
}

/* The same for a loop that looks up all keys of the table `from`, whose hashes are known, in d. It is at entry i now. Always inline, or GCC
   drops the calls. */
CY_INLINE CY_FN void D_(ahead_loop_)(D* d, D* from, i64 i) {
  if (d->cap < CY_FAR_SLOTS || i + CY_AHEAD >= from->used) return;
  __builtin_prefetch(CY_SLOTS(d) + (from->ents[i + CY_AHEAD].hash & (u64)d->mask & ~3ull));
  const E* e = D_(ahead_guess_)(d, from->ents[i + CY_AHEAD / 2].hash);
  if (e) __builtin_prefetch(e);
}

/* Entry number of the key, added (with a zero value) when absent */
static inline CY_FN i64 D_(put_)(D* d, K key, u64 hash, bool* is_new) {
  u64 slot = 0;
  i64 e = D_(probe_)(d, key, hash, &slot);
  *is_new = e < 0;
  if (e >= 0) return e;
  if (CY_UNLIKELY(d->used == d->cap)) {
    D_(expand_)(d);
    if (d->index) slot = cy_free_slot(CY_SLOTS(d), (u64)d->mask, hash);
  }
  e = d->used++;
  d->count++;
  d->h.flags++;
  d->ents[e].hash = hash;
  d->ents[e].key = key;
  D_(note_)(d, slot, hash, e);
  return e;
}

#ifdef K_QUICK
#include "textkey.h"
#else
/* Entry number of the key, -1 when it has none */
static inline CY_FN i64 D_(entry_)(D* d, K key) {
  u64 slot, h = D_(hash_)(key);
  return D_(probe_)(d, key, h, &slot);
}
/* The same, added when absent */
static inline CY_FN i64 D_(enter_)(D* d, K key, bool* is_new) { return D_(put_)(d, key, D_(hash_)(key), is_new); }
#endif

/* Removes entry e, found at index slot i. If its group was full, later groups may hold keys that belong into the gap. */
static CY_FN void D_(remove_)(D* d, i64 e, u64 i) {
  E* ents = d->ents;
  if (d->index) {
    u32* slots = CY_SLOTS(d);
    const u64 mask = (u64)d->mask, groups = mask & ~3ull;
    for (u64 g = i & groups; CY_UNLIKELY(!cy_empty_lanes(slots + g));) {
      g = (g + 4) & mask;
      for (u64 j = g; j < g + 4; j++) {
        if (slots[j] == 0) continue;
        u64 home = ents[(slots[j] & mask) - 1].hash & groups;
        if (((g - home) & mask) >= ((g - (i & groups)) & mask)) { slots[i] = slots[j]; i = j; break; }
      }
    }
    slots[i] = 0;
  } else d->tags &= ~(0xFFull << 8 * e);
  memset(&ents[e], 0, sizeof(E));
  d->count--;
  d->h.flags++;
  while (d->used > 0 && ents[d->used - 1].hash == 0) d->used--;
  if (d->first > d->used) d->first = (u32)d->used;
  /* who asks for the oldest entry and takes it away, again and again, must not walk over all holes each time */
  if (e == (i64)d->first) while (d->first < d->used && ents[d->first].hash == 0) d->first++;
}

static inline CY_FN D* D_(new)(i64 cap) {
  D* d = cy_alloc(sizeof(D), D_TID);
  if (cap > 0) D_(rehash_)(d, cap);
  return d;
}
static inline CY_FN bool D_(has)(D* d, K key) { return D_(entry_)(d, key) >= 0; }
static CY_FN bool D_(del)(D* d, K key) {
  u64 slot, h = D_(hash_)(key);
  i64 e = D_(probe_)(d, key, h, &slot);
  if (e < 0) return false;
  D_(remove_)(d, e, slot);
  return true;
}
/* Index of the next live entry from pos on, or -1 */
static inline CY_FN i64 D_(next)(D* d, i64 pos) {
  if (pos < d->first) pos = d->first;
  for (; pos < d->used; pos++) if (d->ents[pos].hash) return pos;
  return -1;
}
/* Removes and returns the last entry, or the first one */
static CY_FN bool D_(pop_at_)(D* d, E* out, bool last) {
  if (d->count == 0) return false;
  i64 e = last ? d->used - 1 : D_(next)(d, 0);
  *out = d->ents[e];
  u64 mask = (u64)d->mask, i = out->hash & mask & ~3ull;
  if (d->index) while ((i64)(CY_SLOTS(d)[i] & mask) != e + 1) i = (i + 1) & mask;
  if (!last) {
    d->first = (u32)(e + 1); /* all before it are holes, too */
    /* who takes the first one will most likely take the next ones: a queue, or a cache that forgets what is old */
    if (d->cap >= CY_FAR_SLOTS && e + CY_AHEAD < d->used) __builtin_prefetch(CY_SLOTS(d) + (d->ents[e + CY_AHEAD].hash & mask & ~3ull), 1);
  }
  D_(remove_)(d, e, i);
  return true;
}
static CY_FN bool D_(popitem)(D* d, E* out) { return D_(pop_at_)(d, out, true); }
static CY_FN bool D_(popfirst)(D* d, E* out) { return D_(pop_at_)(d, out, false); }
static CY_FN D* D_(copy)(D* d) {
  D* c = D_(new)(0);
  if (d->count == 0) return c;
  if (d->count < d->used) { /* a table of the right size, then no holes */
    D_(rehash_)(c, d->count);
    const u64 mask = (u64)c->mask;
    for (i64 i = 0; i < d->used; i++) {
      u64 h = d->ents[i].hash;
      if (!h) continue;
      c->ents[c->used] = d->ents[i];
      D_(note_)(c, c->index ? cy_free_slot(CY_SLOTS(c), mask, h) : 0, h, c->used);
      c->used++;
    }
  } else {
    if (d->index) {
      size_t index_bytes = CY_INDEX_BYTES(d->mask + 1);
      u32* index = (u32*)((char*)cy_alloc(index_bytes, CY_T_BYTES) + 8);
      memcpy(index, d->index, index_bytes - 8);
      c->index = index;
    }
    c->ents = (E*)((char*)cy_alloc(8 + (size_t)d->cap * sizeof(E), E_TID) + 8);
    memcpy(c->ents, d->ents, (size_t)d->used * sizeof(E));
    c->used = d->used; c->cap = d->cap; c->mask = d->mask; c->tags = d->tags;
  }
  c->count = d->count;
  return c;
}
/* Keeps the tables for reuse unless wiping them would cost more than filling them did. */
static CY_FN void D_(clear)(D* d) {
  if (d->used >= d->cap / 8) {
    if (d->used) {
      memset(d->ents, 0, (size_t)d->used * sizeof(E));
      if (d->index) memset(d->index, 0, CY_INDEX_BYTES(d->mask + 1) - 8);
    }
  } else {
    d->ents = NULL; d->index = NULL; d->cap = 0; d->mask = 0;
  }
  d->count = d->used = d->first = 0; d->tags = 0;
  d->h.flags++;
}
static CY_COLD CY_NORET CY_FN void D_(missing_)(K key, const CyLoc* loc) {
  CySB sb, *out = &sb; /* K_REPR may use its arguments in any expression */
  cy_sb_init(out);
  K_REPR(out, key);
  i64 n = sb.len;
  if (n > 1000) for (n = 1000; n > 0 && ((u8)sb.p[n] & 0xC0) == 0x80;) n--; /* cut between characters */
  cy_raise(CY_E_KEY, loc, "%.*s", (int)n, sb.p);
}

/* ------------------------------------------------------------------ dict */
#ifndef CY_SET_MODE_

/* NULL if absent. The pointer is valid until the next insertion. */
static inline CY_FN V* D_(find)(D* d, K key) {
  i64 e = D_(entry_)(d, key);
  return e < 0 ? NULL : &d->ents[e].val;
}
#ifdef K_LONG
static inline CY_FN V* D_(seek)(D* d, K key) {
  i64 e = D_(seek_)(d, key);
  return e < 0 ? NULL : &d->ents[e].val;
}
#endif
static inline CY_FN V* D_(slot)(D* d, K key, bool* is_new) {
  i64 e = D_(enter_)(d, key, is_new);
  return &d->ents[e].val;
}
static inline CY_FN void D_(set)(D* d, K key, V val) { bool is_new; *D_(slot)(d, key, &is_new) = val; }
static inline CY_FN V D_(get)(D* d, K key, const CyLoc* loc) {
  V* v = D_(find)(d, key);
  if (CY_UNLIKELY(!v)) D_(missing_)(key, loc);
  return *v;
}
/* Makes room for entries in front of the first one: the live entries move to the middle of the table. */
static CY_FN __attribute__((noinline)) void D_(gap_)(D* d) {
  const i64 n = d->count, gap = n / 2 + 4;
  D_(rehash_)(d, 2 * n + 8); /* with an index: n > 0 */
  const u32 low = (u32)d->mask;
  u32* slots = CY_SLOTS(d);
  for (i64 i = 0; i <= d->mask; i++) if (slots[i]) slots[i] = (slots[i] & ~low) | ((slots[i] & low) + (u32)gap);
  memmove(d->ents + gap, d->ents, (size_t)n * sizeof(E));
  memset(d->ents, 0, (size_t)gap * sizeof(E));
  d->used = n + gap; d->first = (u32)gap;
}
/* Moves the entry of a key behind all others, or before them. In the table it only leaves a hole, so that it takes constant time on average. */
static CY_FN void D_(move)(D* d, K key, bool last, const CyLoc* loc) {
  u64 slot, h = D_(hash_)(key);
  i64 e = D_(probe_)(d, key, h, &slot);
  if (CY_UNLIKELY(e < 0)) D_(missing_)(key, loc);
  if (e == (last ? d->used - 1 : D_(next)(d, 0))) return;
  if (CY_UNLIKELY(last ? d->used == d->cap : d->first == 0)) {
    if (last) D_(expand_)(d); else D_(gap_)(d);
    e = D_(probe_)(d, key, h, &slot);
    if (CY_UNLIKELY(e < 0)) D_(missing_)(key, loc); /* K_EQ says something else than before */
  }
  const i64 to = last ? d->used++ : --d->first;
  d->ents[to] = d->ents[e];
  memset(&d->ents[e], 0, sizeof(E));
  if (e == (i64)d->first) while (d->ents[d->first].hash == 0) d->first++; /* the entry at `to` is a live one */
  if (!d->index) d->tags &= ~(0xFFull << 8 * e);
  D_(note_)(d, slot, h, to);
  while (d->ents[d->used - 1].hash == 0) d->used--;
  d->h.flags++;
}
/* The number of the entry of a key, or -1, and the value of an entry: for code that wants to look only once */
static inline CY_FN i64 D_(entry)(D* d, K key) { return D_(entry_)(d, key); }
static inline CY_FN V D_(value)(D* d, i64 e, const CyLoc* loc) { return d->ents[cy_index(e, d->used, loc)].val; }
static CY_FN V D_(pop)(D* d, K key, const CyLoc* loc) {
  u64 slot, h = D_(hash_)(key);
  i64 e = D_(probe_)(d, key, h, &slot);
  if (CY_UNLIKELY(e < 0)) D_(missing_)(key, loc);
  V val = d->ents[e].val;
  D_(remove_)(d, e, slot);
  return val;
}
static CY_FN void D_(update)(D* d, D* other) {
  if (d == other) return;
  if (d->count == 0 && other->count > d->cap) D_(rehash_)(d, other->count);
  for (i64 i = 0; (i = D_(next)(other, i)) >= 0; i++) {
    D_(ahead_loop_)(d, other, i);
    E x = other->ents[i];
    bool is_new;
    i64 e = D_(put_)(d, x.key, x.hash, &is_new);
    d->ents[e].val = x.val;
  }
}
#ifdef V_EQ
static CY_FN bool D_(eq)(D* a, D* b) {
  if (a == b) return true;
  if (a->count != b->count) return false;
  for (i64 i = 0; (i = D_(next)(a, i)) >= 0; i++) {
    D_(ahead_loop_)(b, a, i);
    E x = a->ents[i];
    u64 slot;
    i64 e = D_(probe_)(b, x.key, x.hash, &slot);
    if (e < 0 || !V_EQ(x.val, b->ents[e].val)) return false;
  }
  return true;
}
#endif

#undef D_
#undef D
#undef E
#undef K
#undef V
#undef D_TID
#undef E_TID
#undef K_HASH
#undef K_EQ
#undef K_EXACT
#undef K_QUICK
#undef K_LONG
#undef K_REPR
#undef V_EQ
#endif
