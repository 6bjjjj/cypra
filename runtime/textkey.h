/* Part of dict.h for keys with K_QUICK(a, b), which says without a call that two keys are surely equal: texts. Nearly always the first group of
   slots shows where the key is, or that it is not there. This part takes few registers and is built into the code that asks; the rest is in
   functions of its own, so that a loop around a lookup keeps its variables in registers. */

/* The entry of the key; -1: it is not in the table; -2: one group is not enough to tell */
static inline CY_FN __attribute__((always_inline)) i64 D_(look_)(const D* d, K key, u64 hash) {
  if (!d->index) {
    const u64 few = cy_tag_lanes(d->tags, hash);
    if (!few) return -1;
    const i64 e = cy_first_tag(few);
    return CY_LIKELY(K_QUICK(d->ents[e].key, key)) ? e : -2;
  }
  const u32 low = (u32)d->mask, *slots = CY_SLOTS(d) + (hash & low & ~3u);
  const CyGroup have = *(const CyGroup*)slots;
  const u64 match = cy_lanes((CyGroup)((have & ~low) == ((u32)(hash >> 32) & ~low)));
  if (CY_LIKELY(match)) {
    const u32 s = slots[cy_first_lane(match)] & low;
    return CY_LIKELY(s) && CY_LIKELY(K_QUICK(d->ents[s - 1].key, key)) ? (i64)s - 1 : -2;
  }
  return CY_LIKELY(cy_empty_lanes(slots)) ? -1 : -2;
}
static CY_FN __attribute__((noinline)) i64 D_(far_)(D* d, K key, u64 hash) {
  u64 slot;
  return D_(probe_)(d, key, hash, &slot);
}
/* Adds a key that is not in the table */
static CY_FN __attribute__((noinline)) i64 D_(new_)(D* d, K key, u64 hash) {
  if (CY_UNLIKELY(d->used == d->cap)) D_(expand_)(d);
  const u64 slot = d->index ? cy_free_slot(CY_SLOTS(d), (u64)d->mask, hash) : 0;
  const i64 e = d->used++;
  d->count++;
  d->h.flags++;
  d->ents[e].hash = hash;
  d->ents[e].key = key;
  D_(note_)(d, slot, hash, e);
  return e;
}

/* The same three answers for a long text inside of a larger one (cy_s_part), which has no hash yet and is never the object that the table keeps:
   its hash and the comparison of its bytes need no other call. It leaves the hash in *hash. */
static CY_FN __attribute__((noinline)) i64 D_(long_)(D* d, K key, u64* hash) {
#ifdef K_LONG
  const u64 h = *hash = K_LONG(key);
#else
  const u64 h = *hash = D_(hash_)(key);
#endif
  if (!d->index) {
    const u64 few = cy_tag_lanes(d->tags, h);
    if (!few) return -1;
    const E* e = &d->ents[cy_first_tag(few)];
    return CY_LIKELY(e->hash == h) && CY_LIKELY(cy_long_same(e->key, key)) ? e - d->ents : D_(far_)(d, key, h);
  }
  const u32 low = (u32)d->mask, *slots = CY_SLOTS(d) + (h & low & ~3u);
  const CyGroup have = *(const CyGroup*)slots;
  const u64 match = cy_lanes((CyGroup)((have & ~low) == ((u32)(h >> 32) & ~low)));
  if (CY_LIKELY(match)) {
    const u32 s = slots[cy_first_lane(match)] & low;
    if (CY_LIKELY(s) && CY_LIKELY(d->ents[s - 1].hash == h) && CY_LIKELY(cy_long_same(d->ents[s - 1].key, key))) return (i64)s - 1;
  } else if (CY_LIKELY(cy_empty_lanes(slots))) return -1;
  return D_(far_)(d, key, h);
}

#ifndef CY_SET_MODE_
/* `for k, v in zip(keys, vals): d[k] = v` with 0 < n <= CY_FEW rounds and a table that never had an entry: it gets room for n of them, and
   they are written without looking at the table again for each one. false: nothing has been done, the loop has to do it. */
