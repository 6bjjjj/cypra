/* The fast engine of the module `re`: a pattern as a table of states that is made while it is used (a lazy DFA). re.cyp translates every
   pattern without back-references, look-around, conditions, atomic groups and loops around something that can be empty; the others stay with
   the matcher in re.cyp, which also finds the groups inside of a match.

   A state is the list of places in the pattern where a match may be going on, the preferred ones first, and what kind of character was read
   last. When the list reaches the end of the pattern, all places behind it lose: that is the choice that Python makes, too. One pass
   forwards gives the end of the leftmost match, one backwards from there through the reversed pattern gives its start (the longest one that
   fits). Whether a match ends in front of a character can depend on that character ($, \b), so the step that reads the character says it.

   Texts are read as UTF-8 bytes. ASCII characters that no set of the pattern tells apart share a column of the table. For the others the sets
   are asked in Cypra (re.cyp, _define), 256 characters at a time, and characters with the same answers share a column as well.

   Before that comes a filter: what are the first one to four characters of a match? With at most eight alternatives, each has a bit, and one
   look into two small tables per position tells for 16 or 32 places of the text at once whether some alternative can start there. There are two
   filters, as (?i)s and \d mean characters behind ASCII, too: in a text that is ASCII only they need not be looked for.
   When matches can start nearly everywhere, but contain something rare ([a-z.]+@[a-z.]+), a filter for ASCII texts looks for that. A match
   consists of characters of its sets only. So it starts not before the row of such characters around the rare place, and not in front of it.

   The tables belong to a thread, not to the pattern: a Pattern never changes, so that threads can share it. The collector may throw them away
   at any allocation, when the program has more important things to keep; then they are made again. So nothing here may allocate memory of
   the program after cache() was called. */
#ifndef CYPRA_RE_H
#define CYPRA_RE_H
#include "cypra.h"
#include "handle.h"
#include "textarg.h"
#include <stdlib.h>
#include <string.h>
#if defined(__x86_64__) || defined(__i386__)
#include <immintrin.h>
#define CYR_X86 1
#endif

#define CYR_FN CYA_FN
#ifdef CY_S_DATA
#define CYR_ASCII(text) cy_s_ascii(text)
#else
#define CYR_ASCII(text) false
#endif

/* ------------------------------------------------------------------ the program, as re.cyp writes it: numbers of 64 bits */
enum { R_INSTS, R_START, R_BACK, R_SETS, R_USES, R_ASKED, R_NEEDS, R_HEAD }; /* the head; then 3 numbers per instruction, 3 per set, 2 per need */
enum { R_SET, R_SPLIT, R_AT, R_MATCH };                                 /* x: the set, two ways, a condition; y: how to go on */
enum { AT_START, AT_END, AT_LAST_END, AT_LINE_START, AT_LINE_END, AT_WORD, AT_NOT_WORD, AT_ASCII_WORD, AT_NOT_ASCII_WORD };
enum { USES_EDGE = 1, USES_LINE = 2, USES_LAST = 4, USES_WORD = 8 };
/* kinds of characters for the conditions; EDGE: no character, LAST: a newline at the end of the text, UWORD: a word character behind ASCII */
enum { EDGE, LINE, WORD, OTHER, LAST, UWORD };

/* ------------------------------------------------------------------ states */
enum { S_MATCH = 1, S_DEAD = 2, S_NEW = 4, S_WIDE = 8, S_IDLE = 16 };   /* of a state: why the inner loop has to look at it */
enum { M_ALIVE = 1, M_NOT_EMPTY = 2, M_WHOLE = 4, M_BACK = 8 };         /* a match may still start later; no empty one here; only one up to the end; backwards */
typedef struct CyrState {
  u32 flags, count, hash;
  u8 kind, mode;
  struct CyrState* chain;
  struct CyrState* next[]; /* a column for each kind of character; then the list of places */
} CyrState;
#define CYR_WIDES 24 /* columns for characters behind ASCII */
#define CYR_HASH 1024
#define CYR_BUDGET (4 << 20) /* bytes of the states of one pattern, before it starts anew */

typedef struct CyrFilter {
  int len;                     /* how many characters it looks at, 0: there is none */
  bool inside;                 /* they are not the first ones of a match, but some that every match contains */
  int looks, at[4];            /* the vectors look at some of them first, the rare ones: their number and which */
  u8 exact[4][256], lo[4][32], hi[4][32]; /* lo and hi are those for at[0], at[1], ... */
} CyrFilter;
typedef struct CyrChunk { struct CyrChunk* next; char data[]; } CyrChunk;
typedef struct CyrDfa {
  struct CyrDfa* next;
  i64 id;
  i64* prog;
  i64 insts, sets, uses;
  int ascii, columns;          /* columns 0 .. ascii - 1, then: a character behind ASCII, the end, a newline that is the last character, wide kinds */
  int wides;
  bool asks, broken;           /* do characters behind ASCII differ; too many kinds of them */
  u8 cls[256], rep[128], kind_of[132];
  u64 answers[CYR_WIDES];
  u8** pages;
  CyrFilter filters[2];        /* for all texts, for ASCII texts */
  const CyrFilter* filter;     /* the one for the present text */
  i64 begin, wasted;           /* where the present search began, and how much it has read for nothing */
  u64 reach[2];                /* all ASCII characters that a match can consist of */
  i64 near, from;              /* with a filter `inside`: the next place that it finds, and where the matches around it start at the earliest */
  CyrChunk* chunks;
  size_t used, room, bytes;
  int flushes;
  i64 since;
  u32 *seen, *seen2, gen;
  i32 *stack, *list;
  CyrState *fresh, *wide, *begin_at[UWORD + 1], *hash[CYR_HASH]; /* begin_at: where a match begins at the present place, by the kind of the character before */
} CyrDfa;
typedef struct CyrCache { CyrDfa *last, *first; size_t bytes; } CyrCache;
typedef struct CyrCell { CyHandle h; CyrCache* cache; } CyrCell;
#ifdef CY_MT
static __thread CyrCell* cyr_cell;
#else
static CyrCell* cyr_cell;
#endif
static i64 cyr_ids;

