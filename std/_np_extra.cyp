# Less common functions of numpy.cyp: padding, index helpers, roots of polynomials, windows, limits of the element types.

from _np_core import *
from _np_kernel import *
from _np_more import diff, stack, convolve, concatenate, histogram, real_only, quantile, hstack, vstack, plain_result, polyval, polyder, polyadd, polysub, polymul, atleast_1d, split, nan_to_num
from _np_linalg import eigvals

extern "math.h" def __builtin_trunc(x: float) -> float
extern "math.h" def __builtin_floor(x: float) -> float
extern "math.h" def __builtin_cos(x: float) -> float
extern "math.h" def __builtin_rint(x: float) -> float
extern "math.h" def __builtin_sqrt(x: float) -> float
extern "math.h" def __builtin_ldexp(x: float, n: i32) -> float
extern "math.h" def __builtin_logb(x: float) -> float

# ---------------------------------------------------------------- limits of the element types

struct Limits[T]:
    dtype: str
    bits: int
    eps: T
    max: T
    min: T
    tiny: T
    smallest_normal: T
    smallest_subnormal: T
    precision: int
    resolution: T
# np.finfo(float).eps
def finfo(dtype: Literal = float):
    z = zero_by(dtype)
    if isinstance(z, f32): return Limits("float32", 32, f32(1.1920928955078125e-07), f32(3.4028234663852886e+38), f32(-3.4028234663852886e+38), f32(1.1754943508222875e-38), f32(1.1754943508222875e-38), f32(1.401298464324817e-45), 6, f32(1e-06))
    else: return Limits("float64", 64, 2.220446049250313e-16, 1.7976931348623157e+308, -1.7976931348623157e+308, 2.2250738585072014e-308, 2.2250738585072014e-308, 5e-324, 15, 1e-15)
struct IntLimits[T]:
    dtype: str
    bits: int
    min: T
    max: T
# np.iinfo(np.uint8).max; for np.uint64 the numbers are u64
def iinfo(type: Literal = int):
    z = zero_by(type)
    bits = item_size(z) * 8
    if isinstance(z, u64): return IntLimits("uint64", 64, z, z -% cast(z, 1))
    elif isinstance(z, (u8, u16, u32)): return IntLimits(dtype_name(z), bits, 0, (1 << bits) - 1)
    elif isinstance(z, (int, i8, i16, i32)):
        most = 9223372036854775807 >> 64 - bits
        return IntLimits(dtype_name(z), bits, -most - 1, most)
    else: raise ValueError(f"Invalid integer data type {dtype_name(z)!r}.")

# ---------------------------------------------------------------- elements

def modf(x):
    # the fraction and the whole part
    a = floats(asarray(x))
    whole = asarray(unary(Trunc(), a))
    return (where(unary(IsInf(), a), 0.0, a - whole), whole + 0.0)
def heaviside(x, middle): return binary(Heaviside(), x, middle)
def isreal(x):
    a = asarray(x)
    z = zero_of(a._d)
    if isinstance(z, complex128): return imag(a) == 0
    else: return full(a.shape, True)
def unwrap(p, discont: float = 3.141592653589793, period: float = 6.283185307179586):
    # jumps of more than half a period between neighbours are taken out
    out = flat_copy(as_type(0.0, line_only(asarray(p))))
    shift = 0.0
    for i in range(1, len(out)):
        last = out[i - 1] - shift
        d = out[i] - last
        r = d + period / 2.0
        m = r - __builtin_floor(r / period) * period - period / 2.0
        if m == -period / 2.0 and d > 0.0: m = period / 2.0
        if abs(d) >= discont: shift += m - d
        out[i] = out[i] + shift
    return fresh(out, (len(out),))

# ---------------------------------------------------------------- padding

def _width(w, axis: int) -> (int, int):
    if isinstance(w, int): return (w, w)
    elif isinstance(w, tuple[int, int]): return w
    elif isinstance(w, tuple[tuple[int, int]]): return w[0]
    else:
        k = 0
        for v in w:
            if k == axis: return _width(v, 0)
            k += 1
        raise ValueError("operands could not be broadcast together with remapped shapes [original->remapped]: the widths need one pair per axis")
# Where element i of a row of n elements comes from when i is outside
def _source(i: int, n: int, mode: str) -> int:
    if mode == "edge": return min(max(i, 0), n - 1)
    if mode == "wrap": return i % n
    if mode == "symmetric":
        k = i % (2 * n)
        return k if k < n else 2 * n - 1 - k
    if n == 1: return 0
    k = i % (2 * n - 2)
    return k if k < n else 2 * n - 2 - k