static CY_FN __attribute__((noinline)) bool D_(fill)(D* d, K const* keys, V const* vals, i64 n) {
  if (!d || d->cap != 0) return false;
  for (i64 i = 0; i < n; i++) if (CY_UNLIKELY(!cy_s_short(keys[i]))) return false;
  E* const ents = (E*)((char*)cy_alloc(8 + (size_t)n * sizeof(E), E_TID) + 8);
  u64 tags = 0;
  i64 used = 0;
  for (i64 i = 0; i < n; i++) {
    const K key = keys[i];
    const u64 hash = D_(hash_)(key);
    i64 e = used;
    /* the zero bytes behind the entries that exist are never equal to a tag */
    for (u64 match = cy_tag_lanes(tags, hash); CY_UNLIKELY(match); match &= match - 1) {
      const i64 k = cy_first_tag(match);
      if (ents[k].hash == hash && ents[k].key.a == key.a && ents[k].key.b == key.b) { e = k; break; } /* a key that comes twice */
    }
    if (CY_LIKELY(e == used)) {
      ents[e].hash = hash;
      ents[e].key = key;
      tags |= cy_tag(hash) << 8 * e;
      used++;
    }
    ents[e].val = vals[i];
  }
  d->ents = ents; d->cap = (u32)n;
  d->tags = tags; d->used = d->count = used;
  d->h.flags += (u32)used;
  return true;
}
#endif
static inline CY_FN i64 D_(entry_)(D* d, K key) {
  u64 h;
  if (cy_s_part(key)) return D_(long_)(d, key, &h);
  h = D_(hash_)(key);
  const i64 e = D_(look_)(d, key, h);
  return CY_LIKELY(e > -2) ? e : D_(far_)(d, key, h);
}
static inline CY_FN i64 D_(enter_)(D* d, K key, bool* is_new) {
  u64 h;
  i64 e;
  if (cy_s_part(key)) e = D_(long_)(d, key, &h);
  else {
    h = D_(hash_)(key);
    e = D_(look_)(d, key, h);
    if (CY_UNLIKELY(e == -2)) e = D_(far_)(d, key, h);
  }
  *is_new = e < 0;
  return e < 0 ? D_(new_)(d, cy_str_keep(key), h) : e;
}

#if defined(K_LONG) && defined(CY_SOUGHT_OFF)
static inline CY_FN i64 D_(seek_)(D* d, K key) { return D_(entry_)(d, key); }
#elif defined(K_LONG)
/* The entry of a piece of a text that the program looks up to change its value (cgen/keys.rs), -1: there is none. In front of the search:
   - up to CY_SOUGHT entries: the entry in which a short key was found the last time is remembered in cy_sought. No hash, no search, one entry read.
     A table has to be asked some times before.
   - more: a program often meets its keys again in the order in which it met them first, the order of the entries. So the entry behind the one that
     was found last is looked at. When that fails four times in a row, only every 64th lookup tries it.
   Both are guesses: an entry counts only when it has the key, and an entry without a key has no text there. */
static CY_FN __attribute__((noinline)) i64 D_(sought_)(D* d, K key, u32* note) {
  const i64 e = D_(entry_)(d, key);
  if (e >= 0 && (i64)key.b < 0) *note = (u32)e;
  return e;
}
static CY_FN __attribute__((noinline)) i64 D_(astray_)(D* d, K key, bool tried) {
  CySought* const s = &cy_sought;
  if (tried) s->wait = ++s->fails < 4 ? 0 : 63;
  else s->wait--;
  const i64 e = D_(entry_)(d, key);
  s->next = (u64)(e + 1);
  return e;
}
static inline CY_FN __attribute__((always_inline)) i64 D_(seek_)(D* d, K key) {
  const u64 used = (u64)d->used;
  if (CY_UNLIKELY(used > CY_SOUGHT)) {
    if (cy_sought.wait > 1) { cy_sought.wait--; return D_(entry_)(d, key); }
    const u64 e = cy_sought.next;
    const bool tried = cy_sought.wait == 0;
    if (CY_LIKELY(tried) && CY_LIKELY(e < used) && CY_LIKELY(cy_piece_same(d->ents[e].key, key))) {
      cy_sought.next = e + 1;
      cy_sought.fails = 0;
      return (i64)e;
    }
    return D_(astray_)(d, key, tried);
  }
  __typeof__(&cy_sought.known[0]) const known = &cy_sought.known[(uintptr_t)d >> 6 & 7];
  if (CY_UNLIKELY(known->table != d) || CY_UNLIKELY(used == 0)) {
    /* It is not worth it for a table that lives for some lookups only. An empty one may be a new one at the address of another. */
    if (used == 0) { known->lookups = 0; known->table = NULL; }
    else if (++known->lookups > 64) known->table = d;
    return D_(entry_)(d, key);
  }
  u32* const note = &cy_sought.at[cy_sought_place(key, d)];
  const u64 e = *note;
  if (CY_LIKELY(e < used) && CY_LIKELY(d->ents[e].key.a == key.a) && CY_LIKELY(d->ents[e].key.b == key.b)) return (i64)e;
  return D_(sought_)(d, key, note);
}
#endif