CYR_FN i64 cyr_id(void) { return __atomic_add_fetch(&cyr_ids, 1, __ATOMIC_RELAXED); }

static void cyr_free_dfa(CyrDfa* d) {
  for (CyrChunk* c = d->chunks; c;) { CyrChunk* n = c->next; free(c); c = n; }
  if (d->pages) for (int i = 0; i < 4352; i++) free(d->pages[i]);
  free(d->pages); free(d->prog); free(d->seen); free(d->seen2); free(d->stack); free(d->list); free(d);
}
static void cyr_gone(void* cell) {
  CyrCell* c = cell;
  for (CyrDfa* d = c->cache->first; d;) { CyrDfa* n = d->next; cyr_free_dfa(d); d = n; }
  free(c->cache); c->cache = 0;
  if (cyr_cell == c) cyr_cell = 0;
}
static void* cyr_get(size_t n) {
  void* p = calloc(1, n);
  if (!p) cy_raise(CY_E_MEMORY, NULL, "out of memory in a regular expression");
  return p;
}

static void* cyr_alloc(CyrDfa* d, size_t n) {
  n = (n + 7) & ~(size_t)7;
  if (!d->chunks || d->used + n > d->room) {
    d->room = d->bytes ? 65536 : 8192;
    if (n > d->room) d->room = n;
    CyrChunk* c = cyr_get(sizeof(CyrChunk) + d->room);
    c->next = d->chunks; d->chunks = c; d->used = 0; d->bytes += d->room;
  }
  void* p = d->chunks->data + d->used;
  d->used += n;
  return p;
}
#define CYR_PLACES(d, s) ((i32*)(void*)((s)->next + (d)->columns))
#define CYR_COL_WIDE(d) ((d)->ascii)
#define CYR_COL_END(d) ((d)->ascii + 1)
#define CYR_COL_LAST(d) ((d)->ascii + 2)
#define CYR_COL_KIND(d, w) ((d)->ascii + 3 + (w))

/* What of the kind matters to this pattern? */
static int cyr_normal(const CyrDfa* d, int kind) {
  const i64 u = d->uses;
  if (kind == LAST && !(u & USES_LAST)) kind = LINE;
  if (kind == LINE && !(u & USES_LINE)) kind = OTHER;
  if ((kind == WORD || kind == UWORD) && !(u & USES_WORD)) kind = OTHER;
  if (kind == EDGE && !u) kind = OTHER;
  return kind;
}
static void cyr_blank(CyrDfa* d) { /* no states */
  while (d->chunks) { CyrChunk* n = d->chunks->next; free(d->chunks); d->chunks = n; }
  d->bytes = d->used = d->room = 0;
  memset(d->hash, 0, sizeof d->hash);
  memset(d->begin_at, 0, sizeof d->begin_at);
  size_t size = sizeof(CyrState) + (size_t)d->columns * sizeof(CyrState*);
  d->fresh = cyr_alloc(d, size); d->fresh->flags = S_NEW;
  d->wide = cyr_alloc(d, size); d->wide->flags = S_NEW | S_WIDE;
}
/* The state with these places, d->list[0 .. n) */
static CyrState* cyr_state(CyrDfa* d, const i32* list, int n, int kind, int mode, bool match) {
  u32 h = (u32)(kind * 31 + mode * 7 + match) * 0x9E3779B1u;
  for (int i = 0; i < n; i++) h = (h ^ (u32)list[i]) * 0x01000193u, h ^= h >> 15;
  for (CyrState* s = d->hash[h % CYR_HASH]; s; s = s->chain)
    if (s->hash == h && s->count == (u32)n && s->kind == kind && s->mode == mode && (s->flags & S_MATCH) == (u32)match && (!n || !memcmp(CYR_PLACES(d, s), list, (size_t)n * sizeof *list))) return s;
  CyrState* s = cyr_alloc(d, sizeof(CyrState) + (size_t)d->columns * sizeof(CyrState*) + (size_t)n * sizeof(i32));
  s->flags = match | (n || mode & M_ALIVE ? 0 : S_DEAD) | (!n && mode & M_ALIVE && (d->filters[0].len | d->filters[1].len) && !(mode & M_NOT_EMPTY) ? S_IDLE : 0);
  s->count = (u32)n; s->hash = h; s->kind = (u8)kind; s->mode = (u8)mode;
  if (n) memcpy(CYR_PLACES(d, s), list, (size_t)n * sizeof *list); /* without places there may be no list at all */
  for (int i = 0; i < d->columns; i++) s->next[i] = d->fresh;
  s->next[CYR_COL_WIDE(d)] = d->wide;
  s->chain = d->hash[h % CYR_HASH]; d->hash[h % CYR_HASH] = s;
  return s;
}

