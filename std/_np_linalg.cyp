# numpy.linalg: solving, inverses, determinants, factorisations, eigenvalues and singular values of real matrices.
#
# LU with partial pivoting and QR with Householder reflections work on blocks and leave most of the arithmetic to the matrix
# product; symmetric eigenvalues use tridiagonal QL, general ones Hessenberg QR, singular values Golub-Kahan. The signs of
# eigenvectors and singular vectors are arbitrary, as in every library, and may differ from numpy's.

from _np_core import *
from _np_kernel import *
from _np_matrix import add_product
from _np_more import diag, outer, triu, cross
from _np_einsum import tensordot, vecdot

extern "math.h" def __builtin_sqrt(x: float) -> float
extern "math.h" def __builtin_fabs(x: float) -> float
extern "math.h" def __builtin_hypot(x: float, y: float) -> float
extern "math.h" def __builtin_copysign(x: float, y: float) -> float
extern "math.h" def __builtin_log(x: float) -> float
extern "math.h" def __builtin_exp(x: float) -> float
extern "math.h" def __builtin_exp2(x: float) -> float
extern "math.h" def __builtin_log2(x: float) -> float
extern "math.h" def __builtin_floor(x: float) -> float

class LinAlgError(ValueError): pass

type _Matrix = ndarray[float, (int, int)]
type _Vector = ndarray[float, (int,)]
EPS = 2.220446049250313e-16

# A float copy by rows
def _matrix(a) -> _Matrix:
    x = asarray(a)
    s = x.shape
    z = zero_of(x._d)
    if isinstance(z, complex128): __error("this function of np.linalg takes no complex matrices: inv, solve, det, slogdet and norm do")
    elif isinstance(s, tuple[int, int]): return ndarray(flat_cast(0.0, x), 0, s, steps(s))
    else: raise LinAlgError(f"{len(s)}-dimensional array given. Array must be at least two-dimensional")
def _square(a) -> _Matrix:
    x = _matrix(a)
    if x.shape[0] != x.shape[1]: raise LinAlgError("Last 2 dimensions of the array must be square")
    return x
def _wrap(d: list[float], n: int, m: int) -> _Matrix: return ndarray(d, 0, (n, m), (m, 1))
def _vector(d: list[float]) -> _Vector: return ndarray(d, 0, (len(d),), (1,))

# Sums of squares of very large or very small numbers do not fit in a float: such a matrix is divided by a power of two first.
# Returns that power, 1 for the usual matrix.
def _tame(d: list[float]) -> float:
    top = 0.0
    for v in d: top = max(top, __builtin_fabs(v))
    if top == 0.0 or (top > 1e-75 and top < 1e75) or not top < 1e999: return 1.0
    unit = __builtin_exp2(__builtin_floor(__builtin_log2(top)))
    for i in range(len(d)): d[i] = d[i] / unit
    return unit
def _all_finite(d: list[float], message: str):
    for v in d:
        if v - v != 0.0: raise LinAlgError(message)
def _times(d: list[float], v: float):
    if v != 1.0:
        for i in range(len(d)): d[i] = d[i] * v

# ---------------------------------------------------------------- LU

struct _LU:
    d: list[float]      # L below the diagonal, U on and above it
    order: list[int]    # row i of the result was row order[i]
    sign: float
    singular: bool
# row[p:p + n] -= v * row[q:q + n]
def _subtract(a: list[float], p: int, v: float, q: int, n: int):
    for j in range(n): a[p + j] = a[p + j] - v * a[q + j]
def _swap(a: list[float], p: int, q: int, n: int):
    for j in range(n):
        t = a[p + j]
        a[p + j] = a[q + j]
        a[q + j] = t
PANEL = 48
def _lu(a: list[float], n: int) -> _LU:
    order = list(range(n))
    sign = 1.0
    singular = False
    t = [0.0] * (n * PANEL)
    for k in range(0, n, PANEL):
        e = min(k + PANEL, n)
        w = e - k
        h = n - k
        # the panel in a list of its own: h rows of w numbers
        for i in range(h): copy_row(t, i * w, 1, a, (k + i) * n + k, 1, w)
        for j in range(w):
            best = j
            size = __builtin_fabs(t[j * w + j])
            p = j * w + j
            for i in range(j + 1, h):
                p = p +% w
                v = __builtin_fabs(t[p])
                if v > size:
                    size = v
                    best = i
            if best != j:
                _swap(t, j * w, best * w, w)
                _swap(a, (k + j) * n, (k + best) * n, n)
                order[k + j], order[k + best] = order[k + best], order[k + j]
                sign = -sign
            pivot = t[j * w + j]
            if pivot == 0.0:
                singular = True
                continue
            for i in range(j + 1, h):
                v = t[i * w + j] / pivot
                t[i * w + j] = v
                if v != 0.0: _subtract(t, i * w + j + 1, v, j * w + j + 1, w - j - 1)
        for i in range(h): copy_row(a, (k + i) * n + k, 1, t, i * w, 1, w)
        if e < n:
            for i in range(1, w):
                for j in range(i):
                    v = t[i * w + j]
                    if v != 0.0: _subtract(a, (k + i) * n + e, v, (k + j) * n + e, n - e)
            add_product(-1.0, a, e * n + e, n, t, w * w, w, 1, a, k * n + e, n, 1, n - e, w, n - e)
    return _LU(a, order, sign, singular)

# x (n rows of m numbers) becomes inverse(L) @ x or inverse(U) @ x, in blocks of rows
def _solve_lower(a: list[float], n: int, x: list[float], m: int, unit: bool):
    for k in range(0, n, PANEL):
        e = min(k + PANEL, n)
        for i in range(k, e):
            for j in range(k, i):
                v = a[i * n + j]
                if v != 0.0: _reduce_row(x, i * m, v, j * m, m)
            if not unit: _scale(x, i * m, 1.0 / a[i * n + i], m)
        if e < n: add_product(-1.0, x, e * m, m, a, e * n + k, n, 1, x, k * m, m, 1, n - e, e - k, m)
def _solve_upper(a: list[float], n: int, x: list[float], m: int):
    e = n
    while e > 0:
        k = max(e - PANEL, 0)
        for i in range(e - 1, k - 1, -1):
            for j in range(i + 1, e):
                v = a[i * n + j]
                if v != 0.0: _reduce_row(x, i * m, v, j * m, m)
            u = a[i * n + i]
            for j in range(m): x[i * m + j] = x[i * m + j] / u
        if k > 0: add_product(-1.0, x, 0, m, a, k, n, 1, x, k * m, m, 1, k, e - k, m)
        e = k
def _reduce_row(x: list[float], p: int, v: float, q: int, m: int):
    if m == 1: x[p] = x[p] - v * x[q]
    else:
        for j in range(m): x[p + j] = x[p + j] - v * x[q + j]
def _scale(x: list[float], p: int, v: float, m: int):
    for j in range(m): x[p + j] = x[p + j] * v