def pad(array, pad_width, mode: str = "constant", constant_values=0, end_values=0, stat_length: int? = None):
    x = asarray(array)
    if mode in ["maximum", "minimum", "mean", "median", "linear_ramp"]: return _pad_by_rule(x, pad_width, mode, end_values)
    if mode == "empty": mode = "constant"
    if not (mode in ["constant", "edge", "reflect", "symmetric", "wrap"]): raise ValueError(f"mode '{mode}' is not supported")
    for k in range(x.ndim):
        before, after = _width(pad_width, k)
        if before < 0 or after < 0: raise ValueError("index can't contain negative values")
        n = pick(x.shape, k)
        if mode == "constant":
            shape = put(x.shape, k, before + n + after)
            out = full(shape, cast(zero_of(x._d), _constant(constant_values, k, 0)))
            if before + after > 0 and _constant(constant_values, k, 1) != _constant(constant_values, k, 0):
                for p in places(put(shape, k, after), out._s, (before + n) * pick(out._s, k)): out._d[p] = cast(zero_of(x._d), _constant(constant_values, k, 1))
            copy_all(zero_of(x._d), out._d, before * pick(out._s, k), out._s, x._d, x._o, x._s, x.shape)
            x = out
        else:
            if n == 0 and before + after > 0: raise ValueError(f"can't extend empty axis {k} using modes other than 'constant' or 'empty'")
            x = take(x, [_source(i, n, mode) for i in range(-before, n + after)], k)
    return x

# The value for an axis and a side: one number, a pair, or a pair for every axis
def _constant(v, axis: int, side: int):
    if isinstance(v, (int, float, bool)): return v
    elif isinstance(v, (tuple[int, int], tuple[float, float])): return v[0] if side == 0 else v[1]
    else:
        k = 0
        for p in v:
            if k == axis or len(v) == 1: return _constant(p, 0, side)
            k += 1
        raise ValueError("operands could not be broadcast together: constant_values needs one pair per axis")