static bool cyr_in(const CyrDfa* d, i64 set, int col) { /* is the character of this column in the set? */
  const i64* s = d->prog + R_HEAD + 3 * d->insts + 3 * set;
  if (col < d->ascii) { const int c = d->rep[col]; return (u64)s[c >> 6] >> (c & 63) & 1; }
  if (col == CYR_COL_LAST(d)) return (u64)s[0] >> 10 & 1;
  if (col >= CYR_COL_KIND(d, 0)) return s[2] < 2 ? s[2] : d->answers[col - CYR_COL_KIND(d, 0)] >> (s[2] - 2) & 1;
  return false;
}
static int cyr_col_kind(const CyrDfa* d, int col) {
  if (col < d->ascii) return d->kind_of[col];
  if (col == CYR_COL_END(d)) return EDGE;
  if (col == CYR_COL_LAST(d)) return LAST;
  return d->answers[col - CYR_COL_KIND(d, 0)] >> 63 ? UWORD : OTHER;
}
static bool cyr_at(int what, int before, int after) {
  switch (what) {
    case AT_START: return before == EDGE;
    case AT_END: return after == EDGE;
    case AT_LAST_END: return after == EDGE || after == LAST;
    case AT_LINE_START: return before == EDGE || before == LINE || before == LAST;
    case AT_LINE_END: return after == EDGE || after == LINE || after == LAST;
    case AT_WORD: return (before == WORD || before == UWORD) != (after == WORD || after == UWORD);
    case AT_NOT_WORD: return !(before == EDGE && after == EDGE) && (before == WORD || before == UWORD) == (after == WORD || after == UWORD); /* an empty text has no such place */
    case AT_ASCII_WORD: return (before == WORD) != (after == WORD);
    default: return !(before == EDGE && after == EDGE) && (before == WORD) == (after == WORD);
  }
}
/* Follows the pattern from place p on over everything that needs no character, and puts what comes behind the character of column `col` into d->list.
   Returns 1 when the end of the pattern was reached. */
static int cyr_follow(CyrDfa* d, i32 p, int col, int before, int after, int mode, int* n) {
  const i64* code = d->prog + R_HEAD;
  int top = 0, found = 0;
  d->stack[top++] = p;
  while (top) {
    p = d->stack[--top];
    if (d->seen[p] == d->gen) continue;
    d->seen[p] = d->gen;
    const i64* q = code + 3 * p;
    switch (q[0]) {
      case R_SET:
        if (cyr_in(d, q[1], col) && d->seen2[q[2]] != d->gen) { d->seen2[q[2]] = d->gen; d->list[(*n)++] = (i32)q[2]; }
        break;
      case R_SPLIT: d->stack[top++] = (i32)q[2]; d->stack[top++] = (i32)q[1]; break;
      case R_AT: if (cyr_at((int)q[1], before, after)) d->stack[top++] = (i32)q[2]; break;
      default:
        if (mode & M_NOT_EMPTY || (mode & M_WHOLE && col != CYR_COL_END(d))) break;
        found = 1;
        if (!(mode & M_BACK)) return 1; /* everything else is worth less */
    }
  }
  return found;
}
/* The state behind s and a character of the column `col`. s is no longer valid after that: its table may have been given up. */
static CyrState* cyr_step(CyrDfa* d, CyrState* s, int col, i64 at) {
  const int seen = cyr_normal(d, cyr_col_kind(d, col)), mode = s->mode;
  const int before = mode & M_BACK ? seen : s->kind, after = mode & M_BACK ? s->kind : seen;
  int n = 0, found = 0, alive = mode & M_ALIVE;
  if (!++d->gen) { memset(d->seen, 0, (size_t)d->insts * 4); memset(d->seen2, 0, (size_t)d->insts * 4); d->gen = 1; }
  for (u32 i = 0; i < s->count && !(found && !(mode & M_BACK)); i++) found |= cyr_follow(d, CYR_PLACES(d, s)[i], col, before, after, mode, &n);
  if (alive) { if (found) alive = 0; else if (cyr_follow(d, (i32)d->prog[R_START], col, before, after, mode, &n)) { found = 1; alive = 0; } }
  const int kind = mode & M_BACK && col == CYR_COL_LAST(d) ? cyr_normal(d, LAST) : col == CYR_COL_LAST(d) ? cyr_normal(d, LINE) : seen;
  const int next = (mode & ~(M_ALIVE | M_NOT_EMPTY)) | alive;
  if (d->bytes > CYR_BUDGET) { /* too many states: start anew, and give up when that happens all the time */
    d->flushes = at - d->since < CYR_BUDGET / 16 && d->since - at < CYR_BUDGET / 16 ? d->flushes + 1 : 1;
    d->since = at;
    cyr_blank(d);
    return cyr_state(d, d->list, n, kind, next, found);
  }
  CyrState* r = cyr_state(d, d->list, n, kind, next, found);
  s->next[col] = r;
  return r;
}

/* ------------------------------------------------------------------ the filter */

static f64 cyr_common(int c) { /* how frequent is this character, roughly? */
  if (c == 32) return .14;
  if (c >= 'a' && c <= 'z') return "\5\1\2\2\7\1\1\2\5\1\1\3\2\5\5\1\1\5\5\6\2\1\1\1\1\1"[c - 'a'] * .012;
  if (c >= '0' && c <= '9') return .02;
  if (c >= 'A' && c <= 'Z') return .006;
  if (c == 10 || c == '.' || c == ',' || c == '"' || c == '/' || c == '-') return .02;
  return c < 32 ? .001 : c < 128 ? .006 : .001;
}
/* The bits of the characters in lo, hi for position k of a filter; returns how frequent they are together, at most 1 */
static f64 cyr_add_set(CyrFilter* f, int k, u64 lo, u64 hi, int bit) {
  f64 sum = 0;
  for (int c = 0; c < 128; c++) if ((c < 64 ? lo : hi) >> (c & 63) & 1) { sum += cyr_common(c); if (f) f->exact[k][c] |= (u8)(1 << bit); }
  return sum < 1 ? sum : 1;
}
/* often[i][k]: how frequent the characters of alternative i for position k are */
static void cyr_finish_filter(CyrFilter* f, int len, bool inside, const f64 (*often)[4], int n) {
  f64 rate[48], total = 1;
  f->len = len; f->inside = inside;
  for (int i = 0; i < n; i++) rate[i] = 1;
  while (f->looks < len && total > .002) { /* one more position */
    int best = -1;
    for (int k = 0; k < len; k++) {
      f64 sum = 0;
      for (int j = 0; j < f->looks; j++) if (f->at[j] == k) goto next;
      for (int i = 0; i < n; i++) sum += rate[i] * often[i][k];
      if (best < 0 || sum < total) { best = k; total = sum; }
    next:;
    }
    for (int i = 0; i < n; i++) rate[i] *= often[i][best];
    f->at[f->looks++] = best;
  }
  for (int j = 0; j < f->looks; j++) for (int c = 0; c < 256; c++) {
    f->lo[j][c & 15] |= f->exact[f->at[j]][c]; f->hi[j][c >> 4] |= f->exact[f->at[j]][c];
  }
  for (int k = 0; k < 4; k++) { memcpy(f->lo[k] + 16, f->lo[k], 16); memcpy(f->hi[k] + 16, f->hi[k], 16); }
}
/* The rarest one to four characters that every match has next to each other, when it pays to look for them: a place that is found costs a look at the
   characters around it that belong to the sets of the pattern. `rate`: how often the filter for the start of a match stops, more than 1 without one. */