# One right-hand side: dot products, no blocks
def _solve_vector(a: list[float], n: int, x: list[float]):
    for i in range(1, n): x[i] = x[i] - dot_row(0.0, a, i * n, 1, x, 0, 1, i)
    for i in range(n - 1, -1, -1): x[i] = (x[i] - dot_row(0.0, a, i * n + i + 1, 1, x, i + 1, 1, n - 1 - i)) / a[i * n + i]
def _solve_many(a: _Matrix, b: list[float], m: int) -> list[float]:
    n = a.shape[0]
    f = _lu(a._d, n)
    if f.singular: raise LinAlgError("Singular matrix")
    x = [0.0] * (n * m)
    for i in range(n): copy_row(x, i * m, 1, b, f.order[i] * m, 1, m)
    if m == 1: _solve_vector(f.d, n, x)
    else:
        _solve_lower(f.d, n, x, m, True)
        _solve_upper(f.d, n, x, m)
    return x
def _solve_f(a, b):
    x = _square(a)
    n = x.shape[0]
    y = asarray(b)
    s = y.shape
    if s[0] != n: raise ValueError(f"solve{1 if len(s) == 1 else ''}: Input operand 1 has a mismatch in its core dimension 0, with gufunc signature {'(m,m),(m)->(m)' if len(s) == 1 else '(m,m),(m,n)->(m,n)'} (size {s[0]} is different from {n})")
    m = count(s[1:])
    return ndarray(_solve_many(x, flat_cast(0.0, y), m), 0, s, steps(s))
def _inv_f(a) -> _Matrix:
    x = _square(a)
    n = x.shape[0]
    return _wrap(_solve_many(x, eye(n)._d, n), n, n)
def _det_f(a) -> float:
    x = _square(a)
    n = x.shape[0]
    f = _lu(x._d, n)
    r = f.sign
    for i in range(n): r *= f.d[i * n + i]
    return r
def _slogdet_f(a) -> (float, float):
    x = _square(a)
    n = x.shape[0]
    f = _lu(x._d, n)
    sign = f.sign
    r = 0.0
    for i in range(n):
        v = f.d[i * n + i]
        if v == 0.0: return (0.0, -1e999)
        if v < 0.0: sign = -sign
        r += __builtin_log(__builtin_fabs(v))
    return (sign, r)

def _cholesky_f(a) -> _Matrix:
    x = _square(a)
    n = x.shape[0]
    d = x._d
    for k in range(0, n, PANEL):
        # the columns k .. e - 1, after the earlier ones have been subtracted
        e = min(k + PANEL, n)
        for i in range(k, n):
            for j in range(k, min(i + 1, e)):
                v = d[i * n + j] - dot_row(0.0, d, i * n + k, 1, d, j * n + k, 1, j - k)
                if i == j:
                    if not v > 0.0: raise LinAlgError("Matrix is not positive definite")
                    d[i * n + i] = __builtin_sqrt(v)
                else: d[i * n + j] = v / d[j * n + j]
        if e < n: add_product(-1.0, d, e * n + e, n, d, e * n + k, n, 1, d, e * n + k, 1, n, n - e, e - k, n - e)
    for i in range(n): fill_row(d, i * n + i + 1, 1, 0.0, n - i - 1)
    return x

# ---------------------------------------------------------------- QR

# Reflections that turn the columns of a (stored as the rows of t) into a triangle. Each reflection is 1 - tau * v * v', v[0] = 1.
def _householder(t: list[float], n: int, k: int) -> (float, float):
    # row k of t, elements k .. n - 1: returns the diagonal element and tau
    p = k * n + k
    head = t[p]
    rest = dot_row(0.0, t, p + 1, 1, t, p + 1, 1, n - k - 1)
    if rest == 0.0: return (head, 0.0)
    size = __builtin_sqrt(head * head + rest)
    if size > 1e150 or size < 1e-150:
        # squares out of range: scale first
        big = 0.0
        for i in range(p, k * n + n): big = max(big, __builtin_fabs(t[i]))
        s = 0.0
        for i in range(p, k * n + n): s += (t[i] / big) * (t[i] / big)
        size = big * __builtin_sqrt(s)
    d = -__builtin_copysign(size, head)
    f = head - d
    for i in range(p + 1, k * n + n): t[i] = t[i] / f
    t[p] = 1.0
    return (d, (d - head) / d)
def _reflect(t: list[float], p: int, x: list[float], q: int, tau: float, n: int):
    # x[q:q + n] -= tau * (v . x) * v
    w = tau * dot_row(0.0, t, p, 1, x, q, 1, n)
    if w != 0.0:
        for i in range(n): x[q + i] = x[q + i] - w * t[p + i]
# The product of up to WIDE reflections of the columns at .. at + w - 1 is 1 - V' T V: the rows of v are the vectors,
# without their first `at` elements, t is a triangle. Applied at once, most of the arithmetic is a matrix product.
struct _Block:
    at: int
    w: int
    v: list[float]
    t: list[float]
WIDE = 32
# x (rows of n numbers, each of them a column of the matrix) times the block, or times its transpose
def _apply_block(b: _Block, x: list[float], p: int, rows: int, n: int, back: bool):
    w, h = b.w, n - b.at
    if rows <= 0: return
    y = [0.0] * (rows * w)
    add_product(1.0, y, 0, w, x, p + b.at, n, 1, b.v, 0, 1, h, rows, h, w)
    for i in range(rows):
        # y = y T, or y T'
        o = i * w
        if back:
            for j in range(w):
                s = 0.0
                for k in range(j, w): s += y[o + k] * b.t[j * w + k]
                y[o + j] = s
        else:
            for j in range(w - 1, -1, -1):
                s = 0.0
                for k in range(j + 1): s += y[o + k] * b.t[k * w + j]
                y[o + j] = s
    add_product(-1.0, x, p + b.at, n, y, 0, w, 1, b.v, 0, h, 1, rows, w, h)
struct _Reflections:
    n: int
    m: int
    r: list[float]      # the triangle, min(n, m) rows of m numbers
    blocks: list[_Block]
# The columns of the matrix are the m rows of t, n numbers each
def _factorise(t: list[float], n: int, m: int) -> _Reflections:
    k = min(n, m)
    unit = _tame(t)
    d = [0.0] * k
    tau = [0.0] * k
    blocks: list[_Block] = []
    for at in range(0, k, WIDE):
        w = min(WIDE, k - at)
        for i in range(at, at + w):
            d[i], tau[i] = _householder(t, n, i)
            if tau[i] != 0.0:
                for j in range(i + 1, at + w): _reflect(t, i * n + i, t, j * n + i, tau[i], n - i)
        h = n - at
        v = [0.0] * (w * h)
        for i in range(w): copy_row(v, i * h + i, 1, t, (at + i) * n + at + i, 1, h - i)
        c = [0.0] * (w * w)
        for i in range(w):
            v[i * h + i] = 1.0
            c[i * w + i] = tau[at + i]
            if tau[at + i] != 0.0:
                g = [dot_row(0.0, v, j * h + i, 1, v, i * h + i, 1, h - i) for j in range(i)]
                for j in range(i):
                    s = 0.0
                    for e in range(j, i): s += c[j * w + e] * g[e]
                    c[j * w + i] = -tau[at + i] * s
        b = _Block(at, w, v, c)
        _apply_block(b, t, (at + w) * n, m - at - w, n, False)
        blocks.append(b)
    r = [0.0] * (k * m)
    for j in range(m):
        for i in range(min(j + 1, k)): r[i * m + j] = d[i] if i == j else t[j * n + i]
    _times(r, unit)
    return _Reflections(n, m, r, blocks)
