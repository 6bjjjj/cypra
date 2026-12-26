/* One kernel for matrix products, as a template: blas.c includes this file for each element type and each kind of processor. It uses

     NAME     prefix of the functions, and the name of the finished Kernel
     E, S     element type (f32, f64), and the end of the names of its intrinsics (ps, pd)
     B, V     bytes of a vector, and vectors in the row of a tile
     MR       rows of a tile
     TARGET   the attribute that allows the instructions
     MASKS    how a part of a vector is read and written: 0 through a copy, 1 with the instructions of AVX2, 2 with those of AVX-512 */
#define JOIN_(a, b) a##b
#define JOIN(a, b) JOIN_(a, b)
#define N(name) JOIN(NAME, _##name)
#define L ((i64)(B / sizeof(E)))
#define W (V * L)
typedef E N(vec) __attribute__((vector_size(B), aligned(sizeof(E)), may_alias));

#if MASKS == 2
#define SETUP(last) const __mmask16 mask = (__mmask16)((1u << (last)) - 1)
#if B == 64
#define LOADM(p) JOIN(_mm512_maskz_loadu_, S)(mask, p)
#define STOREM(p, value) JOIN(_mm512_mask_storeu_, S)(p, mask, value)
#else
#define LOADM(p) JOIN(_mm256_maskz_loadu_, S)((__mmask8)mask, p)
#define STOREM(p, value) JOIN(_mm256_mask_storeu_, S)(p, (__mmask8)mask, value)
#endif
#elif MASKS == 1
#define SETUP(last) const __m256i mask = _mm256_loadu_si256((const __m256i*)(const void*)((const char*)ones_zeros + 32 - (last) * (i64)sizeof(E)))
#define LOADM(p) JOIN(_mm256_maskload_, S)(p, mask)
/* the instruction for a masked store is very slow on some processors */
#define STOREM(p, value) do { E u_[B / sizeof(E)]; memcpy(u_, &(value), sizeof u_); for (i64 i_ = 0; i_ < last; i_++) (p)[i_] = u_[i_]; } while (0)
#else
#define SETUP(last) ((void)(last))
#define LOADM(p) *(const N(vec)*)(p)
#define STOREM(p, value) *(N(vec)*)(p) = (value)
#endif

/* x[r][c] += a[r][k] * p[k][c] for mr rows and nv vectors of columns; of the last vector only `last` numbers exist unless it is `whole` */
#define AT(q, i) (whole || (i) + 1 < nv ? *(const N(vec)*)((q) + (i) * L) : (N(vec))LOADM((q) + (i) * L))
TARGET static inline __attribute__((always_inline)) void N(tile)(const i64 mr, const i64 nv, const bool whole, i64 last, i64 kc, E* x, i64 xr, const E* a, i64 ar, i64 ak, const E* p, i64 ps) {
  N(vec) t[MR][V];
  SETUP(last);
  _Pragma("GCC unroll 8") for (i64 r = 0; r < mr; r++) _Pragma("GCC unroll 4") for (i64 v = 0; v < nv; v++) t[r][v] = AT(x + r * xr, v);
  for (i64 k = 0; k < kc; k++, p += ps, a += ak) {
    N(vec) y[V];
    _Pragma("GCC unroll 4") for (i64 v = 0; v < nv; v++) y[v] = AT(p, v);
    _Pragma("GCC unroll 8") for (i64 r = 0; r < mr; r++) {
      const E s = a[r * ar];
      _Pragma("GCC unroll 4") for (i64 v = 0; v < nv; v++) t[r][v] += s * y[v];
    }
  }
  _Pragma("GCC unroll 8") for (i64 r = 0; r < mr; r++) _Pragma("GCC unroll 4") for (i64 v = 0; v < nv; v++) {
    if (whole || v + 1 < nv) *(N(vec)*)(x + r * xr + v * L) = t[r][v];
    else STOREM(x + r * xr + v * L, t[r][v]);
  }
}
#define ONE(R, M, FULL) case R * 4 + M: if (R <= MR && M <= V) N(tile)(R <= MR ? R : 1, M <= V ? M : 1, FULL, last, kc, x, xr, a, ar, ak, p, ps); return;
#define ROW(R, FULL) ONE(R, 1, FULL) ONE(R, 2, FULL) ONE(R, 3, FULL)
#define ALL(FULL) switch (mr * 4 + nv) { default: return; ROW(1, FULL) ROW(2, FULL) ROW(3, FULL) ROW(4, FULL) ROW(5, FULL) ROW(6, FULL) ROW(7, FULL) ROW(8, FULL) }
TARGET static __attribute__((noinline)) void N(rows)(i64 mr, i64 nv, i64 last, i64 kc, E* x, i64 xr, const E* a, i64 ar, i64 ak, const E* p, i64 ps) {
#if MASKS == 2
  ALL(false)
#else
  if (MASKS == 0 || last == L) { ALL(true) }
#if MASKS == 1
  ALL(false)
#endif
#endif
}

