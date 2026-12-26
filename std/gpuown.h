/* A part of gpucuda.h: many starts over own elements in one.

   for k in range(10): move(ps, suns, dt): every iteration changes only its own elements, and the next start is the same loop with the same numbers and the same arrays.
   The compiler knows such loops and has a text that makes any number of rounds in registers (gpu/own.rs). Starts of such a loop are held back here, as the rounds of
   automata are, and run as one when something else wants the card, when they are as many as the last time, or when more would take too long.

   Holding back must not let the card wait. So a start that is alone goes at once: the first one after something new, and every one of a program that makes a single step for
   each picture. While the card works on it, the next ones come together. How many followed one another is remembered: when that number is reached the next time, they run
   without waiting for whoever will ask for the result. And a program that comes back only after the card could have been ready gets no profit from this, so its starts
   are not held.
   CYPRA_PTX_OWN=off: every start for itself (also for the compiler, which then makes no such texts). */
struct CygOwn {
  const char* text[4];                                                  /* rows with blocks of their own, short rows; + 2: for starts whose numbers from outside differ */
  u8 columns, wide; u16 column[8];                                      /* those that may differ, by their place in w_; bits: it has two halves, but fits into the first one */
  i32 lists; u32 writes;                                                /* how many it uses; bits: those that it changes */
  i32 bytes;                                                            /* that an iteration reads or writes once now, and not in every round */
  i32 gl[4];                                                            /* 0 not translated yet, -1 impossible */
  i32 expect;                                                           /* so many starts followed one another the last time */
  f64 moved;                                                            /* bytes that could have stayed in registers until now */
};
typedef struct CygOwn CygOwn;
enum { CYCU_TOGETHER = 64 };                                            /* more save no more: then the loop calculates longer than it reads and writes */
CY_ONE struct {
  bool off, patient;                                                    /* patient, for tests: it does not matter how much time goes by between the starts */
  CygOwn* offer;                                                        /* what the next start is: */
  i32 v; u32 g[3]; f64 one; i64 items;                                  /* which text, its blocks, about the seconds of one start */
  /* the last start, whether it was held or not (cycu_held.own, .program and .words belong to it, too) */
  i32 kind, burst;                                                      /* burst: starts since something else came */
  u32 grid[3];
  i64 last, pause;                                                      /* ns: when it was given away; a start that comes later than this follows nobody */
  u64 at[CYCU_SLOTS];
  u64 needs; CygSteps* who;                                             /* for automata: how often something else came, and the last one */
  bool differ;                                                          /* the numbers of what is held back are not all the same: */
  u32 table[CYCU_TOGETHER * 8];                                         /* these, start by start */
} cycu_own;

static void cycu_offer_own(CygOwn* s, i32 v, const u32 g[3], i64 items, f64 cost, f64 effort) {
  const f64 moves = (f64)items * (f64)s->bytes / 2e11, works = cost > 0 ? cost * (f64)items : effort * (f64)items / cygc.rate;
  cycu_own.offer = cycu_own.off ? NULL : s;
  cycu_own.v = v;
  memcpy(cycu_own.g, g, sizeof cycu_own.g);
  cycu_own.items = items;
  cycu_own.one = moves > works ? moves : works;
}
static void cycu_run_own(void) {
  const i32 n = cycu_held.n;
  if (n < 1) return;
  const CygOwn* s = cycu_held.own;
  const CycuProgram *p = &cycu.program[cycu_held.program - 1], *q = n > 1 ? &cycu.program[s->gl[cycu_own.kind + 2 * cycu_own.differ] - 1] : p;
  u32 w[801 + CYCU_TOGETHER * 8] = { 0 };
  void* a[CYCU_SLOTS + 1];
  memcpy(w, cycu_held.words, (size_t)p->words * 4);
  if (n > 1) {
    w[7] = 1;
    w[8] = cycu_own.grid[0];
    w[p->words] = (u32)n;
    memcpy(w + p->words + 1, cycu_own.table, (size_t)(n * s->columns) * 4);
  }
  a[0] = w;
  for (i32 i = 0; i < q->params; i++) a[i + 1] = &cycu_own.at[i];
  const u32* g = n > 1 ? cycu_own.grid : cycu_held.grid;
  cycu_ok(cycu.cuLaunchKernel(q->f, g[0], g[1], g[2], q->block[0], q->block[1], q->block[2], 0, NULL, a, NULL));
  cycu_own.last = cygc_now();
  __atomic_store_n(&cycu_held.n, 0, __ATOMIC_RELAXED);
}
/* The same for the rounds of an automaton (cycu_hold): true when this start goes at once. The last time there was only one before somebody asked for something, or nobody
   knows yet: then the card would only wait. And when there are as many rounds as the last time, all of them run (burst == expect) */