def _columns_of_q(f: _Reflections, w: int) -> list[float]:
    q = [0.0] * (w * f.n)                   # one column after another
    for j in range(w): q[j * f.n + j] = 1.0
    for i in range(len(f.blocks) - 1, -1, -1):
        b = f.blocks[i]
        _apply_block(b, q, b.at * f.n, w - b.at, f.n, True)
    return q
def _qr_f(a, mode: str = "reduced") -> (_Matrix, _Matrix):
    x = _matrix(a)
    n, m = x.shape
    if mode != "reduced" and mode != "complete": raise ValueError(f"Unrecognized mode '{mode}': 'reduced' and 'complete' are supported")
    f = _factorise(x.T.copy()._d, n, m)
    w = n if mode == "complete" else min(n, m)
    r = f.r + [0.0] * (w * m - len(f.r))
    return (_wrap(_columns_of_q(f, w), w, n).T.copy(), _wrap(r, w, m))

# ---------------------------------------------------------------- symmetric eigenvalues

# Householder reduction to tridiagonal form, then implicit QL (after EISPACK's tred2 and tql2). Returns the eigenvalues in
# ascending order and the eigenvectors as the columns of a matrix.
def _eigh(x: _Matrix, vectors: bool) -> (list[float], list[float]):
    n = x.shape[0]
    v = x._d
    d = [0.0] * n
    e = [0.0] * n
    if n == 0: return (d, v)
    u = [0.0] * (n * n)     # the reflections, one per row
    hs = [0.0] * n
    _reduce_symmetric(v, n, d, e, u, hs)
    # the transposed product of the reflections: the rotations combine its rows, and row k becomes an eigenvector
    z = [0.0] * (n * n if vectors else 0)
    if vectors:
        for i in range(n): z[i * n + i] = 1.0
        for i in range(1, n):
            if hs[i] != 0.0:
                for j in range(i): _reflect(u, i * n, z, j * n, 1.0 / hs[i], i)
    _ql(d, e, z, n, vectors)
    order = argsort_row(0.0, d, 0, 1, n)
    out = [0.0] * len(z)
    if vectors:
        for i in range(n): copy_row(out, i, n, z, order[i] * n, 1, n)
    return ([d[i] for i in order], out)
# a (lower triangle) = Q T Q', d and e[1:] the diagonals of T, row i of u the vector and hs[i] = |u|^2 / 2 of reflection i
def _reduce_symmetric(a: list[float], n: int, d: list[float], e: list[float], u: list[float], hs: list[float]):
    p = [0.0] * n
    for i in range(n - 1, 0, -1):
        r = i * n
        scale = 0.0
        for k in range(i): scale += __builtin_fabs(a[r + k])
        rest = 0.0
        for k in range(i - 1): rest += __builtin_fabs(a[r + k])
        if rest == 0.0:
            e[i] = a[r + i - 1]
            continue
        for k in range(i): u[r + k] = a[r + k] / scale
        h = dot_row(0.0, u, r, 1, u, r, 1, i)
        f = u[r + i - 1]
        g = -__builtin_copysign(__builtin_sqrt(h), f)
        e[i] = scale * g
        h -= f * g
        u[r + i - 1] = f - g
        hs[i] = h
        # p = A u / h
        for j in range(i): p[j] = 0.0
        for j in range(i):
            s = j * n
            p[j] = p[j] + dot_row(0.0, a, s, 1, u, r, 1, j + 1)
            f = u[r + j]
            for k in range(j): p[k] = p[k] + f * a[s + k]
        for j in range(i): p[j] = p[j] / h
        hh = dot_row(0.0, u, r, 1, p, 0, 1, i) / (h + h)
        for j in range(i): p[j] = p[j] - hh * u[r + j]
        for j in range(i):
            f = u[r + j]
            g = p[j]
            s = j * n
            for k in range(j + 1): a[s + k] = a[s + k] - (f * p[k] + g * u[r + k])
    for i in range(n): d[i] = a[i * n + i]
# rows p and q of z are turned by the angle with cosine c and sine s
def _rotate(z: list[float], p: int, q: int, c: float, s: float, n: int):
    for k in range(n):
        a = z[p + k]
        b = z[q + k]
        z[q + k] = s * a + c * b
        z[p + k] = c * a - s * b
# Rotations of the rows at and at + 1, to be done later
struct _Turns:
    at: list[int]
    c: list[float]
    s: list[float]