#ifdef CY_DOTS
/* x[r][c] = first + a[r][0] * y[c][0] + a[r][1] * y[c][1] + ..., where x[r], a[r] and y[c] are lists, see dots.c. The numbers of y for the
   columns of a tile are copied so that they lie side by side, those of a for its rows as well. */
TARGET static void N(dots)(const AnyList* const* x, const AnyList* const* a, i64 rows, const AnyList* const* y, i64 cols, i64 inner, E first, E* room) {
  const i64 deep = inner < KC ? inner : KC;
  E *const p = room, *const turned = room + deep * W;
  for (i64 k0 = 0; k0 < inner; k0 += KC) for (i64 r0 = 0; r0 < rows; r0 += RC) {
    const i64 kc = inner - k0 < KC ? inner - k0 : KC, nr = rows - r0 < RC ? rows - r0 : RC;
    for (i64 r = 0; r < nr; r += MR) {
      const i64 mr = nr - r < MR ? nr - r : MR;
      for (i64 i = 0; i < mr; i++) {
        const E* const from = (const E*)a[r0 + r + i]->data + k0;
        E* const to = turned + r * kc + i;
        for (i64 k = 0; k < kc; k++) to[k * mr] = from[k];
      }
    }
    for (i64 c = 0; c < cols; c += W) {
      const i64 w = cols - c < W ? cols - c : W, nv = (w + L - 1) / L, wide = nv * L;
      const E* from[W];
      for (i64 i = 0; i < w; i++) from[i] = (const E*)y[c + i]->data + k0;
      i64 i = 0;
      for (; i + 4 <= w; i += 4) COLUMNS4(E, p + i, wide, from + i, kc);
      for (; i < w; i++) for (i64 k = 0; k < kc; k++) p[k * wide + i] = from[i][k];
      for (; i < wide; i++) for (i64 k = 0; k < kc; k++) p[k * wide + i] = 0;
      for (i64 r = 0; r < nr; r += MR) {
        const i64 mr = nr - r < MR ? nr - r : MR;
        E t[MR * W];
        if (k0) for (i64 j = 0; j < mr; j++) memcpy(t + j * wide, (const E*)x[r0 + r + j]->data + c, (size_t)w * sizeof(E));
        else for (i64 j = 0; j < mr * wide; j++) t[j] = first;
        N(rows)(mr, nv, L, kc, t, wide, turned + r * kc, 1, mr, p, wide);
        for (i64 j = 0; j < mr; j++) memcpy((E*)x[r0 + r + j]->data + c, t + j * wide, (size_t)w * sizeof(E));
      }
    }
  }
}
#else
/* A panel of w <= W columns: tile after tile. When a is `turned`, the numbers for the rows of a tile lie next to one another. */
TARGET static void N(panel)(i64 rows, i64 w, i64 kc, E* x, i64 xr, const E* a, i64 ar, i64 ak, bool turned, const E* p, i64 ps) {
#if MASKS
  const i64 nv = (w + L - 1) / L, last = w - (nv - 1) * L;
#else
  /* the columns that do not fill a vector are copied, with zeros behind them */
  const i64 nv = w / L, last = L, rest = w % L;
  E q[KC * L] __attribute__((aligned(ALIGN)));
  if (rest) for (i64 k = 0; k < kc; k++) for (i64 i = 0; i < L; i++) q[k * L + i] = i < rest ? p[k * ps + nv * L + i] : 0;
#endif
  for (i64 r = 0; r < rows; r += MR) {
    const i64 mr = rows - r < MR ? rows - r : MR, fr = turned ? 1 : ar, fk = turned ? mr : ak;
    E* const at = x + r * xr;
    const E* const from = a + r * (turned ? kc : ar);
#if MASKS
    N(rows)(mr, nv, last, kc, at, xr, from, fr, fk, p, ps);
#else
    if (nv) N(rows)(mr, nv, last, kc, at, xr, from, fr, fk, p, ps);
    if (rest) {
      E t[MR * L];
      for (i64 i = 0; i < mr; i++) for (i64 c = 0; c < L; c++) t[i * L + c] = c < rest ? at[i * xr + nv * L + c] : 0;
      N(rows)(mr, 1, L, kc, t, L, from, fr, fk, q, L);
      for (i64 i = 0; i < mr; i++) for (i64 c = 0; c < rest; c++) at[i * xr + nv * L + c] = t[i * L + c];
    }
#endif
  }
}