static bool cyr_make_inside(CyrDfa* d, CyrFilter* f, f64 rate) {
  const i64 *sets = d->prog + R_HEAD + 3 * d->insts, *needs = sets + 3 * d->sets;
  f64 best = 1, all = 0, outside = 0;
  i64 at = 0;
  int len = 0;
  for (i64 i = 0; i < d->prog[R_NEEDS]; i++) {
    f64 r = 1;
    for (int k = 0; k < 4 && i + k < d->prog[R_NEEDS]; k++) {
      const u64 lo = (u64)needs[2 * (i + k)], hi = (u64)needs[2 * (i + k) + 1];
      if (!(lo | hi)) break; /* the end of a row */
      r *= cyr_add_set(NULL, 0, lo, hi, 0);
      if (r < best) { best = r; at = i; len = k + 1; }
    }
  }
  if (!len) return false;
  d->reach[0] = d->reach[1] = 0;
  for (i64 k = 0; k < d->sets; k++) { d->reach[0] |= (u64)sets[3 * k]; d->reach[1] |= (u64)sets[3 * k + 1]; }
  for (int c = 0; c < 128; c++) { const f64 x = cyr_common(c); all += x; if (!(d->reach[c >> 6] >> (c & 63) & 1)) outside += x; }
  const f64 cost = best * (all / (outside + 1e-6) + 16);
  if (cost > .25 || (rate <= 1 && cost * (rate < .0005 ? 64 : 4) > rate * 8)) return false;
  memset(f, 0, sizeof *f);
  f64 often[1][4];
  for (int k = 0; k < len; k++) often[0][k] = cyr_add_set(f, k, (u64)needs[2 * (at + k)], (u64)needs[2 * (at + k) + 1], 0);
  cyr_finish_filter(f, len, true, often, 1);
  return true;
}
/* Collects the sets of characters that matches can start with: a path for each alternative. ascii: only for texts without other characters. Returns how
   often the filter will stop, 2 when there is none. */