static bool cycu_alone(CygSteps* s) {
  if (cycu_own.who != s) { cycu_own.who = s; cycu_own.needs++; }
  if (s->needs != cycu_own.needs) { s->needs = cycu_own.needs; s->expect = s->burst; s->burst = 0; }
  if (s->burst < 1 << 30) s->burst++;
  return s->burst == 1 && s->expect < 2;
}
/* A mistake in one of many starts that ran as one: every start has its place, and the first one is reported (NOTED in gpu/own.rs) */
static void cycu_own_error(volatile u32* err) {
  for (i32 k = CYCU_TOGETHER - 1; k >= 0; k--) {
    volatile u32* x = err + 17 + k * 16;
    if (!x[0]) continue;
    for (i32 i = 0; i < 3; i++) err[i] = x[i];
    x[0] = 0;
  }
}
/* Something else comes: what follows will be a first start again. Nothing may be held back any more */
static void cycu_own_end(void) {
  if (!cycu_held.own) return;
  cycu_held.own->expect = cycu_own.burst;
  cycu_held.own = NULL;
}
/* Is this start the same as the last one, but for numbers that may differ? The number of the start (10) says nothing to such a loop */
static bool cycu_again(const CygOwn* s, const CycuProgram* q) {
  if (cycu_held.program != cycu.now || cycu_own.kind != cycu_own.v || memcmp(cycu_own.at, cycu.store + q->first, (size_t)q->params * sizeof *cycu.store)) return false;
  for (i32 i = 0; i < q->words; i++) if (cycu_held.words[i] != q->w[i] && i != 10) {
    bool may = false;
    for (i32 c = 0; c < s->columns; c++) may |= i == s->column[c] || (i == s->column[c] + 1 && s->wide >> c & 1);
    if (!may) return false;
  }
  return true;
}
/* A list that it changes must not be there a second time, nor may the processor see it all the time */
static bool cycu_own_fits(const CygOwn* s, const CycuProgram* q) {
  if (q->words >= 800 || q->words < 11) return false;
  const u64* at = cycu.store + q->first;
  for (i32 i = 0; i < s->lists; i++) {
    if (cycu_buf(cycu.bound[q->first + i])->host) return false;
    if (s->writes >> i & 1) for (i32 j = 0; j < s->lists; j++) if (j != i && at[j] == at[i]) return false;
  }
  return true;
}
/* The start of program cycu.now can wait; false: it has to run now. x, y, z: its blocks */
static bool cycu_hold_own(u32 x, u32 y, u32 z) {
  CygOwn* s = cycu_own.offer;
  const CycuProgram* q = &cycu.program[cycu.now - 1];
  const i64 now = s ? cygc_now() : 0;
  cycu_own.offer = NULL;
  cycu_own.who = NULL;
  if (cycu_held.own && (cycu_held.own != s || (now - cycu_own.last > cycu_own.pause && !cycu_own.patient) || !cycu_again(s, q))) { cycu_run_held(false); cycu_own_end(); }
  if (!s) return false;
  if (!cycu_held.own) {
    cycu_run_held(false); /* rounds of an automaton */
    /* one start may not take longer than those of all loops (`step` in gpu.h) */
    const f64 most = 0.04 / (cycu_own.one + 1e-9);
    if (most < 2 || !cycu_own_fits(s, q)) return false;
    cycu_held.own = s;
    cycu_held.steps = NULL;
    cycu_held.most = most < CYCU_TOGETHER ? (i32)most : CYCU_TOGETHER;
    cycu_held.program = cycu.now;
    cycu_held.grid[0] = x; cycu_held.grid[1] = y; cycu_held.grid[2] = z;
    memcpy(cycu_held.words, q->w, (size_t)q->words * 4);
    cycu_own.differ = false;
    memcpy(cycu_own.at, cycu.store + q->first, (size_t)q->params * sizeof *cycu.store);
    memcpy(cycu_own.grid, cycu_own.g, sizeof cycu_own.g);
    cycu_own.kind = cycu_own.v;
    cycu_own.burst = 0;
    cycu_own.pause = 20000 + (i64)(cycu_own.one * 2e9);
  }
  cycu_own.last = now;
  if (cycu_own.burst < 1 << 30) cycu_own.burst++;
  if (cycu_own.burst == 1 && s->expect < 2) return false;
  if (!s->gl[cycu_own.kind] && !s->gl[cycu_own.kind + 2]) {
    /* the driver needs some hundredths of a second for the text, once: not for a program that is soon done. In that time a card moves some GB */
    s->moved += (f64)cycu_own.items * (f64)s->bytes;
    if (!cyg.always && s->moved < 0x1p32) return false;
  }
  /* it stays here, behind n others */
  const i32 n = cycu_held.n;
  u32* row = cycu_own.table + n * s->columns;
  for (i32 c = 0; c < s->columns; c++) row[c] = q->w[s->column[c]];
  const bool differ = n && (cycu_own.differ || memcmp(row, cycu_own.table, (size_t)s->columns * 4));
  if (n) {
    const i32 k = cycu_own.kind + 2 * differ;
    if (!s->gl[k]) {
      const u32 block[3] = { q->block[0], q->block[1], q->block[2] }, p = cycu_translate(s->text[k], q->first, q->params, q->words + 1, block);
      s->gl[k] = p ? (i32)p : -1;
      q = &cycu.program[cycu.now - 1]; /* (the list may have moved) */
    }
    if (s->gl[k] < 0) { cycu_run_own(); return false; }
  } else {
    if (s->gl[cycu_own.kind] < 0 || s->gl[cycu_own.kind + 2] < 0) return false;
    memcpy(cycu_held.words, q->w, (size_t)q->words * 4);
  }
  cycu_own.differ = differ;
  for (i32 i = 0; i < s->lists; i++) if (s->writes >> i & 1) cycu_buf(cycu.bound[q->first + i])->small = 0;
  __atomic_store_n(&cycu_held.n, n + 1, __ATOMIC_RELAXED);
  if (n + 1 >= cycu_held.most || cycu_own.burst == s->expect) cycu_run_own();
  return true;
}