/* y stays where it is */
TARGET static void N(direct)(const Job* j) {
  for (i64 k0 = 0; k0 < j->inner; k0 += KC) {
    const i64 kc = j->inner - k0 < KC ? j->inner - k0 : KC;
    for (i64 c = 0; c < j->cols; c += W)
      N(panel)(j->rows, j->cols - c < W ? j->cols - c : W, kc, (E*)j->x + c, j->xr, (const E*)j->a + k0 * j->ak, j->ar, j->ak, false, (const E*)j->y + k0 * j->yk + c, j->yk);
  }
}

/* w numbers of each of kc rows of y, one row after the other in p, with zeros up to W */
TARGET static void N(copy)(E* p, const E* y, i64 yk, i64 kc, i64 w) {
  if (w == W) for (i64 k = 0; k < kc; k++) memcpy(p + k * W, y + k * yk, sizeof(E) * (size_t)W);
  else for (i64 k = 0; k < kc; k++) for (i64 i = 0; i < W; i++) p[k * W + i] = i < w ? y[k * yk + i] : 0;
}
/* The numbers of a for each tile, in the order in which they are used */
TARGET static void N(turn)(E* to, const E* a, i64 ar, i64 ak, i64 rows, i64 kc) {
  for (i64 r = 0; r < rows; r += MR, to += MR * kc) {
    const i64 mr = rows - r < MR ? rows - r : MR;
    const E* const from = a + r * ar;
    if (mr == MR) for (i64 k = 0; k < kc; k++) _Pragma("GCC unroll 8") for (i64 i = 0; i < MR; i++) to[k * MR + i] = from[i * ar + k * ak];
    else for (i64 k = 0; k < kc; k++) for (i64 i = 0; i < mr; i++) to[k * mr + i] = from[i * ar + k * ak];
  }
}
/* Tiles lo to hi - 1 of the job. They are independent of one another; the copy of y is made by whoever needs a part of it first. */
TARGET static void N(tiles)(void* job, i64 lo, i64 hi, i64 chunk) {
  (void)chunk;
  const Job* const j = job;
  E own[KC * W] __attribute__((aligned(ALIGN))), turned[(RC + MR) * KC] __attribute__((aligned(ALIGN)));
  /* turning a pays when enough columns use it, or when its rows would push one another out of the cache */
  const bool turn = j->ak != 1 || j->cols >= NARROW * j->across || j->ar * (i64)sizeof(E) % 2048 == 0;
  for (i64 t = lo; t < hi; t++) {
    /* rows and columns are divided evenly, at the borders of kernel tiles */
    const i64 row = t / j->across, col = t % j->across, panels = (j->cols + W - 1) / W;
    const i64 r0 = row * j->rows / j->down / MR * MR, r1 = row + 1 == j->down ? j->rows : (row + 1) * j->rows / j->down / MR * MR, nr = r1 - r0;
    const i64 c0 = col * panels / j->across * W, c1 = col + 1 == j->across ? j->cols : (col + 1) * panels / j->across * W;
    if (nr <= 0) continue;
    for (i64 k0 = 0; k0 < j->inner; k0 += KC) {
      const i64 kc = j->inner - k0 < KC ? j->inner - k0 : KC;
      const E* const a = (const E*)j->a + r0 * j->ar + k0 * j->ak;
      if (turn) N(turn)(turned, a, j->ar, j->ak, nr, kc);
      for (i64 c = c0; c < c1; c += W) {
        const i64 w = c1 - c < W ? c1 - c : W;
        E* p = (E*)j->copy + c * j->inner + k0 * W;
        u8* const state = j->state + c / W * j->parts + k0 / KC;
        const int what = ask(state);
        if (what == OWN) p = own;
        if (what != USE) N(copy)(p, (const E*)j->y + k0 * j->yk + c, j->yk, kc, w);
        if (what == MAKE) __atomic_store_n(state, DONE, __ATOMIC_RELEASE);
        N(panel)(nr, w, kc, (E*)j->x + r0 * j->xr + c, j->xr, turn ? turned : a, j->ar, j->ak, turn, p, W);
      }
    }
  }
}
static const Kernel NAME = { sizeof(E), W, N(direct), N(tiles) };
#endif

#undef JOIN_
#undef JOIN
#undef N
#undef L
#undef W
#undef SETUP
#undef LOADM
#undef STOREM
#undef AT
#undef ONE
#undef ROW
#undef ALL
#undef NAME
#undef E
#undef S
#undef B
#undef V
#undef MR
#undef TARGET
#undef MASKS