static f64 cyr_make_filter(CyrDfa* d, CyrFilter* f, bool ascii) {
  enum { PATHS = 48 };
  typedef struct { i16 set[4]; i8 len; bool closed; i32 at; } Path;
  Path a[PATHS], b[PATHS];
  int na = 1, nb;
  const i64* code = d->prog + R_HEAD; const i64* sets = code + 3 * d->insts;
  a[0] = (Path){ .at = (i32)d->prog[R_START] };
  for (int k = 0; k < 4; k++) {
    nb = 0;
    for (int i = 0; i < na; i++) {
      if (a[i].closed) { if (nb == PATHS) goto full; b[nb++] = a[i]; continue; }
      d->gen++;
      int top = 0;
      d->stack[top++] = a[i].at;
      while (top) {
        const i32 p = d->stack[--top];
        if (d->seen[p] == d->gen) continue;
        d->seen[p] = d->gen;
        const i64* q = code + 3 * p;
        if (q[0] == R_SPLIT) { d->stack[top++] = (i32)q[2]; d->stack[top++] = (i32)q[1]; continue; }
        if (q[0] == R_AT) { d->stack[top++] = (i32)q[2]; continue; }
        if (nb == PATHS) goto full;
        b[nb] = a[i];
        if (q[0] == R_MATCH) b[nb].closed = true;
        else {
          b[nb].set[k] = (i16)q[1]; b[nb].len = (i8)(k + 1); b[nb].at = (i32)q[2];
          b[nb].closed = !ascii && sets[3 * q[1] + 2] != 0; /* a character of several bytes shifts what follows */
        }
        nb++;
      }
    }
    memcpy(a, b, sizeof a); na = nb;
    continue;
  full:
    if (!k) return 2;
    for (int i = 0; i < na; i++) a[i].closed = true;
    break;
  }
  int len = 4;
  for (int i = 0; i < na; i++) if (a[i].len < len) len = a[i].len;
  if (!len || !na) return 2;
  /* how often will it stop? */
  f64 rate = 0, often[PATHS][4];
  for (int i = 0; i < na; i++) {
    f64 r = 1;
    for (int k = 0; k < len; k++) {
      const i64* s = sets + 3 * a[i].set[k];
      const f64 sum = cyr_add_set(f, k, (u64)s[0], (u64)s[1], i % 8) + (s[2] && !ascii ? .03 : 0);
      if (s[2] && !ascii) for (int c = 0xC2; c < 256; c++) f->exact[k][c] |= (u8)(1 << i % 8);
      r *= often[i][k] = sum < 1 ? sum : 1;
    }
    rate += r;
  }
  if (rate > .08) return 2;
  cyr_finish_filter(f, len, false, often, na);
  return rate;
}
static inline bool cyr_passes(const CyrFilter* d, const u8* p) {
  u8 x = d->exact[0][p[0]];
  for (int k = 1; k < d->len; k++) x &= d->exact[k][p[k]];
  return x != 0;
}
static i64 cyr_seek_plain(const CyrFilter* d, const u8* t, i64 p, i64 n) {
  const i64 end = n - d->len;
  switch (d->len) {
    case 1: for (; p <= end; p++) if (d->exact[0][t[p]]) return p; break;
    case 2: for (; p <= end; p++) if (d->exact[0][t[p]] & d->exact[1][t[p + 1]]) return p; break;
    default: for (; p <= end; p++) if (d->exact[0][t[p]] & d->exact[1][t[p + 1]] && cyr_passes(d, t + p)) return p;
  }
  return -1;
}
#ifdef CYR_X86
#define CYR_SEEK(name, isa, V, W, LOAD, AND, SHUF, SHR4, ANY)                                                                         \
  __attribute__((target(isa))) static i64 name(const CyrFilter* d, const u8* t, i64 p, i64 n) {                                                 \
    const i64 end = n - W - 3;                                                                                                         \
    const int k = d->looks; const i64 a0 = d->at[0], a1 = d->at[1], a2 = d->at[2], a3 = d->at[3];                                       \
    const V l0 = LOAD(d->lo[0]), h0 = LOAD(d->hi[0]), l1 = LOAD(d->lo[1]), h1 = LOAD(d->hi[1]);                                           \
    const V l2 = LOAD(d->lo[2]), h2 = LOAD(d->hi[2]), l3 = LOAD(d->lo[3]), h3 = LOAD(d->hi[3]);                                           \
    for (; p <= end; p += W) {                                                                                                         \
      V x = LOAD(t + p + a0), r = AND(SHUF(l0, x), SHUF(h0, SHR4(x)));                                                                        \
      if (k > 1) { x = LOAD(t + p + a1);r = AND(r, AND(SHUF(l1, x), SHUF(h1, SHR4(x)))); }                                               \
      if (k > 2) { x = LOAD(t + p + a2);r = AND(r, AND(SHUF(l2, x), SHUF(h2, SHR4(x)))); }                                               \
      if (k > 3) { x = LOAD(t + p + a3);r = AND(r, AND(SHUF(l3, x), SHUF(h3, SHR4(x)))); }                                               \
      u32 m = ANY(r);                                                                                                                  \
      while (m) { const int i = __builtin_ctz(m); if (cyr_passes(d, t + p + i)) return p + i; m &= m - 1; }                               \
    }                                                                                                                                  \
    return cyr_seek_plain(d, t, p, n);                                                                                                 \
  }
/* pshufb takes the low four bits of a byte when its highest one is 0, so the low half has to be cut out; for the bytes behind ASCII, too */
#define CYR_LOAD16(p) _mm_loadu_si128((const __m128i*)(const void*)(p))
#define CYR_LOAD32(p) _mm256_loadu_si256((const __m256i*)(const void*)(p))
#define CYR_SHUF16(t, x) _mm_shuffle_epi8(t, _mm_and_si128(x, _mm_set1_epi8(15)))
#define CYR_SHUF32(t, x) _mm256_shuffle_epi8(t, _mm256_and_si256(x, _mm256_set1_epi8(15)))
#define CYR_SHR16(x) _mm_srli_epi16(x, 4)
#define CYR_SHR32(x) _mm256_srli_epi16(x, 4)
#define CYR_ANY16(x) (0xFFFFu ^ (u32)_mm_movemask_epi8(_mm_cmpeq_epi8(x, _mm_setzero_si128())))
#define CYR_ANY32(x) (~(u32)_mm256_movemask_epi8(_mm256_cmpeq_epi8(x, _mm256_setzero_si256())))
CYR_SEEK(cyr_seek16, "ssse3", __m128i, 16, CYR_LOAD16, _mm_and_si128, CYR_SHUF16, CYR_SHR16, CYR_ANY16)
#ifndef _WIN32 /* there gcc may put vectors of 32 bytes at places of the stack that are not aligned (bug 54412) */
#define CYR_WIDE 1
CYR_SEEK(cyr_seek32, "avx2", __m256i, 32, CYR_LOAD32, _mm256_and_si256, CYR_SHUF32, CYR_SHR32, CYR_ANY32)
#endif
#endif
/* The next place from p on where a match may start, or -1 */
static inline i64 cyr_seek(const CyrFilter* d, const u8* t, i64 p, i64 n) {
#ifdef CYR_X86
#ifdef CYR_WIDE
  if (n - p >= 48 && __builtin_cpu_supports("avx2")) return cyr_seek32(d, t, p, n);
#endif
  if (n - p >= 32 && __builtin_cpu_supports("ssse3")) return cyr_seek16(d, t, p, n);
#endif
  return cyr_seek_plain(d, t, p, n);
}
/* The first place from p on where the unread part of the text can have a match, or -1 */
static inline i64 cyr_skip(CyrDfa* d, const u8* t, i64 p, i64 n) {
  if (!d->filter->inside) return cyr_seek(d->filter, t, p, n);
  if (p > d->near) {
    i64 q = cyr_seek(d->filter, t, p, n);
    if (q < 0) return -1;
    d->near = q;
    while (q > p && d->reach[t[q - 1] >> 6 & 1] >> (t[q - 1] & 63) & 1) q--;
    d->from = q;
  }
  return p > d->from ? p : d->from;
}

/* ------------------------------------------------------------------ making the tables of a pattern */

