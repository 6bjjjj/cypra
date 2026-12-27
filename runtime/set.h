/* set[K]: the hash table of dict.h without values. Iteration follows insertion order.
   Parameters: S (struct typedef'd with CY_DICT_FIELDS(E)), E (typedef'd with CY_SET_ENTRY), K, S_TID, E_TID, K_HASH(k), K_EQ(a, b),
   K_REPR(sb, k). S_new, S_has, S_del, S_copy, S_clear and S_next come from dict.h. */
#define CY_SET_MODE_
#define D S
#define D_TID S_TID
#include "dict.h"

#define S_(name) CY_CAT(S, _##name)

/* True if the key is new */
static inline CY_FN bool S_(add)(S* s, K key) {
  bool is_new;
  S_(enter_)(s, key, &is_new);
  return is_new;
}
static CY_FN void S_(remove)(S* s, K key, const CyLoc* loc) { if (!S_(del)(s, key)) S_(missing_)(key, loc); }
/* Takes the last element: O(1) */
static CY_FN K S_(pop)(S* s, const CyLoc* loc) {
  E x;
  if (!S_(popitem)(s, &x)) cy_raise(CY_E_KEY, loc, "'pop from an empty set'");
  return x.key;
}

/* Adds the elements of `from` to `to`; with a filter only those whose presence in the filter equals `keep`. `theirs`: the filter gives its own element,
   which is equal but may be another object. */
static CY_FN void S_(collect_)(S* to, S* from, S* filter, bool keep, bool theirs) {
  for (i64 i = 0; (i = S_(next)(from, i)) >= 0; i++) {
    if (filter) S_(ahead_loop_)(filter, from, i);
    S_(ahead_loop_)(to, from, i);
    E x = from->ents[i];
    u64 slot;
    bool is_new;
    i64 at = filter ? S_(probe_)(filter, x.key, x.hash, &slot) : -1;
    if (!filter || (at >= 0) == keep) S_(put_)(to, theirs ? filter->ents[at].key : x.key, x.hash, &is_new);
  }
}
static CY_FN void S_(update)(S* s, S* other) {
  if (s == other) return;
  if (s->count == 0 && other->count > s->cap) S_(rehash_)(s, other->count);
  S_(collect_)(s, other, NULL, true, false);
}
static CY_FN S* S_(union)(S* a, S* b) {
  S* r = S_(copy)(a);
  S_(update)(r, b);
  return r;
}
/* Walks the smaller set, whose order the result has. The elements are those of the smaller one, too, and those of b when both have as many. */
static CY_FN S* S_(inter)(S* a, S* b) {
  S* r = S_(new)(0);
  if (b->count < a->count) S_(collect_)(r, b, a, true, false); else S_(collect_)(r, a, b, true, a->count == b->count);
  return r;
}
static CY_FN S* S_(diff)(S* a, S* b) {
  S* r = S_(new)(0);
  S_(collect_)(r, a, b, false, false);
  return r;
}
static CY_FN S* S_(symdiff)(S* a, S* b) {
  S* r = S_(diff)(a, b);
  S_(collect_)(r, b, a, false, false);
  return r;
}
/* a <= b */
static CY_FN bool S_(subset)(S* a, S* b) {
  if (a->count > b->count) return false;
  for (i64 i = 0; (i = S_(next)(a, i)) >= 0; i++) {
    S_(ahead_loop_)(b, a, i);
    E x = a->ents[i];
    u64 slot;
    if (S_(probe_)(b, x.key, x.hash, &slot) < 0) return false;
  }
  return true;
}
static CY_FN bool S_(eq)(S* a, S* b) { return a == b || (a->count == b->count && S_(subset)(a, b)); }

#undef S_
#undef S
#undef E
#undef K
#undef S_TID
#undef E_TID
#undef K_HASH
#undef K_EQ
#undef K_EXACT
#undef K_QUICK
#undef K_LONG
#undef K_REPR
#undef D_
#undef D
#undef D_TID
#undef CY_SET_MODE_