def _turn(z: list[float], n: int, t: _Turns):
    if n < 48:
        for k in range(len(t.at)): _rotate(z, t.at[k] * n, (t.at[k] + 1) * n, t.c[k], t.s[k], n)
    else:
        # every core turns some of the columns
        w = max(n // 48, 1) * 8
        parts = parallel [_turned_part(z, n, k, min(w, n - k), t) for k in range(0, n, w)]
        for i in range(len(parts)):
            k = i * w
            m = min(w, n - k)
            for j in range(n): copy_row(z, j * n + k, 1, parts[i], j * m, 1, m)
    t.at.clear()
    t.c.clear()
    t.s.clear()
def _turned_part(z: list[float], n: int, k: int, w: int, t: _Turns) -> list[float]:
    y = [0.0] * (n * w)
    for j in range(n): copy_row(y, j * w, 1, z, j * n + k, 1, w)
    for i in range(len(t.at)): _rotate(y, t.at[i] * w, (t.at[i] + 1) * w, t.c[i], t.s[i], w)
    return y
def _ql(d: list[float], e: list[float], z: list[float], n: int, vectors: bool):
    turns = _Turns([], [], [])
    for i in range(1, n): e[i - 1] = e[i]
    e[n - 1] = 0.0
    for l in range(n):
        tries = 0
        while True:
            m = l
            while m < n - 1:
                s = __builtin_fabs(d[m]) + __builtin_fabs(d[m + 1])
                if __builtin_fabs(e[m]) <= EPS * s: break
                m += 1
            if m == l: break
            tries += 1
            if tries > 60: raise LinAlgError("Eigenvalues did not converge")
            g = (d[l + 1] - d[l]) / (2.0 * e[l])
            r = __builtin_hypot(g, 1.0)
            g = d[m] - d[l] + e[l] / (g + __builtin_copysign(r, g))
            s, c, p = 1.0, 1.0, 0.0
            done = True
            for i in range(m - 1, l - 1, -1):
                f = s * e[i]
                b = c * e[i]
                r = __builtin_hypot(f, g)
                e[i + 1] = r
                if r == 0.0:
                    d[i + 1] = d[i + 1] - p
                    e[m] = 0.0
                    done = False
                    break
                s = f / r
                c = g / r
                g = d[i + 1] - p
                r = (d[i] - g) * s + 2.0 * c * b
                p = s * r
                d[i + 1] = g + p
                g = c * r - b
                if vectors:
                    turns.at.append(i)
                    turns.c.append(c)
                    turns.s.append(s)
            if len(turns.at) > 2000000: _turn(z, n, turns)
            if done:
                d[l] = d[l] - p
                e[l] = g
                e[m] = 0.0
    if vectors: _turn(z, n, turns)
def _eigh_f(a) -> (_Vector, _Matrix):
    # of the symmetric matrix given by the lower triangle
    x = _square(a)
    _all_finite(x._d, "Eigenvalues did not converge")
    n = x.shape[0]
    unit = _tame(x._d)
    d, v = _eigh(x, True)
    _times(d, unit)
    return (_vector(d), _wrap(v, n, n))
def _eigvalsh_f(a) -> _Vector:
    x = _square(a)
    _all_finite(x._d, "Eigenvalues did not converge")
    unit = _tame(x._d)
    d, v = _eigh(x, False)
    _times(d, unit)
    return _vector(d)

# ---------------------------------------------------------------- general eigenvalues

# Hessenberg form and shifted QR (EISPACK's orthes and hqr2, as in JAMA). v gets the vectors by columns.
struct _Eig:
    re: list[float]
    im: list[float]
    v: list[float]
def _hessenberg(h: list[float], v: list[float], n: int):
    ort = [0.0] * n
    for m in range(1, n - 1):
        scale = 0.0
        for i in range(m, n): scale += __builtin_fabs(h[i * n + m - 1])
        if scale == 0.0: continue
        s = 0.0
        for i in range(n - 1, m - 1, -1):
            ort[i] = h[i * n + m - 1] / scale
            s += ort[i] * ort[i]
        g = -__builtin_copysign(__builtin_sqrt(s), ort[m])
        s -= ort[m] * g
        ort[m] = ort[m] - g
        for j in range(m, n):
            f = 0.0
            for i in range(n - 1, m - 1, -1): f += ort[i] * h[i * n + j]
            f /= s
            for i in range(m, n): h[i * n + j] -= f * ort[i]
        for i in range(n):
            f = 0.0
            for j in range(n - 1, m - 1, -1): f += ort[j] * h[i * n + j]
            f /= s
            for j in range(m, n): h[i * n + j] -= f * ort[j]
        ort[m] = scale * ort[m]
        h[m * n + m - 1] = scale * g
        # the elements below keep the rest of the reflection
        v[m] = ort[m]
    first = v[:n]
    for i in range(n * n): v[i] = 0.0
    for i in range(n): v[i * n + i] = 1.0
    for m in range(n - 2, 0, -1):
        w = h[m * n + m - 1]
        if w != 0.0 and first[m] != 0.0:
            ort[m] = first[m]
            for i in range(m + 1, n): ort[i] = h[i * n + m - 1]
            for j in range(m, n):
                g = 0.0
                for i in range(m, n): g += ort[i] * v[i * n + j]
                g = g / ort[m] / w
                for i in range(m, n): v[i * n + j] += g * ort[i]
def _quotient(a: float, b: float, c: float, d: float) -> (float, float):
    z = complex128(a, b) / complex128(c, d)
    return (z.real, z.imag)
def _hqr2(h: list[float], v: list[float], nn: int) -> _Eig:
    re = [0.0] * nn
    im = [0.0] * nn
    n = nn - 1
    shift = 0.0
    p, q, r, s, z = 0.0, 0.0, 0.0, 0.0, 0.0
    norm = 0.0
    for i in range(nn):
        for j in range(max(i - 1, 0), nn): norm += __builtin_fabs(h[i * nn + j])
    count = 0
    while n >= 0:
        l = n
        while l > 0:
            s = __builtin_fabs(h[(l - 1) * nn + l - 1]) + __builtin_fabs(h[l * nn + l])
            if s == 0.0: s = norm
            if __builtin_fabs(h[l * nn + l - 1]) <= EPS * s: break
            l -= 1
        if l == n:
            h[n * nn + n] += shift
            re[n] = h[n * nn + n]
            n -= 1
            count = 0
        elif l == n - 1:
            w = h[n * nn + n - 1] * h[(n - 1) * nn + n]
            p = (h[(n - 1) * nn + n - 1] - h[n * nn + n]) / 2.0
            q = p * p + w
            z = __builtin_sqrt(__builtin_fabs(q))
            h[n * nn + n] += shift
            h[(n - 1) * nn + n - 1] += shift
            x = h[n * nn + n]
            if q >= 0.0:
                z = p + z if p >= 0.0 else p - z
                re[n - 1] = x + z
                re[n] = x - w / z if z != 0.0 else x + z
                x = h[n * nn + n - 1]
                s = __builtin_fabs(x) + __builtin_fabs(z)
                p = x / s
                q = z / s
                r = __builtin_sqrt(p * p + q * q)
                p /= r
                q /= r
                for j in range(n - 1, nn):
                    z = h[(n - 1) * nn + j]
                    h[(n - 1) * nn + j] = q * z + p * h[n * nn + j]
                    h[n * nn + j] = q * h[n * nn + j] - p * z
                for i in range(n + 1):
                    z = h[i * nn + n - 1]
                    h[i * nn + n - 1] = q * z + p * h[i * nn + n]
                    h[i * nn + n] = q * h[i * nn + n] - p * z
                for i in range(nn):
                    z = v[i * nn + n - 1]
                    v[i * nn + n - 1] = q * z + p * v[i * nn + n]
                    v[i * nn + n] = q * v[i * nn + n] - p * z
            else:
                re[n - 1] = x + p
                re[n] = x + p
                im[n - 1] = z
                im[n] = -z
            n -= 2
            count = 0
        else:
            x = h[n * nn + n]
            y = h[(n - 1) * nn + n - 1]
            w = h[n * nn + n - 1] * h[(n - 1) * nn + n]
            if count == 10:
                shift += x
                for i in range(n + 1): h[i * nn + i] -= x
                s = __builtin_fabs(h[n * nn + n - 1]) + __builtin_fabs(h[(n - 1) * nn + n - 2])
                x = 0.75 * s
                y = x
                w = -0.4375 * s * s
            if count == 30:
                s = (y - x) / 2.0
                s = s * s + w
                if s > 0.0:
                    s = __builtin_sqrt(s)
                    if y < x: s = -s
                    s = x - w / ((y - x) / 2.0 + s)
                    for i in range(n + 1): h[i * nn + i] -= s
                    shift += s
                    x = 0.964
                    y = x
                    w = x
            count += 1
            if count > 300: raise LinAlgError("Eigenvalues did not converge")
            m = n - 2
            while m >= l:
                z = h[m * nn + m]
                r = x - z
                s = y - z
                p = (r * s - w) / h[(m + 1) * nn + m] + h[m * nn + m + 1]
                q = h[(m + 1) * nn + m + 1] - z - r - s
                r = h[(m + 2) * nn + m + 1]
                s = __builtin_fabs(p) + __builtin_fabs(q) + __builtin_fabs(r)
                p /= s
                q /= s
                r /= s
                if m == l: break
                if __builtin_fabs(h[m * nn + m - 1]) * (__builtin_fabs(q) + __builtin_fabs(r)) < EPS * (__builtin_fabs(p) * (__builtin_fabs(h[(m - 1) * nn + m - 1]) + __builtin_fabs(z) + __builtin_fabs(h[(m + 1) * nn + m + 1]))): break
                m -= 1
            for i in range(m + 2, n + 1):
                h[i * nn + i - 2] = 0.0
                if i > m + 2: h[i * nn + i - 3] = 0.0
            for k in range(m, n):
                last = k == n - 1
                if k != m:
                    p = h[k * nn + k - 1]
                    q = h[(k + 1) * nn + k - 1]
                    r = 0.0 if last else h[(k + 2) * nn + k - 1]
                    x = __builtin_fabs(p) + __builtin_fabs(q) + __builtin_fabs(r)
                    if x == 0.0: continue
                    p /= x
                    q /= x
                    r /= x
                s = __builtin_sqrt(p * p + q * q + r * r)
                if p < 0.0: s = -s
                if s != 0.0:
                    if k != m: h[k * nn + k - 1] = -s * x
                    elif l != m: h[k * nn + k - 1] = -h[k * nn + k - 1]
                    p += s
                    x = p / s
                    y = q / s
                    z = r / s
                    q /= p
                    r /= p
                    for j in range(k, nn):
                        p = h[k * nn + j] + q * h[(k + 1) * nn + j]
                        if not last:
                            p += r * h[(k + 2) * nn + j]
                            h[(k + 2) * nn + j] -= p * z
                        h[k * nn + j] -= p * x
                        h[(k + 1) * nn + j] -= p * y
                    for i in range(min(n, k + 3) + 1):
                        p = x * h[i * nn + k] + y * h[i * nn + k + 1]
                        if not last:
                            p += z * h[i * nn + k + 2]
                            h[i * nn + k + 2] -= p * r
                        h[i * nn + k] -= p
                        h[i * nn + k + 1] -= p * q
                    for i in range(nn):
                        p = x * v[i * nn + k] + y * v[i * nn + k + 1]
                        if not last:
                            p += z * v[i * nn + k + 2]
                            v[i * nn + k + 2] -= p * r
                        v[i * nn + k] -= p
                        v[i * nn + k + 1] -= p * q
    if norm == 0.0: return _Eig(re, im, v)
    # back substitution for the vectors of the triangular form
    for n1 in range(nn - 1, -1, -1):
        p = re[n1]
        q = im[n1]
        if q == 0.0:
            l = n1
            h[n1 * nn + n1] = 1.0
            for i in range(n1 - 1, -1, -1):
                w = h[i * nn + i] - p
                r = 0.0
                for j in range(l, n1 + 1): r += h[i * nn + j] * h[j * nn + n1]
                if im[i] < 0.0:
                    z = w
                    s = r
                else:
                    l = i
                    if im[i] == 0.0: h[i * nn + n1] = -r / w if w != 0.0 else -r / (EPS * norm)
                    else:
                        x = h[i * nn + i + 1]
                        y = h[(i + 1) * nn + i]
                        q = (re[i] - p) * (re[i] - p) + im[i] * im[i]
                        t = (x * s - z * r) / q
                        h[i * nn + n1] = t
                        h[(i + 1) * nn + n1] = (-r - w * t) / x if __builtin_fabs(x) > __builtin_fabs(z) else (-s - y * t) / z
                    t = __builtin_fabs(h[i * nn + n1])
                    if EPS * t * t > 1.0:
                        for j in range(i, n1 + 1): h[j * nn + n1] /= t
        elif q < 0.0:
            l = n1 - 1
            if __builtin_fabs(h[n1 * nn + n1 - 1]) > __builtin_fabs(h[(n1 - 1) * nn + n1]):
                h[(n1 - 1) * nn + n1 - 1] = q / h[n1 * nn + n1 - 1]
                h[(n1 - 1) * nn + n1] = -(h[n1 * nn + n1] - p) / h[n1 * nn + n1 - 1]
            else: h[(n1 - 1) * nn + n1 - 1], h[(n1 - 1) * nn + n1] = _quotient(0.0, -h[(n1 - 1) * nn + n1], h[(n1 - 1) * nn + n1 - 1] - p, q)
            h[n1 * nn + n1 - 1] = 0.0
            h[n1 * nn + n1] = 1.0
            for i in range(n1 - 2, -1, -1):
                ra = 0.0
                sa = 0.0
                for j in range(l, n1 + 1):
                    ra += h[i * nn + j] * h[j * nn + n1 - 1]
                    sa += h[i * nn + j] * h[j * nn + n1]
                w = h[i * nn + i] - p
                if im[i] < 0.0:
                    z = w
                    r = ra
                    s = sa
                else:
                    l = i
                    if im[i] == 0.0: h[i * nn + n1 - 1], h[i * nn + n1] = _quotient(-ra, -sa, w, q)
                    else:
                        x = h[i * nn + i + 1]
                        y = h[(i + 1) * nn + i]
                        vr = (re[i] - p) * (re[i] - p) + im[i] * im[i] - q * q
                        vi = (re[i] - p) * 2.0 * q
                        if vr == 0.0 and vi == 0.0: vr = EPS * norm * (__builtin_fabs(w) + __builtin_fabs(q) + __builtin_fabs(x) + __builtin_fabs(y) + __builtin_fabs(z))
                        h[i * nn + n1 - 1], h[i * nn + n1] = _quotient(x * r - z * ra + q * sa, x * s - z * sa - q * ra, vr, vi)
                        if __builtin_fabs(x) > __builtin_fabs(z) + __builtin_fabs(q):
                            h[(i + 1) * nn + n1 - 1] = (-ra - w * h[i * nn + n1 - 1] + q * h[i * nn + n1]) / x
                            h[(i + 1) * nn + n1] = (-sa - w * h[i * nn + n1] - q * h[i * nn + n1 - 1]) / x
                        else: h[(i + 1) * nn + n1 - 1], h[(i + 1) * nn + n1] = _quotient(-r - y * h[i * nn + n1 - 1], -s - y * h[i * nn + n1], z, q)
                    t = max(__builtin_fabs(h[i * nn + n1 - 1]), __builtin_fabs(h[i * nn + n1]))
                    if EPS * t * t > 1.0:
                        for j in range(i, n1 + 1):
                            h[j * nn + n1 - 1] /= t
                            h[j * nn + n1] /= t
    for j in range(nn - 1, -1, -1):
        for i in range(nn):
            z = 0.0
            for k in range(j + 1): z += v[i * nn + k] * h[k * nn + j]
            v[i * nn + j] = z
    return _Eig(re, im, v)
def _eig(a) -> _Eig:
    x = _square(a)
    _all_finite(x._d, "Array must not contain infs or NaNs")
    n = x.shape[0]
    v = [0.0] * (n * n)
    unit = _tame(x._d)
    _hessenberg(x._d, v, n)
    r = _hqr2(x._d, v, n)
    _times(r.re, unit)
    _times(r.im, unit)
    return r
# Always complex numbers: whether they are real is only known at run time
def eigvals(a) -> ndarray[complex128, (int,)]:
    r = _eig(a)
    return fresh([complex128(r.re[i], r.im[i]) for i in range(len(r.re))], (len(r.re),))
def eig(a) -> (ndarray[complex128, (int,)], ndarray[complex128, (int, int)]):
    r = _eig(a)
    n = len(r.re)
    out = [complex128(0.0, 0.0)] * (n * n)
    j = 0
    while j < n:
        pair = r.im[j] > 0.0
        s = 0.0
        for i in range(n): s += r.v[i * n + j] * r.v[i * n + j] + (r.v[i * n + j + 1] * r.v[i * n + j + 1] if pair else 0.0)
        s = __builtin_sqrt(s)
        for i in range(n):
            if pair:
                out[i * n + j] = complex128(r.v[i * n + j] / s, r.v[i * n + j + 1] / s)
                out[i * n + j + 1] = complex128(r.v[i * n + j] / s, -r.v[i * n + j + 1] / s)
            else: out[i * n + j] = complex128(r.v[i * n + j] / s, 0.0)
        j += 2 if pair else 1
    return (fresh([complex128(r.re[i], r.im[i]) for i in range(n)], (n,)), fresh(out, (n, n)))

# ---------------------------------------------------------------- singular values

# One-sided Jacobi on the triangle R of a QR factorisation: accurate also for small singular values. The rows of t become the
# vectors times the singular values, the rows of w collect the rotations.
def _jacobi(t: list[float], n: int, w: list[float], m: int, vectors: bool):
    norms = [0.0] * m
    limit = EPS * __builtin_sqrt(float(n))
    for _ in range(60):
        turned = 0
        for i in range(m): norms[i] = dot_row(0.0, t, i * n, 1, t, i * n, 1, n)
        # one matrix product tells whether anything is left to do
        g = [0.0] * (m * m)
        add_product(1.0, g, 0, m, t, 0, n, 1, t, 0, 1, n, m, n, m)
        good = True
        for i in range(m):
            for j in range(i):
                if __builtin_fabs(g[i * m + j]) > limit * __builtin_sqrt(norms[i]) * __builtin_sqrt(norms[j]): good = False
        if good: return
        for i in range(m - 1):
            # the longest remaining row first: converges faster
            best = i
            for j in range(i + 1, m):
                if norms[j] > norms[best]: best = j
            if best != i:
                _swap(t, i * n, best * n, n)
                if vectors: _swap(w, i * m, best * m, m)
                norms[i], norms[best] = norms[best], norms[i]
            for j in range(i + 1, m):
                a = norms[i]
                b = norms[j]
                if b == 0.0: continue
                c = dot_row(0.0, t, i * n, 1, t, j * n, 1, n)
                if __builtin_fabs(c) <= limit * __builtin_sqrt(a) * __builtin_sqrt(b): continue
                turned += 1
                z = (b - a) / (2.0 * c)
                k = __builtin_copysign(1.0, z) / (__builtin_fabs(z) + __builtin_hypot(1.0, z))
                cs = 1.0 / __builtin_sqrt(1.0 + k * k)
                sn = cs * k
                _rotate(t, i * n, j * n, cs, sn, n)
                if vectors: _rotate(w, i * m, j * m, cs, sn, m)
                norms[i] = a - k * c
                norms[j] = max(b + k * c, 0.0)
        if turned == 0: return
    raise LinAlgError("SVD did not converge")
struct _SVD:
    u: _Matrix
    s: _Vector
    vt: _Matrix
# Rotations by the eigenvectors of R R' make the rows of R nearly orthogonal: then Jacobi needs one or two rounds instead of ten
def _prepared(r: _Matrix, m: int) -> (list[float], list[float]):
    top = 0.0
    for i in range(m):
        for j in range(m): top = max(top, __builtin_fabs(r._d[r._o + i * r._s[0] + j]))
    if m < 8 or not (top > 1e-100 and top < 1e100): return (r.copy()._d, eye(m)._d)
    v = _eigh(matmul(r, r.T), True)[1]
    # the largest eigenvalue first
    w = _wrap(v, m, m).T[::-1].copy()
    return (matmul(w, r)._d, w._d)
def _svd(a: _Matrix, full_matrices: bool, vectors: bool) -> _SVD:
    n, m = a.shape
    if n < m:
        r = _svd(a.T.copy(), full_matrices, vectors)
        return _SVD(r.vt.T.copy(), r.s, r.u.T.copy())
    x = a.copy()
    _all_finite(x._d, "SVD did not converge")
    unit = _tame(x._d)
    f = _factorise(x.T.copy()._d, n, m)
    r = _wrap(f.r, m, m)
    t, w = _prepared(r, m)
    _jacobi(t, m, w, m, vectors)
    # t = W R with W orthogonal and orthogonal rows: R = W' S V'
    s = [__builtin_sqrt(dot_row(0.0, t, i * m, 1, t, i * m, 1, m)) for i in range(m)]
    order = argsort_row(0.0, [-x for x in s], 0, 1, m)
    vt = [0.0] * (m * m)
    u = [0.0] * (m * m)
    for i in range(m):
        k = order[i]
        copy_row(u, i, m, w, k * m, 1, m)
        if s[k] > 0.0:
            for j in range(m): vt[i * m + j] = t[k * m + j] / s[k]
    if vectors: _complete(vt, m, [s[k] for k in order])
    _times(s, unit)
    if not vectors: return _SVD(r, _vector([s[k] for k in order]), r)
    w = n if full_matrices else m
    left = _wrap(_columns_of_q(f, w), w, n).T.copy()
    left[:, :m] = matmul(left[:, :m], _wrap(u, m, m))
    return _SVD(left, _vector([s[k] for k in order]), _wrap(vt, m, m))
# Rows that belong to a singular value 0 become unit vectors at right angles to the others
def _complete(v: list[float], m: int, s: list[float]):
    top = s[0] if s else 0.0
    for i in range(m):
        if s[i] > top * EPS * EPS and s[i] > 0.0: continue
        best = 0.0
        for k in range(m):
            row = [0.0] * m
            row[k] = 1.0
            for _ in range(2):
                for j in range(i):
                    c = dot_row(0.0, row, 0, 1, v, j * m, 1, m)
                    for e in range(m): row[e] = row[e] - c * v[j * m + e]
            size = __builtin_sqrt(dot_row(0.0, row, 0, 1, row, 0, 1, m))
            if size > best:
                best = size
                for e in range(m): v[i * m + e] = row[e] / size
            if best > 0.5: break
def _svd_f(a, full_matrices: bool = True) -> (_Matrix, _Vector, _Matrix):
    r = _svd(_matrix(a), full_matrices, True)
    return (r.u, r.s, r.vt)
def _svdvals_f(a) -> _Vector: return _svd(_matrix(a), False, False).s
def _pinv_f(a, rcond: float? = None) -> _Matrix:
    x = _matrix(a)
    r = _svd(x, False, True)
    top = r.s[0] if r.s.size else 0.0
    cut = (rcond ?? 1e-15) * top
    k = min(x.shape[0], x.shape[1])
    d = [1.0 / v if v > cut else 0.0 for v in r.s._d]
    return matmul(r.vt.T * _vector(d), r.u.T)
def matrix_rank(a, tol: float? = None) -> int:
    x = _matrix(a)
    s = svdvals(x)
    if s.size == 0: return 0
    cut = tol ?? s[0] * max(x.shape[0], x.shape[1]) * EPS
    return sum([1 for v in s._d if v > cut])
def _cond_f(x, p=None):
    if p is None:
        s = svdvals(x)
        return fdiv(s[0], s[-1])
    elif isinstance(p, str): return norm(x, p) * norm(inv(x), p)
    elif p == 2: return cond(x)
    elif p == -2: return 1.0 / cond(x)
    else: return norm(x, p) * norm(inv(x), p)
# The solution of least squares with the smallest norm; residuals, rank and singular values as in numpy
def lstsq(a, b, rcond: float? = None):
    x = _matrix(a)
    n, m = x.shape
    y = as_type(0.0, asarray(b))
    if y.shape[0] != n: raise LinAlgError("Incompatible dimensions")
    r = _svd(x, False, True)
    k = r.s.size
    cut = (rcond ?? EPS * max(n, m)) * (r.s[0] if k else 0.0)
    rank = sum([1 for v in r.s._d if v > cut])
    d = _vector([1.0 / v if v > cut else 0.0 for v in r.s._d])
    s = y.shape
    if isinstance(s, tuple[int]):
        z = matmul(r.vt.T, d * matmul(r.u.T, y))
        e = y - matmul(x, z)
        return (z, _vector([reduce(Sum(), e * e)]) if rank == m and n > m else _vector([]), rank, r.s)
    else:
        z = matmul(r.vt.T, d.reshape(k, 1) * matmul(r.u.T, y))
        e = y - matmul(x, z)
        return (z, reduce(Sum(), e * e, 0) if rank == m and n > m else _vector([]), rank, r.s)

# ---------------------------------------------------------------- norms and powers

def _norm_f(x, ord=None, axis=None, keepdims: Literal = False):
    a = asarray(x)
    z = zero_of(a._d)
    if isinstance(z, complex128): return norm(unary(Abs(), a), ord, axis, keepdims)
    else:
        v = as_type(0.0, a)
        s = v.shape
        if axis is None:
            if isinstance(s, tuple[int, int]):
                if ord is None: return _frobenius(v)
                else: return _matrix_norm(v, ord)
            else:
                if ord is None: return _frobenius(ravel(v))
                else: return _vector_norm(ravel(v), ord)
        elif ord is None: return unary(Sqrt(), reduce(Sum(), v * v, axis, keepdims))
        else: return _vector_norm(v, ord, axis, keepdims)
def _frobenius(v) -> float:
    d = packed(v)
    return __builtin_sqrt(dot_row(0.0, d._d, d._o, 1, d._d, d._o, 1, d.size))
def _vector_norm(v, ord, axis=None, keepdims: Literal = False):
    if isinstance(ord, str): raise ValueError(f"Invalid norm order '{ord}' for vectors")
    else:
        p = float(ord)
        a = unary(Abs(), v)
        if p == 1e999: return reduce(Max(), a, axis, keepdims)
        if p == -1e999: return reduce(Min(), a, axis, keepdims)
        if p == 0.0: return reduce(Sum(), as_type(0.0, binary(Ne(), a, 0.0)), axis, keepdims)
        if p == 1.0: return reduce(Sum(), a, axis, keepdims)
        if p == 2.0: return unary(Sqrt(), reduce(Sum(), a * a, axis, keepdims))
        return binary(Pow(), reduce(Sum(), binary(Pow(), a, p), axis, keepdims), 1.0 / p)
def _matrix_norm(v, ord) -> float:
    if isinstance(ord, str):
        if ord == "fro": return _frobenius(v)
        if ord == "nuc": return reduce(Sum(), svdvals(v))
        raise ValueError("Invalid norm order for matrices.")
    else:
        p = float(ord)
        a = unary(Abs(), v)
        if p == 1.0: return reduce(Max(), reduce(Sum(), a, 0))
        if p == -1.0: return reduce(Min(), reduce(Sum(), a, 0))
        if p == 1e999: return reduce(Max(), reduce(Sum(), a, 1))
        if p == -1e999: return reduce(Min(), reduce(Sum(), a, 1))
        if p == 2.0: return svdvals(v)[0]
        if p == -2.0: return svdvals(v)[-1]
        raise ValueError("Invalid norm order for matrices.")
def matrix_power(a, n: int):
    x = asarray(a)
    if x.shape[0] != x.shape[1]: raise LinAlgError("Last 2 dimensions of the array must be square")
    if n < 0: raise ValueError("matrix_power() with a negative exponent: use np.linalg.matrix_power(np.linalg.inv(a), -n)")
    r = as_type(zero_of(x._d), eye(x.shape[0]))
    b = x
    e = n
    while e:
        if e % 2: r = matmul(r, b)
        b = matmul(b, b) if e > 1 else b
        e //= 2
    return r
def multi_dot(arrays):
    r = arrays[0]
    for k in range(1, len(arrays)): r = matmul(r, arrays[k])
    return r

# ---------------------------------------------------------------- the names of the array API

# cross, diagonal, matmul, outer, tensordot, trace and vecdot come from the modules below
def matrix_transpose(x): return swapaxes(x, -1, -2)
def vector_norm(x, axis=None, keepdims: Literal = False, ord=None):
    a = as_type(0.0, unary(Abs(), asarray(x)))
    if axis is None: return hold(_vector_norm(ravel(a), 2 if ord is None else ord), a, None, keepdims)
    else: return _vector_norm(a, 2 if ord is None else ord, axis, keepdims)
def matrix_norm(x, keepdims: Literal = False, ord="fro"): return hold(_matrix_norm(as_type(0.0, asarray(x)), ord), x, None, keepdims)
# The b with tensordot(inv, a, ind) = the identity
def tensorsolve(a, b):
    x, y = asarray(a), asarray(b)
    n = y.size
    if x.size != n * n: raise LinAlgError("Input arrays must satisfy the requirement prod(a.shape[b.ndim:]) == prod(a.shape[:b.ndim])")
    r = solve(x.reshape((n, n)), ravel(y))
    return r.reshape(_after(x.shape, y.shape))
def _after(s, t):
    if isinstance(t, ((),)): return s
    else: return _after(s[1:], t[1:])

# ---------------------------------------------------------------- the functions for programs: they calculate with floats, matrices of f32 give f32, and four of them take complex matrices

# The result r for a matrix with elements of the type of z
def _alike(z, r):
    if isinstance(z, f32):
        if isinstance(r, tuple): return _alike_all(z, r)
        elif isinstance(r, float): return cast(z, r)
        elif isinstance(r, ndarray): return as_type(z, r)
        else: return r
    else: return r
def _alike_all(z, r):
    if isinstance(r, ((),)): return ()
    else: return (_alike(z, r[0]),) + _alike_all(z, r[1:])
struct _ComplexLU:
    d: list[complex128]
    x: list[complex128]
    sign: float
    singular: bool
# Gaussian elimination with pivots for complex numbers: a is n x n, b has m columns
def _complex_lu(a, n: int, b: list[complex128], m: int) -> _ComplexLU:
    d = flat_cast(complex128(0.0, 0.0), a)
    x = b[:]
    sign = 1.0
    for k in range(n):
        p = k
        for i in range(k + 1, n):
            u, v = d[i * n + k], d[p * n + k]
            if __builtin_fabs(u.real) + __builtin_fabs(u.imag) > __builtin_fabs(v.real) + __builtin_fabs(v.imag): p = i
        if d[p * n + k] == 0.0: return _ComplexLU(d, x, 0.0, True)
        if p != k:
            sign = -sign
            for j in range(n): d[k * n + j], d[p * n + j] = d[p * n + j], d[k * n + j]
            for j in range(m): x[k * m + j], x[p * m + j] = x[p * m + j], x[k * m + j]
        for i in range(k + 1, n):
            f = d[i * n + k] / d[k * n + k]
            for j in range(k + 1, n): d[i * n + j] = d[i * n + j] - f * d[k * n + j]
            for j in range(m): x[i * m + j] = x[i * m + j] - f * x[k * m + j]
    for k in range(n - 1, -1, -1):
        for j in range(m):
            v = x[k * m + j]
            for i in range(k + 1, n): v = v - d[k * n + i] * x[i * m + j]
            x[k * m + j] = v / d[k * n + k]
    return _ComplexLU(d, x, sign, False)
def _complex_size(a) -> int:
    s = ints(a.shape)
    if len(s) != 2: raise LinAlgError(f"{len(s)}-dimensional array given. Array must be at least two-dimensional")
    if s[0] != s[1]: raise LinAlgError("Last 2 dimensions of the array must be square")
    return s[0]
def _inv_complex(a):
    n = _complex_size(a)
    r = _complex_lu(a, n, flat_cast(complex128(0.0, 0.0), eye(n)), n)
    if r.singular: raise LinAlgError("Singular matrix")
    return ndarray(r.x, 0, a.shape, steps(a.shape))
def _solve_complex(a, b):
    n = _complex_size(a)
    s = b.shape
    if s[0] != n: raise ValueError(f"solve{1 if len(s) == 1 else ''}: Input operand 1 has a mismatch in its core dimension 0, with gufunc signature {'(m,m),(m)->(m)' if len(s) == 1 else '(m,m),(m,n)->(m,n)'} (size {s[0]} is different from {n})")
    r = _complex_lu(a, n, flat_cast(complex128(0.0, 0.0), b), count(s[1:]))
    if r.singular: raise LinAlgError("Singular matrix")
    return ndarray(r.x, 0, s, steps(s))
def _det_complex(a) -> complex128:
    n = _complex_size(a)
    f = _complex_lu(a, n, [], 0)
    if f.singular: return complex128(0.0, 0.0)
    r = complex128(f.sign, 0.0)
    for i in range(n): r = r * f.d[i * n + i]
    return r
def _slogdet_complex(a) -> (complex128, float):
    n = _complex_size(a)
    f = _complex_lu(a, n, [], 0)
    if f.singular: return (complex128(0.0, 0.0), -1e999)
    sign = complex128(f.sign, 0.0)
    r = 0.0
    for i in range(n):
        v = f.d[i * n + i]
        size = abs(v)
        sign = sign * complex128(v.real / size, v.imag / size)
        r += __builtin_log(size)
    return (sign, r)
def solve(a, b):
    x, y = asarray(a), asarray(b)
    z, w = zero_of(x._d), zero_of(y._d)
    if isinstance(z, complex128) or isinstance(w, complex128): return _solve_complex(x, y)
    else: return _alike(common(z, w), _solve_f(x, y))
def inv(a):
    x = asarray(a)
    z = zero_of(x._d)
    if isinstance(z, complex128): return _inv_complex(x)
    else: return _alike(z, _inv_f(x))
def det(a):
    x = asarray(a)
    z = zero_of(x._d)
    if isinstance(z, complex128): return _det_complex(x)
    else: return _alike(z, _det_f(x))
def slogdet(a):
    x = asarray(a)
    z = zero_of(x._d)
    if isinstance(z, complex128): return _slogdet_complex(x)
    else: return _alike(z, _slogdet_f(x))
def cholesky(a):
    m = asarray(a)
    return _alike(zero_of(m._d), _cholesky_f(m))
def qr(a, mode: str = "reduced"):
    m = asarray(a)
    return _alike(zero_of(m._d), _qr_f(m, mode))
def eigh(a):
    m = asarray(a)
    return _alike(zero_of(m._d), _eigh_f(m))
def eigvalsh(a):
    m = asarray(a)
    return _alike(zero_of(m._d), _eigvalsh_f(m))
def svd(a, full_matrices: bool = True):
    m = asarray(a)
    return _alike(zero_of(m._d), _svd_f(m, full_matrices))
def svdvals(a):
    m = asarray(a)
    return _alike(zero_of(m._d), _svdvals_f(m))
def pinv(a, rcond: float? = None):
    m = asarray(a)
    return _alike(zero_of(m._d), _pinv_f(m, rcond))
def norm(x, ord=None, axis=None, keepdims: Literal = False):
    m = asarray(x)
    return _alike(zero_of(m._d), _norm_f(m, ord, axis, keepdims))
def cond(x, p=None):
    m = asarray(x)
    return _alike(zero_of(m._d), _cond_f(m, p))