static CyrDfa* cyr_make(const cya_int* prog, i64 size, i64 id) {
  CyrDfa* d = cyr_get(sizeof *d);
  d->id = id;
  d->prog = cyr_get((size_t)size * 8);
  memcpy(d->prog, prog, (size_t)size * 8);
  d->insts = prog[R_INSTS]; d->sets = prog[R_SETS]; d->uses = prog[R_USES]; d->asks = prog[R_ASKED] != 0;
  d->seen = cyr_get((size_t)d->insts * 4 + 4); d->seen2 = cyr_get((size_t)d->insts * 4 + 4);
  d->stack = cyr_get((size_t)d->insts * 8 + 16); d->list = cyr_get((size_t)d->insts * 4 + 4);
  /* columns: split the 128 characters by every set and by what the conditions ask */
  u8 cls[128] = { 0 };
  int n = 1;
  for (i64 k = -2; k < d->sets; k++) {
    if ((k == -2 && !(d->uses & (USES_LINE | USES_LAST))) || (k == -1 && !(d->uses & USES_WORD))) continue;
    const i64* s = d->prog + R_HEAD + 3 * d->insts + 3 * k;
    i16 other[128];
    memset(other, -1, sizeof other);
    u8 was[128];
    bool has_in[128] = { 0 }, has_out[128] = { 0 };
    memcpy(was, cls, 128);
#define CYR_HAS(c) (k == -2 ? c == 10 : k == -1 ? (c >= '0' && c <= '9') || (c >= 'A' && c <= 'Z') || c == '_' || (c >= 'a' && c <= 'z') : ((u64)s[c >> 6] >> (c & 63) & 1))
    for (int c = 0; c < 128; c++) if (CYR_HAS(c)) has_in[was[c]] = true; else has_out[was[c]] = true;
    for (int c = 0; c < 128; c++)
      if (CYR_HAS(c) && has_out[was[c]]) { if (other[was[c]] < 0) other[was[c]] = (i16)n++; cls[c] = (u8)other[was[c]]; }
#undef CYR_HAS
  }
  d->ascii = n;
  d->columns = n + 3 + CYR_WIDES;
  for (int c = 127; c >= 0; c--) { d->cls[c] = cls[c]; d->rep[cls[c]] = (u8)c; }
  memset(d->cls + 128, n, 128);
  for (int k = 0; k < n; k++) { const int c = d->rep[k]; d->kind_of[k] = c == 10 ? LINE : (c >= '0' && c <= '9') || (c >= 'A' && c <= 'Z') || c == '_' || (c >= 'a' && c <= 'z') ? WORD : OTHER; }
  if (!d->asks) d->wides = 1; /* one column, answers 0 */
  cyr_make_filter(d, &d->filters[0], false);
  cyr_make_inside(d, &d->filters[1], cyr_make_filter(d, &d->filters[1], true));
  cyr_blank(d);
  return d;
}
static CyrDfa* cyr_dfa(const void* prog, i64 id) {
  if (!cyr_cell) {
    CyrCell* c = cy_handle(sizeof *c, cyr_gone);
    c->cache = cyr_get(sizeof(CyrCache));
    cyr_cell = c;
  }
  CyrCache* c = cyr_cell->cache;
  if (c->last && c->last->id == id) return c->last;
  size_t all = 0;
  int count = 0;
  for (CyrDfa* d = c->first; d; d = d->next) { all += d->bytes + 4096; count++; if (d->id == id) return c->last = d; }
  if (all > (size_t)64 << 20 || count >= 200) { /* too much for all patterns together */
    for (CyrDfa* d = c->first; d;) { CyrDfa* n = d->next; cyr_free_dfa(d); d = n; }
    c->first = 0; c->last = 0;
  }
  CyrDfa* d = cyr_make(CYA_INTS(prog), CYA_LEN(prog), id);
  d->next = c->first; c->first = c->last = d;
  return d;
}

/* ------------------------------------------------------------------ running */

#define CYR_ASK -2  /* the kind of a character is not known yet: d->... see cyr_pages() */
#define CYR_OVER -3 /* this engine is no good for the pattern */
static inline int cyr_decode(const u8* t, i64 n, u32* c) { /* n: bytes left; returns the number of bytes */
  const u8 b = t[0];
  if (b < 0x80) { *c = b; return 1; }
  const int k = b >= 0xF0 ? 4 : b >= 0xE0 ? 3 : b >= 0xC2 ? 2 : 1;
  if (k == 1 || k > n) { *c = 0xFFFD; return 1; }
  u32 x = b & (0x7F >> k);
  for (int i = 1; i < k; i++) x = x << 6 | (t[i] & 63);
  *c = x < 0x110000 ? x : 0xFFFD;
  return k;
}
/* The column of the character behind ASCII at p; its size */
static inline int cyr_wide(const CyrDfa* d, const u8* t, i64 p, i64 n, int* size) {
  u32 c;
  *size = cyr_decode(t + p, n - p, &c);
  if (!d->asks) return CYR_COL_KIND(d, 0);
  if (!d->pages || !d->pages[c >> 8]) return CYR_ASK;
  return CYR_COL_KIND(d, d->pages[c >> 8][c & 255]);
}
static inline i64 cyr_back(const u8* t, i64 p) { do p--; while (p > 0 && (t[p] & 0xC0) == 0x80); return p; }
/* The kind of the character before or at place p */
static int cyr_kind_before(const CyrDfa* d, const u8* t, i64 p, i64 n) {
  if (!d->uses) return OTHER;
  if (!p) return cyr_normal(d, EDGE);
  if (t[p - 1] < 0x80) return cyr_normal(d, d->kind_of[d->cls[t[p - 1]]]);
  int size;
  const int col = cyr_wide(d, t, cyr_back(t, p), n, &size);
  return col < 0 ? col : cyr_normal(d, cyr_col_kind(d, col));
}
static int cyr_kind_at(const CyrDfa* d, const u8* t, i64 p, i64 n) {
  if (!d->uses) return OTHER;
  if (p == n) return cyr_normal(d, EDGE);
  if (t[p] == 10 && p == n - 1) return cyr_normal(d, LAST);
  if (t[p] < 0x80) return cyr_normal(d, d->kind_of[d->cls[t[p]]]);
  int size;
  const int col = cyr_wide(d, t, p, n, &size);
  return col < 0 ? col : cyr_normal(d, cyr_col_kind(d, col));
}
/* One step over a column that the inner loop could not do by itself */
#define CYR_NEXT(col, at)                                                                              \
  n_ = s->next[col];                                                                                   \
  if (n_->flags & S_NEW) { n_ = cyr_step(d, s, col, at); if (d->flushes > 12) { d->broken = true; return CYR_OVER; } }