def _pad_by_rule(x, w, mode: str, end_values):
    for k in range(x.ndim):
        before, after = _width(w, k)
        n = pick(x.shape, k)
        y = pad_zeros(x, k, before, after)
        z = zero_of(x._d)
        d = pick(y._s, k)
        for p in places(put(y.shape, k, 1), y._s, 0):
            row = [float(cast(0.0, y._d[p + (before + i) * d])) for i in range(n)]
            lo, hi = row[0], row[n - 1]
            if mode == "maximum": lo = hi = max(row)
            elif mode == "minimum": lo = hi = min(row)
            elif mode == "mean": lo = hi = sum(row) / n
            elif mode == "median": lo = hi = (sorted(row)[(n - 1) // 2] + sorted(row)[n // 2]) / 2.0
            ramp = mode == "linear_ramp"
            for i in range(before): y._d[p + i * d] = _rounded(z, end_values + (lo - end_values) * i / before if ramp else lo, ramp)
            for i in range(after): y._d[p + (before + n + i) * d] = _rounded(z, hi + (end_values - hi) * (i + 1) / after if ramp else hi, ramp)
        x = y
    return x
def _rounded(z, v: float, down: bool):
    if isinstance(z, (float, f32, complex128)): return cast(z, v)
    else: return cast(z, __builtin_floor(v) if down else __builtin_rint(v))
def pad_zeros(x, k: int, before: int, after: int):
    shape = put(x.shape, k, before + pick(x.shape, k) + after)
    out = full(shape, zero_of(x._d))
    copy_all(zero_of(x._d), out._d, before * pick(out._s, k), out._s, x._d, x._o, x._s, x.shape)
    return out

# ---------------------------------------------------------------- index helpers

def tril_indices(n: int, k: int = 0, m: int? = None) -> (ndarray[int, (int,)], ndarray[int, (int,)]):
    at = [(i, j) for i in range(n) for j in range(max(min(i + k + 1, m ?? n), 0))]
    return (fresh([p[0] for p in at], (len(at),)), fresh([p[1] for p in at], (len(at),)))
def triu_indices(n: int, k: int = 0, m: int? = None) -> (ndarray[int, (int,)], ndarray[int, (int,)]):
    at = [(i, j) for i in range(n) for j in range(max(i + k, 0), m ?? n)]
    return (fresh([p[0] for p in at], (len(at),)), fresh([p[1] for p in at], (len(at),)))
def diag_indices(n: int) -> (ndarray[int, (int,)], ndarray[int, (int,)]): return (arange(n), arange(n))
def indices(dimensions):
    s = dims(dimensions)
    t = steps(s)
    n = count(s)
    out = [0] * (n * len(s))
    k = 0
    for d, w in zip(ints(s), ints(t)):
        for i in range(n): out[k + i] = i // w % d
        k += n
    return fresh(out, (len(s),) + s)
def _along(a, index, axis: int) -> list[int]:
    # the places in a (stored without gaps) that take_along_axis reads
    k = axis_of(axis, a.ndim)
    for d in range(a.ndim):
        if d != k and pick(a.shape, d) != pick(index.shape, d): raise IndexError(f"shape mismatch: indexing arrays could not be broadcast together with shapes {shape_text(a.shape)} {shape_text(index.shape)} ")
    n = pick(a.shape, k)
    start = places(index.shape, put(steps(a.shape), k, 0), 0)
    step = pick(steps(a.shape), k)
    return [p + place(i, n, k) * step for p, i in zip(start, flat_copy(index))]
def take_along_axis(arr, indices, axis: int):
    x = packed(asarray(arr))
    index = asarray(indices)
    return fresh([x._d[x._o + p] for p in _along(x, index, axis)], index.shape)
def put_along_axis(arr, indices, values, axis: int):
    index = asarray(indices)
    v = flat_copy(broadcast_to(as_type(zero_of(arr._d), asarray(values)), index.shape))
    y = arr.copy()
    for p, w in zip(_along(y, index, axis), v): y._d[p] = w
    arr[:] = y
def putmask(a, mask, values):
    # values are repeated when there are fewer of them than elements in a
    v = flat_copy(as_type(zero_of(a._d), asarray(values)))
    if not v: return
    for i, (p, m) in enumerate(zip(places(a.shape, a._s, a._o), flat_copy(asarray(mask)))):
        if m: a._d[p] = v[i % len(v)]
def copyto(dst, src): assign(dst._d, dst._o, dst.shape, dst._s, src)
def lexsort(keys):
    # the last key counts most
    xs = [asarray(k) for k in keys]
    order = list(range(xs[0].size))
    for x in xs:
        v = flat_copy(x)
        order.sort(key=lambda i: v[i])
    return fresh(order, (len(order),))
def trim_zeros(filt, trim: str = "fb"):
    x = line_only(asarray(filt))
    lo, hi = 0, x.size
    if "f" in trim.lower():
        while lo < hi and x[lo] == 0: lo += 1
    if "b" in trim.lower():
        while hi > lo and x[hi - 1] == 0: hi -= 1
    return x[lo:hi]

# ---------------------------------------------------------------- polynomials and windows

def roots(p) -> ndarray[complex128, (int,)]:
    # always complex numbers; the order may differ from numpy's
    c = as_type(0.0, line_only(asarray(p)))
    x = trim_zeros(c)
    zeros_at_end = trim_zeros(c, "f").size - x.size
    n = x.size - 1
    out: list[complex128] = []
    if n > 0:
        m = zeros((n, n))
        for i in range(n): m[0, i] = -x[i + 1] / x[0]
        for i in range(1, n): m[i, i - 1] = 1.0
        out = flat_copy(eigvals(m))
    for _ in range(zeros_at_end if x.size > 0 else 0): out.append(complex128(0.0, 0.0))
    return fresh(out, (len(out),))
def poly(seq_of_zeros):
    # the coefficients of the polynomial with these zeros
    x = floats(line_only(asarray(seq_of_zeros)))
    r = as_type(zero_of(x._d), ones(1))
    for v in flat_copy(x): r = convolve(r, fresh([one_like(v), -v], (2,)))
    return r
def polydiv(u, v) -> (ndarray[float, (int,)], ndarray[float, (int,)]):
    a = flat_copy(as_type(0.0, line_only(asarray(u))))
    b = flat_copy(as_type(0.0, line_only(asarray(v))))
    n, m = len(a) - 1, len(b) - 1
    q = [0.0] * max(n - m + 1, 1)
    for k in range(n - m + 1):
        d = b[0]
        q[k] = fdiv(1.0, d) * a[k]
        for j in range(m + 1): a[k + j] -= q[k] * b[j]
    # without leading zeros, as numpy
    at = 0
    while at < len(a) - 1 and abs(a[at]) <= 1e-08: at += 1
    return (fresh(q, (len(q),)), fresh(a[at:], (len(a) - at,)))
def blackman(M: int) -> ndarray[float, (int,)]:
    if M == 1: return ones(1)
    return fresh([0.42 + 0.5 * __builtin_cos(3.141592653589793 * k / (M - 1)) + 0.08 * __builtin_cos(2.0 * 3.141592653589793 * k / (M - 1)) for k in range(1 - M, M, 2)], (max(M, 0),))
def bartlett(M: int) -> ndarray[float, (int,)]:
    if M == 1: return ones(1)
    return fresh([1.0 + k / (M - 1) if k <= 0 else 1.0 - k / (M - 1) for k in range(1 - M, M, 2)], (max(M, 0),))
def histogram2d(x, y, bins=10, range=None, density: bool = False, weights=None):
    # counts, edges of x and edges of y; `bins` is a number, a pair of numbers or a pair of lists of edges
    a, b = as_type(0.0, line_only(asarray(x))), as_type(0.0, line_only(asarray(y)))
    if a.size != b.size: raise ValueError("x and y must have the same length.")
    w = ones(a.size) if weights is None else as_type(0.0, ravel(asarray(weights)))
    if isinstance(bins, int): return _histogram2d(a, b, bins, bins, w, density, range)
    else: return _histogram2d(a, b, bins[0], bins[1], w, density, range)
def _histogram2d(a, b, nx, ny, w, density: bool, range=None):
    if range is None:
        ex = histogram(a, nx)[1]
        ey = histogram(b, ny)[1]
        return (_counts2d(a, b, ex, ey, w, density), ex, ey)
    else:
        ex = histogram(a, nx, range[0])[1]
        ey = histogram(b, ny, range[1])[1]
        return (_counts2d(a, b, ex, ey, w, density), ex, ey)
def _counts2d(a, b, ex, ey, w, density: bool) -> ndarray[float, (int, int)]:
    n, m = ex.size - 1, ey.size - 1
    out = zeros((n, m))
    i, j = searchsorted(ex, a, "right"), searchsorted(ey, b, "right")
    for k in range(a.size):
        p = i[k] - 1 if a[k] != ex[n] else n - 1
        q = j[k] - 1 if b[k] != ey[m] else m - 1
        if p >= 0 and p < n and q >= 0 and q < m: out[p, q] += w[k]
    if density:
        total = reduce_all(Sum(), out)
        for i in range(n):
            for j in range(m): out[i, j] /= (ex[i + 1] - ex[i]) * (ey[j + 1] - ey[j]) * total
    return out
def kaiser(M: int, beta: float) -> ndarray[float, (int,)]:
    if M < 1: return zeros(0)
    if M == 1: return ones(1)
    a = (M - 1) / 2.0
    return fresh([_i0(beta * __builtin_sqrt(1.0 - ((k - a) / a) ** 2)) / _i0(beta) for k in range(M)], (M,))
def i0(x):
    # the modified Bessel function of the first kind, order 0
    if isinstance(x, (int, float)): return _i0(float(x))
    else:
        a = as_type(0.0, asarray(x))
        return fresh([_i0(v) for v in flat_copy(a)], a.shape)
def _i0(x: float) -> float:
    s, t, k = 1.0, 1.0, 1
    q = x * x / 4.0
    while True:
        t *= q / (k * k)
        s += t
        if t < s * 1e-17: return s
        k += 1

# ---------------------------------------------------------------- joining, splitting and placing

def atleast_3d(a):
    x = asarray(a)
    s = x.shape
    if isinstance(s, ((),)): return x.reshape((1, 1, 1))
    elif isinstance(s, tuple[int]): return x.reshape((1, s[0], 1))
    elif isinstance(s, tuple[int, int]): return expand_dims(x, 2)
    else: return x
def dsplit(ary, indices_or_sections): return split(ary, indices_or_sections, 2)
def unstack(x, axis: int = 0):
    a = asarray(x)
    k = axis_of(axis, a.ndim)
    return [ndarray(a._d, a._o + i * pick(a._s, k), drop(a.shape, k), drop(a._s, k)) for i in range(pick(a.shape, k))]
def rollaxis(a, axis: int, start: int = 0):
    x = asarray(a)
    k = axis_of(axis, x.ndim)
    to = start + x.ndim if start < 0 else start
    order = [i for i in range(x.ndim) if i != k]
    order.insert(to - 1 if to > k else to, k)
    return transpose(x, order)
# np.block([[a, b], [c, d]]): rows of blocks below each other
def block(arrays: Items):
    if not isinstance(arrays, tuple): return asarray(arrays)
    elif isinstance(arrays[0], tuple): return vstack(_block_rows(arrays))
    else: return hstack(arrays)
def _block_rows(rows):
    if isinstance(rows, ((),)): return ()
    else: return (hstack(rows[0]),) + _block_rows(rows[1:])
def diagflat(v, k: int = 0):
    x = ravel(asarray(v))
    n = x.size + abs(k)
    out = zeros((n, n), x.dtype)
    for i in range(x.size): out[i + max(-k, 0), i + max(k, 0)] = x[i]
    return out
def resize(a, new_shape: Items):
    # repeats the elements when there are not enough
    x = flat_copy(asarray(a))
    s = dims(new_shape)
    n = count(s)
    if not x: return zeros(s, asarray(a).dtype)
    return fresh([x[i % len(x)] for i in range(n)], s)
def put_values(a, ind, v, mode: str = "raise"):
    at = places(a.shape, a._s, a._o)
    x = flat_copy(as_type(zero_of(a._d), asarray(v)))
    n = len(at)
    for k, i0 in enumerate(flat_copy(as_type(0, asarray(ind)))):
        i = i0 % n if mode == "wrap" else min(max(i0, 0), n - 1) if mode == "clip" else i0 + n if i0 < 0 else i0
        if i < 0 or i >= n: raise IndexError(f"index {i0} is out of bounds for axis 0 with size {n}")
        if x: a._d[at[i]] = x[k % len(x)]
def place_values(arr, mask, vals):
    v = flat_copy(as_type(zero_of(arr._d), asarray(vals)))
    k = 0
    for p, m in zip(places(arr.shape, arr._s, arr._o), flat_copy(as_type(False, asarray(mask)))):
        if m:
            if not v: raise ValueError("Cannot insert from an empty array!")
            arr._d[p] = v[k % len(v)]
            k += 1
def choose(a, choices, mode: str = "raise"):
    # element i of the result comes from choices[a[i]]
    x = as_type(0, asarray(a))
    c = asarray(choices)
    n = c.shape[0]
    rows = [asarray(broadcast_to(asarray(c[i]), x.shape)).copy() for i in range(n)]
    index = flat_copy(x)
    out = new(len(index), zero_of(c._d))
    for i, k0 in enumerate(index):
        k = k0 % n if mode == "wrap" else min(max(k0, 0), n - 1) if mode == "clip" else k0
        if k < 0 or k >= n: raise ValueError("invalid entry in choice array")
        out[i] = rows[k]._d[i]
    return fresh(out, x.shape)
# funclist[i] says what becomes of the elements where condlist[i] holds: a number or a function of an array
def piecewise(x, condlist, funclist: Items):
    a = asarray(x)
    out = zeros(a.shape, a.dtype)
    left = full(a.shape, True)
    _pieces(a, out, left, condlist, funclist, 0)
    return out
def _pieces(a, out, left, conds, funcs, k: int):
    if isinstance(funcs, ((),)): return
    else:
        m = as_type(False, asarray(conds[k])) if k < len(conds) else left
        for i, v in enumerate(flat_copy(m)):
            if v and k < len(conds): left._d[i] = False
        if any_(m): out[m] = _piece(funcs[0], a[m])
        _pieces(a, out, left, conds, funcs[1:], k + 1)
def _piece(f, part):
    if callable(f): return f(part)
    else: return f
def diag_indices_from(arr) -> (ndarray[int, (int,)], ndarray[int, (int,)]): return diag_indices(arr.shape[0])
def tril_indices_from(arr, k: int = 0) -> (ndarray[int, (int,)], ndarray[int, (int,)]): return tril_indices(arr.shape[0], k, arr.shape[1])
def triu_indices_from(arr, k: int = 0) -> (ndarray[int, (int,)], ndarray[int, (int,)]): return triu_indices(arr.shape[0], k, arr.shape[1])

# np.r_[1:4, 0, [7, 8]] and np.c_[a, b]
struct RowJoiner:
    def __getitem__(self, k):
        if isinstance(k, tuple): return concatenate(_row_parts(k), 0)
        else: return _row_part(k)
    def __len__(self) -> int: return 0
def _row_parts(k):
    if isinstance(k, ((),)): return ()
    else: return (_row_part(k[0]),) + _row_parts(k[1:])
def _row_part(k):
    if isinstance(k, (slice, float_slice)): return ranged(k)
    else: return atleast_1d(k)
struct ColumnJoiner:
    def __getitem__(self, k):
        if isinstance(k, tuple): return concatenate(_column_parts(k), 1)
        else: return _column_part(k)
    def __len__(self) -> int: return 0
def _column_parts(k):
    if isinstance(k, ((),)): return ()
    else: return (_column_part(k[0]),) + _column_parts(k[1:])
def _column_part(k):
    a = _row_part(k)
    if isinstance(a.shape, tuple[int]): return expand_dims(a, 1)
    else: return a
def ranged(k):
    if k.stop is None: raise ValueError("the end of the range is missing")
    else: return arange(k.start ?? _none_of(k.stop!), k.stop!, k.step ?? _one_of(k.stop!))
def _none_of(x):
    if isinstance(x, float): return 0.0
    else: return 0
def _one_of(x):
    if isinstance(x, float): return 1.0
    else: return 1
# np.mgrid[0:3, 0:4] and np.ogrid
struct Mgrid:
    def __getitem__(self, k):
        if isinstance(k, tuple):
            xs = _ranges(k)
            s = _lengths(xs)
            return stack(_filled(xs, s, 0), 0)
        else: return ranged(k)
struct Ogrid:
    def __getitem__(self, k):
        if isinstance(k, tuple):
            xs = _ranges(k)
            return _opened(xs, _lengths(xs), 0)
        else: return ranged(k)
def _ranges(k):
    if isinstance(k, ((),)): return ()
    else: return (ranged(k[0]),) + _ranges(k[1:])
def _lengths(xs):
    if isinstance(xs, ((),)): return ()
    else: return (xs[0].size,) + _lengths(xs[1:])
def _one_axis(x, s, k: int): return x.reshape(_only_at(s, k, x.size))
def _only_at(s, k: int, n: int):
    if isinstance(s, ((),)): return ()
    else: return (n if k == 0 else 1,) + _only_at(s[1:], k - 1, n)
def _filled(xs, s, k: int):
    if isinstance(xs, ((),)): return ()
    else: return (broadcast_to(_one_axis(xs[0], s, k), s).copy(),) + _filled(xs[1:], s, k + 1)
def _opened(xs, s, k: int):
    if isinstance(xs, ((),)): return ()
    else: return (_one_axis(xs[0], s, k),) + _opened(xs[1:], s, k + 1)
struct IndexMaker:
    # np.s_[1:3, ::2]: the index itself
    def __getitem__(self, k): return k

# ---------------------------------------------------------------- more functions of elements

# (always with float64 or complex128, also for float32)
def float_power(a, b):
    x, y = asarray(a), asarray(b)
    z = common(zero_of(x._d), zero_of(y._d))
    if isinstance(z, complex128): return binary(Pow(), x, y)
    else: return binary(Pow(), as_type(0.0, x), as_type(0.0, y))
# f(x, y) for floats, element by element
def _pairs(a, b, f):
    if isinstance(a, (int, float)) and isinstance(b, (int, float)): return f(float(a), float(b))
    else:
        x, y = as_type(0.0, asarray(a)), as_type(0.0, asarray(b))
        s = broadcast(x.shape, y.shape)
        u, v = flat_copy(broadcast_to(x, s)), flat_copy(broadcast_to(y, s))
        return fresh([f(u[i], v[i]) for i in range(len(u))], s)
def nextafter(a, b): return binary(Nextafter(), a, b)
def spacing(a): return unary(Spacing(), a)
def ldexp(a, b): return _pairs(a, b, lambda x, n: __builtin_ldexp(x, i32(int(n))))
def frexp(x):
    # mantissas from 0.5 to 1 and exponents: x = m * 2 ** e
    a = as_type(0.0, asarray(x))
    v = flat_copy(a)
    e = [int(__builtin_logb(t)) + 1 if t != 0.0 and t - t == 0.0 else 0 for t in v]
    m = [__builtin_ldexp(t, i32(-e[i])) for i, t in enumerate(v)]
    return (plain_result(fresh(m, a.shape)), plain_result(fresh([i32(k) for k in e], a.shape)))
def bitwise_count(a):
    x = asarray(a)
    return plain_result(fresh([u8(int(abs(int(v))).bit_count()) for v in flat_copy(x)], x.shape))
def packbits(a, bitorder: str = "big") -> ndarray[u8, (int,)]:
    v = flat_copy(as_type(False, asarray(a)))
    out = [u8(0)] * ((len(v) + 7) // 8)
    for i, b in enumerate(v):
        if b: out[i // 8] |= u8(1 << (7 - i % 8 if bitorder == "big" else i % 8))
    return fresh(out, (len(out),))
def unpackbits(a, count: int? = None, bitorder: str = "big") -> ndarray[u8, (int,)]:
    v = flat_copy(as_type(u8(0), asarray(a)))
    out = [u8(int(b) >> (7 - k if bitorder == "big" else k) & 1) for b in v for k in range(8)]
    n = count ?? len(out)
    if n < 0: n += len(out)
    out = out[:n] + [u8(0)] * max(n - len(out), 0)
    return fresh(out, (len(out),))
def binary_repr(num: int, width: int? = None) -> str:
    w = width ?? 0
    if num >= 0: return f"{num:b}".zfill(w)
    if width is None: return "-" + f"{-num:b}"
    s = f"{(1 << w) + num:b}"
    return s.rjust(w, "1")
def base_repr(number: int, base: int = 2, padding: int = 0) -> str:
    if base > 36: raise ValueError("Bases greater than 36 not handled in base_repr.")
    if base < 2: raise ValueError("Bases less than 2 not handled in base_repr.")
    n = abs(number)
    s = ""
    while n:
        s = "0123456789ABCDEFGHIJKLMNOPQRSTUVWXYZ"[n % base] + s
        n //= base
    s = "0" * padding + s if s else "0" * max(padding, 1)
    return "-" + s if number < 0 else s
def sort_complex(a) -> ndarray[complex128, (int,)]: return sort(as_type(complex128(0.0, 0.0), asarray(a)))
def real_if_close(a, tol: float = 100): return asarray(a)
def array_equiv(a1, a2) -> bool:
    x, y = asarray(a1), asarray(a2)
    try: s = broadcast(x.shape, y.shape)
    except ValueError: return False
    return reduce_all(LogicalAnd(), asarray(binary(Eq(), broadcast_to(x, s), broadcast_to(y, s))))
def iscomplexobj(x) -> bool:
    z = zero_of(asarray(x)._d)
    if isinstance(z, complex128): return True
    else: return False
def isrealobj(x) -> bool: return not iscomplexobj(x)
def iterable(y) -> bool:
    if isinstance(y, ndarray): return len(y.shape) > 0
    elif isinstance(y, (list, tuple, str, dict, set)): return True
    else: return False

# ---------------------------------------------------------------- types of elements

# np.integer, np.floating and the other groups for issubdtype()
struct Abstract:
    name: str
    kinds: str
def issubdtype(arg1, arg2) -> bool:
    k = _kind_of(arg1)
    if isinstance(arg2, Abstract): return k[0] in arg2.kinds
    else: return k == _kind_of(arg2)
def _kind_of(t) -> str:
    if isinstance(t, DType): return t.name
    elif isinstance(t, str): return DType(_by_name(t)).name if t in ["float64"] else t
    else: return dtype_name(t(0))
def _by_name(t: str) -> float: return 0.0
def result_type(a, b): return DType(common(_zero_for(a), _zero_for(b)))
def promote_types(a, b): return result_type(a, b)
def _zero_for(x):
    if isinstance(x, ndarray): return zero_of(x._d)
    elif isinstance(x, DType): return x._z
    elif isinstance(x, (int, float, bool)): return x
    else: return x(0)
def can_cast(from_, to, casting: str = "safe") -> bool:
    a, b = _zero_for(from_), _zero_for(to)
    if casting == "unsafe": return True
    if casting == "no" or casting == "equiv": return dtype_name(a) == dtype_name(b)
    if casting == "same_kind": return "buifc".find(dtype_name(a)[0]) <= "buifc".find(dtype_name(b)[0])
    return dtype_name(common(a, b)) == dtype_name(b)

# ---------------------------------------------------------------- options

# with np.errstate(divide="ignore"): there are no warnings in Cypra, so this does nothing
class errstate:
    def __init__(self, divide: str = "", over: str = "", under: str = "", invalid: str = "", all: str = "", call: str? = None): pass
    def __enter__(self): pass
    def __exit__(self): pass
def seterr(all: str = "", divide: str = "", over: str = "", under: str = "", invalid: str = "") -> dict[str, str]: return geterr()
def geterr() -> dict[str, str]: return {"divide": "ignore", "over": "ignore", "under": "ignore", "invalid": "ignore"}

# ---------------------------------------------------------------- polynomials as objects

# np.poly1d([1, 2, 3]) is x**2 + 2x + 3: it can be called, printed, added, multiplied, derived and integrated.
def poly1d(c_or_r, r: Literal = False, variable: str = "x"):
    x = ravel(asarray(c_or_r))
    if r: return _polynomial(as_type(0.0, poly(x)), variable)
    else: return _polynomial(x, variable)
def _polynomial(c, variable: str = "x"):
    x = trim_zeros(c, "f").copy()
    return Poly1d(x if x.size > 0 else zeros(1, x.dtype), variable)
class Poly1d[T]:
    c: ndarray[T, (int,)]
    variable: str = "x"
    @property
    def coef(self) -> ndarray[T, (int,)]: return self.c
    @property
    def coefficients(self) -> ndarray[T, (int,)]: return self.c
    @property
    def coeffs(self) -> ndarray[T, (int,)]: return self.c
    @property
    def order(self) -> int: return self.c.size - 1
    @property
    def o(self) -> int: return self.c.size - 1
    @property
    def roots(self) -> ndarray[complex128, (int,)]: return roots(self.c)
    @property
    def r(self) -> ndarray[complex128, (int,)]: return roots(self.c)
    def __call__(self, x): return polyval(self.c, x)
    def __len__(self) -> int: return self.order
    # the coefficient of x ** power
    def __getitem__(self, power: int) -> T: return self.c[self.order - power] if 0 <= power <= self.order else zero_of(self.c._d)
    def __iter__(self) -> Iterator[T]:
        for v in flat_copy(self.c): yield v
    def __eq__(self, o: Poly1d[T]) -> bool: return array_equiv(self.c, o.c) and self.order == o.order
    def __hash__(self) -> int: return self.c.size
    def __neg__(self) -> Poly1d[T]: return Poly1d(unary(Neg(), self.c), self.variable)
    def __add__(self, o): return _polynomial(polyadd(self.c, _coefficients(o)), self.variable)
    def __radd__(self, o): return self + o
    def __sub__(self, o): return _polynomial(polysub(self.c, _coefficients(o)), self.variable)
    def __rsub__(self, o): return _polynomial(polysub(_coefficients(o), self.c), self.variable)
    def __mul__(self, o): return _polynomial(polymul(self.c, _coefficients(o)), self.variable)
    def __rmul__(self, o): return self * o
    def __pow__(self, n: int) -> Poly1d[T]:
        r = Poly1d(as_type(zero_of(self.c._d), ones(1)), self.variable)
        for _ in range(n): r = _polynomial(polymul(r.c, self.c), self.variable)
        return r
    def __truediv__(self, o):
        if isinstance(o, Poly1d):
            q, r = polydiv(self.c, o.c)
            return (_polynomial(q, self.variable), _polynomial(r, self.variable))
        else: return _polynomial(self.c / o, self.variable)
    def deriv(self, m: int = 1) -> Poly1d[T]:
        if self.order < m: return Poly1d(as_type(zero_of(self.c._d), zeros(1)), self.variable)
        return _polynomial(polyder(self.c, m), self.variable)
    def integ(self, m: int = 1, k: float = 0.0) -> Poly1d[float]:
        r = as_type(0.0, self.c)
        for _ in range(m): r = concatenate((r / arange(r.size, 0, -1), full(1, k)))
        return _polynomial(r, self.variable)
    def __repr__(self) -> str: return "poly1d(" + repr(self.c)[6:-1] + ")"
    # two lines: the exponents, and the rest below them
    def __str__(self) -> str:
        n = self.order
        s = "0"
        for k, v in enumerate(flat_copy(self.c)):
            a = _short(float(v))
            p = n - k
            t = "0" if p == 0 and k == 0 and a == "0" else "" if a == "0" else a if p == 0 else f"{a} {self.variable}" if p == 1 else f"{a} {self.variable}**{p}"
            if k == 0: s = t
            elif t.startswith("-"): s += " - " + t[1:]
            elif t: s += " + " + t
        return _raised(s)
def _coefficients(x):
    if isinstance(x, Poly1d): return x.c
    elif isinstance(x, (int, float)): return asarray([x])
    else: return asarray(x)
def _short(v: float) -> str:
    s = f"{v:.4g}"
    return s[:-5] if s.endswith(".0000") else s
def _raised(s: str) -> str:
    line1, line2, out = "", "", " "
    i = 0
    while True:
        k = s.find("**", i)
        if k < 0: break
        e = k + 2
        while e < len(s) and s[e].isdigit(): e += 1
        part = s[i:k]
        power = s[k + 2:e]
        i = e
        below = part + " " * (len(power) - 1)
        above = " " * (len(part) - 1) + power
        if len(line2) + len(below) > 70 or len(line1) + len(above) > 70:
            out += line1 + "\n" + line2 + "\n "
            line1, line2 = above, below
        else:
            line2 += part + " " * (len(power) - 1)
            line1 += " " * (len(part) - 1) + power
    return out + line1 + "\n" + line2 + s[i:]