/* The end of the match that begins in state s at place p, or of the leftmost one from there on; -1: none. *stop: how far it looked */
static i64 cyr_forward(CyrDfa* d, CyrState* s, const u8* t, i64 p, i64 n, i64* stop) {
  i64 last = -1;
  const i64 end = d->uses & USES_LAST && n > p && t[n - 1] == 10 ? n - 1 : n;
  CyrState* n_;
  while (p < end) {
    n_ = s->next[d->cls[t[p]]];
    if (__builtin_expect(n_->flags != 0, 0)) {
      int size = 1;
      if (n_->flags & S_NEW) {
        int col = d->cls[t[p]];
        if (n_->flags & S_WIDE) { col = cyr_wide(d, t, p, n, &size); if (col < 0) return col; }
        CYR_NEXT(col, p)
      }
      if (n_->flags & S_MATCH) last = p;
      if (n_->flags & S_DEAD) { *stop = p; return last; }
      p += size;
      s = n_;
      if (n_->flags & S_IDLE && p < end && d->filter->len) {
        const i64 q = cyr_skip(d, t, p, n);
        if (q < 0) { *stop = n; return last; }
        if (q > p) {
          p = q;
          if (d->uses) { const int kind = cyr_kind_before(d, t, p, n); if (kind < 0) return kind; s = cyr_state(d, NULL, 0, kind, s->mode, false); }
          else s = cyr_state(d, NULL, 0, OTHER, s->mode, false);
        }
      }
      continue;
    }
    s = n_;
    p++;
  }
  if (p < n) {
    CYR_NEXT(CYR_COL_LAST(d), p)
    if (n_->flags & S_MATCH) last = p;
    if (n_->flags & S_DEAD) { *stop = p; return last; }
    s = n_;
  }
  CYR_NEXT(CYR_COL_END(d), n)
  if (n_->flags & S_MATCH) last = n;
  *stop = n;
  return last;
}
/* The first place, not before `from`, where a match that ends at p can begin */
static i64 cyr_backward(CyrDfa* d, const u8* t, i64 p, i64 from, i64 n) {
  const int after = cyr_kind_at(d, t, p, n);
  if (after < 0) return after;
  const i32 start = (i32)d->prog[R_BACK];
  CyrState *s = cyr_state(d, &start, 1, after, M_BACK, false), *n_;
  i64 last = -1;
  while (p > from) {
    int col = d->cls[t[p - 1]], size = 1;
    if (t[p - 1] >= 0x80) { const i64 q = cyr_back(t, p); col = cyr_wide(d, t, q, n, &size); if (col < 0) return col; size = (int)(p - q); }
    else if (p == n && t[p - 1] == 10 && d->uses & USES_LAST) col = CYR_COL_LAST(d);
    CYR_NEXT(col, p)
    if (n_->flags & S_MATCH) last = p;
    if (n_->flags & S_DEAD) return last;
    s = n_;
    p -= size;
  }
  int col = CYR_COL_END(d), size;
  if (p > 0) { col = d->cls[t[p - 1]]; if (t[p - 1] >= 0x80) { col = cyr_wide(d, t, cyr_back(t, p), n, &size); if (col < 0) return col; } }
  CYR_NEXT(col, p)
  if (n_->flags & S_MATCH) last = p;
  return last;
}

enum { RUN_ONCE = 1, RUN_WHOLE = 2, RUN_NOT_EMPTY = 4 }; /* only at this place; only up to the end; not empty at the first place */
/* The next match from p on in t[0 .. n): 1 and its place in *a, *b; or 0, CYR_ASK, CYR_OVER */
static i64 cyr_find(CyrDfa* d, const u8* t, i64 p, i64 n, i64 mode, i64* a, i64* b) {
  const i32 start = (i32)d->prog[R_START];
  i64 stop;
  if (mode & RUN_ONCE) {
    const int kind = cyr_kind_before(d, t, p, n);
    if (kind < 0) return kind;
    const i64 e = cyr_forward(d, cyr_state(d, &start, 1, kind, (mode & RUN_WHOLE ? M_WHOLE : 0) | (mode & RUN_NOT_EMPTY ? M_NOT_EMPTY : 0), false), t, p, n, &stop);
    *a = p; *b = e;
    return e < -1 ? e : e >= 0;
  }
  if (d->filter->inside) { if ((p = cyr_skip(d, t, p, n)) < 0) return 0; }
  else if (d->filter->len) { /* try the places that the filter finds one by one, unless that means to read the same text again and again */
    while (d->wasted <= 256 + 2 * (p - d->begin)) {
      p = cyr_seek(d->filter, t, p, n);
      if (p < 0) return 0;
      const int kind = cyr_kind_before(d, t, p, n);
      if (kind < 0) return kind;
      if (!d->begin_at[kind]) d->begin_at[kind] = cyr_state(d, &start, 1, kind, 0, false);
      const i64 e = cyr_forward(d, d->begin_at[kind], t, p, n, &stop);
      if (e < -1) return e;
      if (e >= 0) { *a = p; *b = e; return 1; }
      d->wasted += stop - p + 8; /* a start costs as much as reading some characters */
      do p++; while (p < n && (t[p] & 0xC0) == 0x80);
    }
  }
  const int kind = cyr_kind_before(d, t, p, n);
  if (kind < 0) return kind;
  const i64 e = cyr_forward(d, cyr_state(d, NULL, 0, kind, M_ALIVE | (mode & RUN_NOT_EMPTY ? M_NOT_EMPTY : 0), false), t, p, n, &stop);
  if (e < 0) return e < -1 ? e : 0;
  const i64 s = cyr_backward(d, t, e, p, n);
  if (s < 0) return s < -1 ? s : CYR_OVER; /* cannot be */
  *a = s; *b = e;
  return 1;
}

/* Up to `most` matches from byte `at` on: their starts and ends as bytes in `out`. Returns their number, CYR_ASK or CYR_OVER. */
CYR_FN i64 cyr_matches(const void* prog, i64 id, CyaText text, i64 at, i64 end, i64 mode, const void* out, i64 most) {
  CyrDfa* d = cyr_dfa(prog, id);
  const u8* t = CYA_DATA(text);
  cya_int* o = CYA_INTS(out);
  i64 k = 0;
  if (d->broken) return CYR_OVER;
  d->filter = &d->filters[CYR_ASCII(text)];
  d->near = -1; d->begin = at; d->wasted = 0;
  while (k < most) {
    i64 a, b;
    const i64 r = cyr_find(d, t, at, end, mode, &a, &b);
    if (r < 0) return k ? k : r;
    if (!r) break;
    o[2 * k] = a; o[2 * k + 1] = b; k++;
    at = b;
    mode = a == b ? mode | RUN_NOT_EMPTY : mode & ~RUN_NOT_EMPTY;
  }
  CYA_KEEP(text);
  return k;
}
/* The blocks of 256 characters that occur in the text from byte `at` on, each once: those without kinds, or `all`. Returns their number; `out` gets as many as
   it has room for. */
CYR_FN i64 cyr_pages(const void* prog, i64 id, CyaText text, i64 at, bool all, const void* out) {
  const CyrDfa* d = cyr_dfa(prog, id);
  const u8* t = CYA_DATA(text);
  const i64 n = CYA_SIZE(text), most = CYA_LEN(out);
  u64 seen[4352 / 64] = { 0 };
  i64 k = 0;
  if (at > 0 && at < n) at = cyr_back(t, at); /* the character before counts for \b */
  else if (at >= n && n) at = cyr_back(t, n);
  while (at < n) {
    if (t[at] < 0x80) { at++; continue; }
    u32 c;
    at += cyr_decode(t + at, n - at, &c);
    const u32 page = c >> 8;
    if (seen[page / 64] >> page % 64 & 1) continue;
    seen[page / 64] |= (u64)1 << page % 64;
    if (!all && d->pages && d->pages[page]) continue;
    if (k < most) CYA_INTS(out)[k] = page;
    k++;
  }
  CYA_KEEP(text);
  return k;
}
CYR_FN void cyr_define(const void* prog, i64 id, const void* pages, const void* answers) {
  CyrDfa* d = cyr_dfa(prog, id);
  if (!d->pages) d->pages = cyr_get(4352 * sizeof *d->pages);
  for (i64 p = 0; p < CYA_LEN(pages); p++) {
    const cya_int* a = CYA_INTS(answers) + 256 * p;
    const i64 page = CYA_INTS(pages)[p];
    if (d->pages[page]) continue;
    u8* m = cyr_get(256);
    for (int i = 0; i < 256; i++) {
      int k = 0;
      while (k < d->wides && d->answers[k] != (u64)a[i]) k++;
      if (k == CYR_WIDES) { d->broken = true; k = 0; }
      else if (k == d->wides) d->answers[d->wides++] = (u64)a[i];
      m[i] = (u8)k;
    }
    d->pages[page] = m;
  }
}

/* ------------------------------------------------------------------ patterns that were compiled before */

/* Every thread remembers the objects of the program for the last patterns, until the next collection: it may take them, as nothing here counts
   as a use. An object with a finalizer, made at the same time, tells the open regions that their memory is needed, and empties the table when it
   goes: also at the end of the heap of a thread, whose next heap would count collections from the start again. */
typedef struct CyrKept { u64 hash, epoch; void* object; } CyrKept;
#ifdef CY_MT
static __thread CyrKept cyr_kept[64];
#else
static CyrKept cyr_kept[64];
#endif
static u64 cyr_hash(CyaText text, i64 flags) {
  const u8* t = CYA_DATA(text);
  u64 h = (u64)flags * 0x9E3779B97F4A7C15ull + 1;
  for (i64 i = 0; i < CYA_SIZE(text); i++) h = (h ^ t[i]) * 0x100000001B3ull;
  return h ^ h >> 29;
}
static void cyr_forget(void* cell) { memset(cyr_kept, 0, sizeof cyr_kept); }
CYR_FN void* cyr_known(CyaText text, i64 flags) {
  const u64 h = cyr_hash(text, flags);
  const CyrKept* k = &cyr_kept[h % 64];
  return k->object && k->hash == h && k->epoch == cy_gc_epoch() ? k->object : NULL;
}
CYR_FN void cyr_keep(CyaText text, i64 flags, void* object) {
  cy_handle(sizeof(CyHandle), cyr_forget);
  const u64 h = cyr_hash(text, flags);
  cyr_kept[h % 64] = (CyrKept){ h, cy_gc_epoch(), object };
}
#endif
