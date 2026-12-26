# Functions of numpy.cyp on top of the array type: joining and splitting, sets, statistics, polynomials, text files.

from _np_core import *
from _np_kernel import *
from functools import cmp_to_key

extern "math.h" def __builtin_log10(x: float) -> float
extern "math.h" def __builtin_log2(x: float) -> float
extern "math.h" def __builtin_rint(x: float) -> float
extern "math.h" def __builtin_floor(x: float) -> float
extern "math.h" def __builtin_ceil(x: float) -> float
extern "math.h" def __builtin_sqrt(x: float) -> float
extern "math.h" def __builtin_pow(x: float, y: float) -> float

# What the functions that join arrays do to each one first
struct _AsIs: pass
struct _Flat: pass
struct _Lines: pass         # at least one dimension
struct _Rows2: pass         # at least two, a line is a row
struct _Columns: pass       # at least two, a line is a column
struct _Layers: pass        # at least three
def _shaped(how, x):
    if isinstance(how, _Lines): return atleast_1d(x)
    elif isinstance(how, _Flat): return ravel(x)
    elif isinstance(how, _Rows2): return atleast_2d(x)
    elif isinstance(how, _Columns): return _as_column(x)
    elif isinstance(how, _Layers): return _as_depth(x)
    else: return x
def _array_list(xs, how):
    # a tuple or list of arrays as a list of arrays with one element type
    if isinstance(xs, ((),)): raise ValueError("need at least one array to concatenate")
    elif isinstance(xs, vartuple): return [_shaped(how, asarray(x)) for x in xs]
    elif isinstance(xs, tuple):
        z = _tuple_type(xs)
        return _tuple_items(xs, z, how)
    elif isinstance(xs, ndarray): return [_shaped(how, asarray(xs[i])) for i in range(len(xs))]
    else: return [_shaped(how, asarray(x)) for x in xs]
def _tuple_type(xs):
    a = asarray(xs[0])
    if isinstance(xs, tuple[int]): return a._d[:0]
    else:
        rest = xs[1:]
        if isinstance(rest, ((),)): return zero_of(a._d)
        else: return common(zero_of(a._d), _tuple_type(rest))
def _tuple_items(xs, z, how):
    first = [_shaped(how, as_type(z, asarray(xs[0])))]
    rest = xs[1:]
    if isinstance(rest, ((),)): return first
    else: return first + _tuple_items(rest, z, how)

def concatenate(arrays: Items, axis=0, out=None, dtype: Literal = None): return into(converted(_joined_along(arrays, axis), dtype), out)
def _joined_along(arrays, axis=None):
    if axis is None:
        xs = _array_list(arrays, _Flat())
        if not xs: raise ValueError("need at least one array to concatenate")
        return _concatenate(xs, 0)
    else:
        xs = _array_list(arrays, _AsIs())
        if not xs: raise ValueError("need at least one array to concatenate")
        return _concatenate(xs, axis)
# The distances in the new array: the axes keep the order in memory that all of the arrays have (as layout() in _np_core, but from the outermost axis on)
def _joined_layout(xs, shape):
    for x in xs:
        if not plain(x): break
    else: return steps(shape)
    n = len(shape)
    order = list(range(n))
    for i in range(1, n):
        a = order[i]
        to = i
        for j in range(i - 1, -1, -1):
            b = order[j]
            known = swap = False
            for x in xs:
                s, t = ints(x.shape), ints(x._s)
                if s[a] != 1 and s[b] != 1:
                    if abs(t[a]) <= abs(t[b]): swap = False
                    elif not known: swap = True
                    known = True
            if known:
                if not swap: break
                to = j
        if to != i: order.insert(to, order.pop(i))
    s = ints(shape)
    d = [1] * n
    k = 1
    for a in reversed(order):
        d[a] = k
        k *= s[a]
    return as_shape(shape, d)
def _concatenate(xs, axis: int):
    a = xs[0]
    k = axis_of(axis, a.ndim)
    n = 0
    for i, x in enumerate(xs):
        s, t = ints(a.shape), ints(x.shape)
        for d in range(len(s)):
            if d != k and s[d] != t[d]:
                raise ValueError(f"all the input array dimensions except for the concatenation axis must match exactly, but along dimension {d}, the array at index 0 has size {s[d]} and the array at index {i} has size {t[d]}")
        n += t[k]
    shape = put(a.shape, k, n)
    z = zero_of(a._d)
    out = ndarray(new(count(shape), z), 0, shape, _joined_layout(xs, shape))
    p = 0
    for x in xs:
        copy_all(z, out._d, p, out._s, x._d, x._o, x._s, x.shape)
        p += pick(x.shape, k) * pick(out._s, k)
    return out
def stack(arrays: Items, axis: int = 0):
    xs = _array_list(arrays, _AsIs())
    if not xs: raise ValueError("need at least one array to stack")
    for x in xs:
        if x.shape != xs[0].shape: raise ValueError("all input arrays must have the same shape")
    return _concatenate([expand_dims(x, axis) for x in xs], axis)
def atleast_1d(a):
    x = asarray(a)
    s = x.shape
    if isinstance(s, ((),)): return x.reshape((1,))
    else: return x
def atleast_2d(a):
    x = asarray(a)
    s = x.shape
    if isinstance(s, ((),)): return x.reshape((1, 1))
    elif isinstance(s, tuple[int]): return expand_dims(x, 0)
    else: return x
def vstack(tup: Items): return _concatenate(_array_list(tup, _Rows2()), 0)
def hstack(tup: Items):
    xs = _array_list(tup, _Lines())
    return _concatenate(xs, 0 if xs[0].ndim == 1 else 1)
def _as_column(x):
    s = x.shape
    if isinstance(s, tuple[int]): return expand_dims(x, 1)
    elif isinstance(s, ((),)): return x.reshape((1, 1))
    else: return x
def column_stack(tup: Items): return _concatenate(_array_list(tup, _Columns()), 1)
def _as_depth(x):
    s = x.shape
    if isinstance(s, tuple[int]): return expand_dims(expand_dims(x, 0), 2)
    elif isinstance(s, tuple[int, int]): return expand_dims(x, 2)
    elif isinstance(s, ((),)): return x.reshape((1, 1, 1))
    else: return x
def dstack(tup: Items): return _concatenate(_array_list(tup, _Layers()), 2)

def _part(a, axis: int, lo: int, hi: int):
    # a[..., lo:hi, ...] at one axis
    k = axis_of(axis, a.ndim)
    n = pick(a.shape, k)
    i, step, m = slice(lo, hi)._places(n)
    return ndarray(a._d, a._o + (i * pick(a._s, k) if m else 0), put(a.shape, k, m), a._s)
def array_split(ary, indices_or_sections, axis: int = 0):
    x = asarray(ary)
    if axis < -x.ndim or axis >= x.ndim: raise IndexError("tuple index out of range")
    n = pick(x.shape, axis_of(axis, x.ndim))
    if isinstance(indices_or_sections, int):
        if indices_or_sections <= 0: raise ValueError("number indices_or_sections must be larger than 0.")
        out = [x][:0]
        at = 0
        for i in range(indices_or_sections):
            m = n // indices_or_sections + (1 if i < n % indices_or_sections else 0)
            out.append(_part(x, axis, at, at + m))
            at += m
        return out
    else:
        cuts = [int(c) for c in indices_or_sections]
        starts = [0] + cuts
        ends = cuts + [n]
        return [_part(x, axis, starts[i], ends[i]) for i in range(len(starts))]
def split(ary, indices_or_sections, axis: int = 0):
    x = asarray(ary)
    if isinstance(indices_or_sections, int):
        if axis < -x.ndim or axis >= x.ndim: raise IndexError("tuple index out of range")
        if pick(x.shape, axis_of(axis, x.ndim)) % indices_or_sections: raise ValueError("array split does not result in an equal division")
    return array_split(x, indices_or_sections, axis)
def hsplit(a, sections): return split(a, sections, 0 if asarray(a).ndim == 1 else 1)
def vsplit(a, sections): return split(a, sections, 0)

def tile(a, reps):
    x = asarray(a)
    if isinstance(reps, int): return _tile(x, _ones_but_last(x.shape, reps))
    else: return _tile(x, reps)
def _ones_but_last(s, n: int):
    if isinstance(s, ((),)): return (n,)
    elif isinstance(s, tuple[int]): return (n,)
    else: return (1,) + _ones_but_last(s[1:], n)
def _tile(a, reps):
    if len(reps) < a.ndim: r = [1] * (a.ndim - len(reps)) + ints(reps)
    else: r = ints(reps)
    s = _lead_ones(_more_dims(a.shape, reps)) + a.shape
    x = ndarray(a._d, a._o, s, _lead_zeros(_more_dims(a.shape, reps)) + a._s)
    for k in range(len(r)): x = _concatenate([x] * r[k], k) if r[k] > 0 else _part(x, k, 0, 0)
    return x
def _more_dims(s, t):
    if isinstance(s, ((),)): return t
    elif isinstance(t, ((),)): return ()
    else: return _more_dims(s[1:], t[1:])
def _lead_ones(r):
    if isinstance(r, ((),)): return ()
    else: return (1,) + _lead_ones(r[1:])
def _lead_zeros(r):
    if isinstance(r, ((),)): return ()
    else: return (0,) + _lead_zeros(r[1:])

def flip(a, axis=None):
    x = asarray(a)
    if axis is None:
        for k in range(x.ndim): x = flip(x, k)
        return x
    elif isinstance(axis, tuple):
        for k in axis: x = flip(x, k)
        return x
    else:
        k = axis_of(axis, x.ndim)
        n, s = pick(x.shape, k), pick(x._s, k)
        return ndarray(x._d, x._o + (n - 1) * s if n else x._o, x.shape, put(x._s, k, -s))
def rot90(a, k: int = 1):
    x = asarray(a)
    r = k % 4
    if r == 0: return x
    if r == 1: return swapaxes(flip(x, 1), 0, 1)
    if r == 2: return flip(flip(x, 0), 1)
    return flip(swapaxes(x, 0, 1), 1)
def roll(a, shift, axis=None):
    x = asarray(a)
    if isinstance(axis, tuple):
        # one number for all of the axes, or one for each
        for i, k in enumerate(ints(axis)): x = roll(x, ints(shift)[i] if isinstance(shift, tuple) else shift, k)
        return x
    elif axis is None:
        s = x.shape
        if isinstance(s, tuple[int]): return roll(x, shift, 0)
        else: return roll(ravel(x), shift, 0).reshape(s)
    else:
        n = pick(x.shape, axis_of(axis, x.ndim))
        if n == 0: return x.copy()
        m = shift % n
        return _concatenate([_part(x, axis, n - m, n), _part(x, axis, 0, n - m)], axis)
def append(arr, values, axis=None):
    if axis is None: return concatenate((ravel(asarray(arr)), ravel(atleast_1d(values))), 0)
    else: return concatenate((arr, values), axis)
def delete(a, obj, axis=None):
    x = asarray(a)
    if axis is None:
        s = x.shape
        if isinstance(s, tuple[int]): return delete(x, obj, 0)
        else: return delete(ravel(x), obj, 0)
    else:
        n = pick(x.shape, axis_of(axis, x.ndim))
        keep = [True] * n
        k = axis_of(axis, x.ndim)
        if isinstance(obj, int): keep[place(obj, n, k)] = False
        else:
            for i in obj: keep[place(int(i), n, 0)] = False
        return take(x, [i for i in range(n) if keep[i]], axis)
def insert(a, obj: int, values, axis=None):
    x = asarray(a)
    if axis is None:
        y = ravel(x)
        i = obj + y.size if obj < 0 else obj
        if i < 0 or i > y.size: raise IndexError(f"index {obj} is out of bounds for axis 0 with size {y.size}")
        return _concatenate([y[:i], as_type(zero_of(y._d), ravel(atleast_1d(values))), y[i:]], 0)
    else:
        k = axis_of(axis, x.ndim)
        n = pick(x.shape, k)
        i = obj + n if obj < 0 else obj
        if i < 0 or i > n: raise IndexError(f"index {obj} is out of bounds for axis {k} with size {n}")
        row = full(put(x.shape, k, 1), zero_of(x._d))
        row[:] = _spread_row(asarray(values), k, x.ndim)
        return _concatenate([_part(x, k, 0, i), row, _part(x, k, i, n)], k)
def _spread_row(v, k: int, ndim: int):
    s = v.shape
    if isinstance(s, tuple[int]): return expand_dims(v, 1) if k == ndim - 1 and ndim > 1 else expand_dims(v, 0)
    else: return v
def moveaxis(a, source, destination):
    n = asarray(a).ndim
    s, d = _axis_list(source), _axis_list(destination)
    if len(s) != len(d): raise ValueError("`source` and `destination` arguments must have the same number of elements")
    from_ = [axis_of(k, n, "source: ") for k in s]
    to = [axis_of(k, n, "destination: ") for k in d]
    order = [i for i in range(n) if i not in from_]
    for t, f in sorted(zip(to, from_)): order.insert(t, f)
    return transpose(a, order)
def _axis_list(k) -> list[int]:
    if isinstance(k, int): return [k]
    else: return [int(x) for x in k]

def diag(v, k: int = 0):
    x = asarray(v)
    s = x.shape
    if isinstance(s, tuple[int]):
        n = s[0] + (k if k >= 0 else -k)
        out = ndarray(new(n * n, zero_of(x._d)), 0, (n, n), (n, 1))
        for i in range(s[0]): out._d[(i - min(k, 0)) * n + i + max(k, 0)] = x[i]
        return out
    else: return diagonal(x, k).copy()
def tril(m, k: int = 0):
    a = asarray(m).copy()
    s = a.shape
    if isinstance(s, tuple[int]): return tril(broadcast_to(a, (s[0], s[0])), k)       # as many rows as it has numbers
    n, w = pick(a.shape, a.ndim - 2), pick(a.shape, a.ndim - 1)
    # every matrix of the last two dimensions
    for i in range(a.size // max(w, 1)):
        for j in range(max(i % n + k + 1, 0), w): a._d[i * w + j] = zero_of(a._d)
    return a
def triu(m, k: int = 0):
    a = asarray(m).copy()
    s = a.shape
    if isinstance(s, tuple[int]): return triu(broadcast_to(a, (s[0], s[0])), k)       # as many rows as it has numbers
    n, w = pick(a.shape, a.ndim - 2), pick(a.shape, a.ndim - 1)
    for i in range(a.size // max(w, 1)):
        for j in range(min(max(i % n + k, 0), w)): a._d[i * w + j] = zero_of(a._d)
    return a
def tri(N: int, M: int? = None, k: int = 0) -> ndarray[float, (int, int)]: return tril(ones((N, M ?? N)), k)
def meshgrid(*xi, copy: bool = True, sparse: Literal = False, indexing: str = "xy"):
    if indexing != "xy" and indexing != "ij": raise ValueError("Valid values for `indexing` are 'xy' and 'ij'.")
    _count(*xi)
    shape = _grid_shape(xi)
    if indexing == "xy": shape = _swapped(shape)
    return _grids(xi, shape, 0, indexing == "xy", sparse)
def _count(*xs) -> int: return len(xs)              # a call with *xs keeps the arguments apart
def _grid_shape(xs):
    if isinstance(xs, ((),)): return ()
    else: return (asarray(xs[0]).size,) + _grid_shape(xs[1:])
def _swapped(s):
    if isinstance(s, (((),), tuple[int])): return s
    else: return (s[1], s[0]) + s[2:]
def _grids(xs, shape, k: int, xy: bool, sparse: Literal):
    if isinstance(xs, ((),)): return ()
    else:
        x = ravel(asarray(xs[0]))
        at = 1 - k if xy and k < 2 and len(shape) > 1 else k
        y = x.reshape(put(all_ones(shape), at, x.size))
        if sparse: return (y.copy(),) + _grids(xs[1:], shape, k + 1, xy, sparse)
        else: return (broadcast_to(y, shape).copy(),) + _grids(xs[1:], shape, k + 1, xy, sparse)
def ix_(*args):
    _count(*args)
    return _open_grid(args, _grid_shape(args), 0)
def _open_grid(xs, shape, k: int):
    if isinstance(xs, ((),)): return ()
    else:
        x = _as_places(asarray(xs[0]))
        return (x.reshape(put(all_ones(shape), k, x.size)),) + _open_grid(xs[1:], shape, k + 1)
def _as_places(x):
    z = zero_of(x._d)
    if isinstance(z, bool): return nonzero(x)[0]
    else: return x
def fromfunction(function, shape):
    # function gets the indices as arrays of floats
    s = dims(shape)
    if isinstance(s, tuple[int]): return function(as_type(0.0, arange(s[0])))
    elif isinstance(s, tuple[int, int]):
        i, j = meshgrid(as_type(0.0, arange(s[0])), as_type(0.0, arange(s[1])), indexing="ij")
        return function(i, j)
    else: raise TypeError("fromfunction() supports one and two dimensions")
def logspace(start, stop, num: int = 50, endpoint: bool = True, base: float = 10.0): return to_power(base, linspace(start, stop, num, endpoint))
def geomspace(start: float, stop: float, num: int = 50) -> ndarray[float, (int,)]:
    if start == 0.0 or stop == 0.0: raise ValueError("Geometric sequence cannot include zero")
    r = to_power(10.0, linspace(__builtin_log10(start), __builtin_log10(stop), num))
    if num > 0: r[0] = start
    if num > 1: r[-1] = stop
    return r

# ---------------------------------------------------------------- choosing

def unravel_index(index: int, shape):
    s = dims(shape)
    if index < 0 or index >= count(s): raise ValueError(f"index {index} is out of bounds for array with size {count(s)}")
    return _unravel(index, s, steps(s))
def _unravel(k: int, s, t):
    if isinstance(s, ((),)): return ()
    else: return (k // t[0] % s[0],) + _unravel(k, s[1:], t[1:])
def ravel_multi_index(index, shape) -> int:
    k = 0
    for i, n in zip(ints(index), ints(shape)):
        if i < 0 or i >= n: raise ValueError("invalid entry in coordinates array")
        k = k * n + i
    return k
def ndindex(*shape):
    # ndindex(2, 3) or ndindex((2, 3))
    _count(*shape)
    s = _index_shape(shape)
    t = steps(s)
    for k in range(count(s)): yield _unravel(k, s, t)
def _index_shape(s):
    if isinstance(s, ((),)): return ()
    else:
        first = s[0]
        if isinstance(first, tuple): return first
        else: return s
def ndenumerate(a):
    s = a.shape
    t = steps(s)
    for k, v in enumerate(flat_copy(a)): yield (_unravel(k, s, t), v)
def fill_diagonal(a, val, wrap: bool = False):
    n, w = a.shape
    if isinstance(val, (int, float, bool, complex128)):
        for i in range(min(n, w)): a[i, i] = val
        if wrap:
            for i in range(w + 1, n): 
                if i % (w + 1) < w: a[i, i % (w + 1)] = val
    else:
        v = ravel(asarray(val))
        for i in range(min(n, w)): a[i, i] = v[i % v.size]
def flatnonzero(a): return nonzero(ravel(asarray(a)))[0]
def argwhere(a):
    x = asarray(a)
    at = [i for i, v in enumerate(flat_copy(x)) if v != 0]
    s = steps(x.shape)
    n = ints(x.shape)
    d = ints(s)
    return fresh([i // d[k] % n[k] for i in at for k in range(len(n))], (len(at), len(n)))
def count_nonzero(a, axis=None, keepdims: Literal = False): return reduce(Sum(), binary(Ne(), asarray(a), 0), axis, keepdims)
def select(condlist, choicelist: Items, default=0):
    # the choices may be arrays or numbers
    s = asarray(condlist[0]).shape
    if isinstance(choicelist, tuple): return _selected(condlist, choicelist, 0, full(s, cast(common_weak(zero_of(asarray(choicelist[0])._d), default), default)))
    else:
        r = full(s, cast(common_weak(zero_of(asarray(choicelist[0])._d), default), default))
        for i in range(len(condlist) - 1, -1, -1): r = where(condlist[i], choicelist[i], r)
        return r
def _selected(conds, choices, k: int, rest):
    if isinstance(choices, ((),)): return rest
    else: return where(conds[k], choices[0], _selected(conds, choices[1:], k + 1, rest))
def compress(condition, a, axis=None):
    c = asarray(condition)
    if axis is None: return ravel(asarray(a))[: c.size][c]
    else: return take(a, nonzero(c)[0], axis)
def extract(condition, a): return ravel(asarray(a))[ravel(asarray(condition))]

# ---------------------------------------------------------------- sets

struct _Unique[T]:
    values: list[T]
    first: list[int]
    inverse: list[int]
    counts: list[int]
def _unique_parts[T](z: T, x: list[T]) -> _Unique[T]:
    order = argsort_row(z, x, 0, 1, len(x))
    r = _Unique[T]([], [], [0] * len(x), [])
    for i in order:
        if not r.values or (r.values[-1] != x[i] and (r.values[-1] == r.values[-1] or x[i] == x[i])):
            r.values.append(x[i])
            r.first.append(i)
            r.counts.append(0)
        r.counts[-1] += 1
        r.inverse[i] = len(r.values) - 1
    return r
def _line(xs): return ndarray(xs, 0, (len(xs),), (1,))
def unique(ar, return_index: Literal = False, return_inverse: Literal = False, return_counts: Literal = False, axis: Literal = None, equal_nan: bool = True):
    x = asarray(ar)
    z = zero_of(x._d)
    if not (__known(return_index) and __known(return_inverse) and __known(return_counts) and __known(axis)): __error("write the options of unique() as True or False in the call: they decide the number of results")
    elif axis is not None: return _unique_rows(x, axis, return_index, return_inverse, return_counts)
    elif not (return_index or return_inverse or return_counts):
        xs = flat_copy(x)
        sort_list(z, xs)
        k = 0
        for i in range(len(xs)):
            if i == 0 or (xs[i] != xs[k - 1] and (xs[i] == xs[i] or xs[k - 1] == xs[k - 1])):
                xs[k] = xs[i]
                k += 1
        return _line(xs[:k])
    else:
        u = _unique_parts(z, flat_copy(x))
        return (_line(u.values),) + _only(_line(u.first), return_index) + _only(fresh(u.inverse, x.shape), return_inverse) + _only(_line(u.counts), return_counts)
def _only(x, flag: Literal):
    if flag: return (x,)
    else: return ()
# The different rows of a matrix, or its different columns with axis=1
def _unique_rows(a, axis: int, return_index: Literal, return_inverse: Literal, return_counts: Literal):
    columns = axis_of(axis, 2) == 1
    x = a.T if columns else a
    n, w = x.shape
    d = flat_copy(x)
    order = list(range(n))
    order.sort(key=cmp_to_key(lambda a, b: _compare_rows(d, a * w, b * w, w)))
    first: list[int] = []
    counts: list[int] = []
    inverse = [0] * n
    for i in order:
        if not first or _compare_rows(d, first[-1] * w, i * w, w) != 0:
            first.append(i)
            counts.append(0)
        counts[-1] += 1
        inverse[i] = len(first) - 1
    rows = take(x, _line(first), 0)
    if columns: rows = rows.T
    if return_index or return_inverse or return_counts: return (rows,) + _only(_line(first), return_index) + _only(_line(inverse), return_inverse) + _only(_line(counts), return_counts)
    else: return rows
def _compare_rows(d, p: int, q: int, w: int) -> int:
    for k in range(w):
        if d[p + k] < d[q + k]: return -1
        if d[p + k] > d[q + k]: return 1
    return 0
def isin(element, test_elements, invert: bool = False):
    # as an array of bools
    x = asarray(element)
    v = unique(test_elements)
    s = v._d
    n = len(s)
    out = [False] * x.size
    for i, y in enumerate(flat_copy(x)):
        k = _find(s, n, y)
        out[i] = (k < n and s[k] == y) != invert
    return fresh(out, x.shape)
def _find(s, n: int, v) -> int:
    lo, hi = 0, n
    while lo < hi:
        m = (lo + hi) // 2
        if s[m] < v: lo = m + 1
        else: hi = m
    return lo
def intersect1d(a, b):
    u = unique(a)
    return as_type(common(zero_of(u._d), zero_of(asarray(b)._d)), u[isin(u, b)])
def setdiff1d(a, b):
    u = unique(a)
    return u[unary(LogicalNot(), isin(u, b))]
def union1d(a, b): return unique(concatenate((ravel(asarray(a)), ravel(asarray(b)))))
def setxor1d(a, b):
    u, v = unique(a), unique(b)
    return unique(concatenate((u[unary(LogicalNot(), isin(u, v))], v[unary(LogicalNot(), isin(v, u))])))

# ---------------------------------------------------------------- statistics

def _rows_apply(a, f, axis=None):
    # f of each row along an axis or several; f takes a list of floats and gives a float
    x = as_type(0.0, asarray(a))
    if axis is None: return f(flat_copy(x))
    elif isinstance(axis, tuple): return _rows_apply(_axes_joined(x, axis), f, -1)
    else:
        s = x.shape
        k = axis_of(axis, x.ndim)
        if isinstance(s, tuple[int]): return f(flat_copy(x))
        else:
            shape = drop(s, k)
            n, d = pick(s, k), pick(x._s, k)
            return fresh([f([x._d[p + i * d] for i in range(n)]) for p in places(shape, drop(x._s, k), x._o)], shape)
# x with the given axes joined to one, the last
def _axes_joined(x, axis):
    if isinstance(axis, tuple[int]): return moved_last(x, axis_of(axis[0], x.ndim))
    else:
        a, b = axis_of(axis[0], x.ndim), axis_of(axis[1], x.ndim)
        if a == b: raise ValueError("repeated axis")
        y = _permuted(x, [i for i in range(x.ndim) if i != a and i != b] + [a, b])
        s = y.shape
        z = y.reshape(_last_joined(s))
        # the numbers of the other axes in the new array
        return _axes_joined(z, (z.ndim - 1,) + _renumbered(axis[2:], x.ndim, a, b))
def _permuted(x, order: list[int]): return transpose(x, order)
def _last_joined(s):
    if isinstance(s, tuple[int, int]): return (s[0] * s[1],)
    else: return (s[0],) + _last_joined(s[1:])
def _renumbered(axis, n: int, a: int, b: int):
    if isinstance(axis, ((),)): return ()
    else:
        k = axis_of(axis[0], n)
        return (k - (1 if a < k else 0) - (1 if b < k else 0),) + _renumbered(axis[1:], n, a, b)
def all_ones(s):
    if isinstance(s, ((),)): return ()
    else: return (1,) + all_ones(s[1:])
def _median(xs: list[float]) -> float:
    n = len(xs)
    if n == 0: return NAN
    if any_nan(xs, 0, 1, n): return NAN
    _select(xs, n // 2)
    if n % 2: return xs[n // 2]
    low = xs[0]
    for i in range(1, n // 2): low = xs[i] if xs[i] > low else low
    return (low + xs[n // 2]) / 2.0
# Moves the k-th smallest element to its place, smaller ones before it and larger ones after it
def _select(xs: list[float], k: int):
    lo, hi = 0, len(xs) - 1
    while hi - lo > 600:
        # a pivot from a sample of nine
        s = (hi - lo) // 8
        nine = sorted([xs[lo + s * i] for i in range(9)])
        r = (k - lo) / (hi - lo)
        v = nine[min(max(int(r * 9.0), 1), 7)]
        i, j = lo, hi
        while i <= j:
            while xs[i] < v: i += 1
            while xs[j] > v: j -= 1
            if i <= j:
                xs[i], xs[j] = xs[j], xs[i]
                i += 1
                j -= 1
        if k <= j: hi = j
        elif k >= i: lo = i
        else: return
    part = xs[lo:hi + 1]
    part.sort()
    for i in range(len(part)): xs[lo + i] = part[i]
# float32 for an array of float32
def _like(a, r):
    z = zero_of(asarray(a)._d)
    if isinstance(z, f32):
        if isinstance(r, ndarray): return as_type(z, r)
        else: return cast(z, r)
    else: return r
def median(a, axis=None, out=None, overwrite_input: bool = False, keepdims: Literal = False): return into(hold(_like(a, _rows_apply(a, _median, axis)), a, axis, keepdims), out)
# The value below which the part q of the sorted numbers lies, by one of numpy's 13 methods
def _at_quantile(xs: list[float], q: float, method: str) -> float:
    n = len(xs)
    if n == 0 or xs[n - 1] != xs[n - 1]: return NAN
    v = q * (n - 1)
    if method == "lower": return xs[int(v)]
    if method == "higher": return xs[min(int(__builtin_ceil(v)), n - 1)]
    if method == "nearest": return xs[int(__builtin_rint(v))]
    if method == "midpoint": return _between(xs, int(v), 0.0 if v == int(v) else 0.5)
    if method == "inverted_cdf": return xs[min(max(int(__builtin_ceil(q * n)) - 1, 0), n - 1)]
    if method == "closest_observation":
        t = q * n - 1.5
        i = int(__builtin_floor(t))
        return xs[min(max(i + (0 if t == i and i % 2 == 1 else 1), 0), n - 1)]
    if method == "averaged_inverted_cdf":
        t = q * n - 1.0
        i = int(__builtin_floor(t))
        return _between(xs, i, 0.5 if t == i else 1.0)
    if method != "linear":
        alpha, beta = 0.0, 0.0
        if method == "interpolated_inverted_cdf": alpha, beta = 0.0, 1.0
        elif method == "hazen": alpha, beta = 0.5, 0.5
        elif method == "weibull": alpha, beta = 0.0, 0.0
        elif method == "median_unbiased": alpha, beta = 1.0 / 3.0, 1.0 / 3.0
        elif method == "normal_unbiased": alpha, beta = 3.0 / 8.0, 3.0 / 8.0
        else: raise ValueError(f"'{method}' is not a valid method. Use one of: 'inverted_cdf', 'averaged_inverted_cdf', 'closest_observation', 'interpolated_inverted_cdf', 'hazen', 'weibull', 'linear', 'median_unbiased', 'normal_unbiased', 'lower', 'higher', 'midpoint', 'nearest'")
        v = n * q + (alpha + q * (1.0 - alpha - beta)) - 1.0
    i = int(__builtin_floor(v))
    return _between(xs, i, v - i)
def _between(xs: list[float], i: int, t: float) -> float:
    n = len(xs)
    if i < 0: return xs[0]
    if i >= n - 1: return xs[n - 1]
    d = xs[i + 1] - xs[i]
    return xs[i + 1] - d * (1.0 - t) if t >= 0.5 else xs[i] + d * t
def _sorted_floats(xs: list[float]) -> list[float]:
    sort_list(0.0, xs)
    return xs
def quantile(a, q, axis=None, out=None, overwrite_input: bool = False, method: str = "linear", keepdims: Literal = False): return into(_quantile(a, q, axis, method, keepdims), out)
def _quantile(a, q, axis=None, method: str = "linear", keepdims: Literal = False):
    x = asarray(a)
    if group_size(x, axis) == 0:
        raise IndexError("index 0 is out of bounds for axis 0 with size 0" if method == "linear" else "cannot do a non-empty take from an empty axes.")
    if isinstance(q, (int, float)):
        if q < 0 or q > 1: raise ValueError("Quantiles must be in the range [0, 1]")
        p = float(q)
        return hold(_like(a, _rows_apply(a, lambda xs: _at_quantile(_sorted_floats(xs), p, method), axis)), a, axis, keepdims)
    else:
        ps = flat_copy(as_type(0.0, asarray(q)))
        for p in ps:
            if p < 0 or p > 1: raise ValueError("Quantiles must be in the range [0, 1]")
        if axis is None and not keepdims:
            xs = _sorted_floats(flat_copy(as_type(0.0, asarray(a))))
            return _like(a, _line([_at_quantile(xs, p, method) for p in ps]))
        else: return stack([asarray(_quantile(a, p, axis, method, keepdims)) for p in ps])
def percentile(a, q, axis=None, out=None, overwrite_input: bool = False, method: str = "linear", keepdims: Literal = False):
    if isinstance(q, (int, float)):
        if q < 0 or q > 100: raise ValueError("Percentiles must be in the range [0, 100]")
        return into(_quantile(a, q / 100, axis, method, keepdims), out)
    else:
        p = as_type(0.0, asarray(q))
        if any_(binary(Lt(), p, 0.0)) or any_(binary(Gt(), p, 100.0)): raise ValueError("Percentiles must be in the range [0, 100]")
        return into(_quantile(a, p / 100, axis, method, keepdims), out)
def average(a, axis=None, weights=None, returned: Literal = False, keepdims: Literal = False):
    x = asarray(a)
    if weights is None:
        r = mean(x, axis, None, keepdims)
        if returned: return (r, full_or_number(r, float(group_size(x, axis))))
        else: return r
    else:
        w = asarray(weights)
        if x.ndim != w.ndim:
            if axis is None: raise TypeError("Axis must be specified when shapes of a and weights differ.")
        r = hold(_weighted(x, w, axis), x, axis, keepdims)
        if returned: return (r, hold(_weights_sum(x, w, axis), x, axis, keepdims))
        else: return r
def full_or_number(r, v: float):
    if isinstance(r, ndarray): return full(r.shape, v)
    else: return v
def _weights_sum(x, w, axis=None):
    alike = same(x.shape, w.shape)
    s = x.shape
    if isinstance(alike, Yes): return reduce(Sum(), floats(w), axis)
    elif axis is None or isinstance(s, tuple[int]): return reduce(Sum(), floats(w))
    else: return full(drop(s, axis_of(axis, x.ndim)), reduce(Sum(), floats(w)))
def _weighted(x, w, axis=None):
    m = same(x.shape, w.shape)
    if isinstance(m, Yes):
        if x.shape != w.shape: raise TypeError("Axis must be specified when shapes of a and weights differ.")
        total = reduce(Sum(), floats(w), axis)
        if any_(asarray(binary(Eq(), total, 0.0))): raise ZeroDivisionError("Weights sum to zero, can't be normalized")
        return binary(Div(), reduce(Sum(), x * floats(w), axis), total)
    elif axis is None: raise TypeError("Axis must be specified when shapes of a and weights differ.")
    else:
        k = axis_of(axis, x.ndim)
        n = pick(x.shape, k)
        if w.size != n: raise ValueError("Shape of weights must be consistent with shape of a along specified axis.")
        b = w.reshape(put(all_ones(x.shape), k, n))
        return binary(Div(), reduce(Sum(), x * floats(b), axis), reduce(Sum(), floats(w)))
def ptp(a, axis=None, out=None, keepdims: Literal = False): return into(binary(Sub(), reduce(Max(), a, axis, keepdims), reduce(Min(), a, axis, keepdims)), out)
def cov(m, y=None, rowvar: bool = True, bias: bool = False, ddof: int? = None):
    if y is None:
        x = as_type(0.0, asarray(m))
        s = x.shape
        if isinstance(s, tuple[int]):
            d = x - mean(x)
            return dot(d, d) * fdiv(1.0, float(max(s[0] - (ddof ?? (0 if bias else 1)), 0)))
        else:
            if not rowvar: x = x.T
            d = x - mean(x, 1, None, True)
            return matmul(d, d.T) * fdiv(1.0, float(max(x.shape[1] - (ddof ?? (0 if bias else 1)), 0)))
    else: return cov(vstack((m, y)), None, rowvar, bias, ddof)
def corrcoef(x, y=None, rowvar: bool = True):
    # two variables at least: np.corrcoef(x, y) or a matrix with one variable per row
    c = cov(x, y, rowvar)
    d = unary(Sqrt(), diagonal(c))
    r = c / d.reshape((d.size, 1)) / d
    return clip(r, -1.0, 1.0)
def _counts_of(x) -> list[int]:
    z = zero_of(x._d)
    if isinstance(z, (float, f32)): raise TypeError(f"Cannot cast array data from dtype('{x.dtype}') to dtype('int64') according to the rule 'safe'")
    else: return flat_copy(as_type(0, x))
def bincount(x, weights=None, minlength: int = 0):
    v = _counts_of(line_only(asarray(x)))
    most, least = -1, 0
    for i in v:
        most = i if i > most else most
        least = i if i < least else least
    if least < 0: raise ValueError("'list' argument must have no negative elements")
    n = max(minlength, most + 1)
    if weights is None:
        out = [0] * n
        for i in v: out[i] = out[i] +% 1
        return _line(out)
    else:
        w = flat_copy(as_type(0.0, asarray(weights)))
        if len(w) != len(v) and v: raise ValueError("The weights and list don't have the same length.")
        out = [0.0] * n
        for i in range(len(v)): out[v[i]] += w[i]
        return _line(out)
# bins: a number, the edges, or the name of a rule: "auto", "fd", "scott", "rice", "sturges", "sqrt" or "doane"
def histogram(a, bins=10, range=None, density: Literal = None, weights=None):
    x = flat_copy(as_type(0.0, asarray(a)))
    even = isinstance(bins, (int, str))
    edges = _edges(x, bins, range)
    if weights is None:
        c = _histogram(x, edges, even)
        if not __known(density): __error("write density=True or density=False: it decides whether the results are int or float")
        elif density: return (binary(Div(), binary(Div(), c, diff(edges)), reduce(Sum(), c)), edges)
        else: return (c, edges)
    else:
        w = as_type(0.0, asarray(weights))
        if w.size != len(x): raise ValueError("weights should have the same shape as a.")
        n = edges.size - 1
        e = flat_copy(as_type(0.0, edges))
        out = [0.0] * n
        v = flat_copy(w)
        i = 0
        while i < len(x):
            k = _bin_of(x[i], e, n, even)
            if k >= 0: out[k] += v[i]
            i += 1
        c = _line(out)
        if density: return (c / diff(edges) / reduce(Sum(), c), edges)
        else: return (c, edges)
def histogram_bin_edges(a, bins=10, range=None, weights=None): return _edges(flat_copy(as_type(0.0, asarray(a))), bins, range)
def _edges(x: list[float], bins, range=None):
    if isinstance(bins, (int, str)):
        lo, hi = 0.0, 1.0
        if range is None:
            if x:
                lo, hi = min(x), max(x)
                for v in x:
                    if v != v: lo, hi = v, v
                if lo - lo != 0.0 or hi - hi != 0.0: raise ValueError(f"autodetected range of [{lo}, {hi}] is not finite")
        else: lo, hi = float(range[0]), float(range[1])
        if lo > hi: raise ValueError("max must be larger than min in range parameter.")
        if lo - lo != 0.0 or hi - hi != 0.0: raise ValueError(f"supplied range of [{lo}, {hi}] is not finite")
        if lo == hi: lo, hi = lo - 0.5, hi + 0.5
        n = bins if isinstance(bins, int) else _rule([v for v in x if v >= lo and v <= hi], bins, hi - lo)
        if n < 1: raise ValueError("`bins` must be positive, when an integer")
        return linspace(lo, hi, n + 1)
    else: return asarray(bins)
# The number of bins that a rule recommends
def _rule(x: list[float], rule: str, width: float) -> int:
    n = len(x)
    if n == 0: return 1
    size = float(n)
    s = max(x) - min(x)
    v = _line(x)
    sturges = s / (__builtin_log2(size) + 1.0)
    iqr = percentile(v, 75) - percentile(v, 25)
    fd = 2.0 * iqr * __builtin_pow(size, -1.0 / 3.0)
    w = 0.0
    if rule == "auto": w = min(fd, sturges) if fd > 0.0 else sturges
    elif rule == "fd": w = fd
    elif rule == "sturges": w = sturges
    elif rule == "sqrt": w = s / __builtin_sqrt(size)
    elif rule == "rice": w = s / (2.0 * __builtin_pow(size, 1.0 / 3.0))
    elif rule == "scott": w = __builtin_pow(24.0 * __builtin_sqrt(3.141592653589793) / size, 1.0 / 3.0) * std(v)
    elif rule == "doane":
        if n > 2:
            d = std(v)
            if d > 0.0:
                g = 0.0
                m = mean(v)
                for t in x: g += __builtin_pow((t - m) / d, 3.0)
                g = abs(g / size)
                sg1 = __builtin_sqrt(6.0 * (size - 2.0) / ((size + 1.0) * (size + 3.0)))
                w = s / (1.0 + __builtin_log2(size) + __builtin_log2(1.0 + g / sg1))
    else: raise ValueError(f"'{rule}' is not a valid estimator for `bins`")
    return int(__builtin_ceil(width / w)) if w > 0.0 else 1
def _histogram(x: list[float], edges, even: bool):
    e = flat_copy(as_type(0.0, edges))
    n = max(len(e) - 1, 0)
    if n == 0: return _line([0][:0])
    for i in range(n):
        if e[i] > e[i + 1]: raise ValueError("`bins` must increase monotonically, when an array")
    if len(x) < 50000: return _line(_count_bins(x, 0, len(x), e, n, even))
    parts = 32
    counts = parallel [_count_bins(x, len(x) * i // parts, len(x) * (i + 1) // parts, e, n, even) for i in range(parts)]
    out = [0] * n
    for c in counts:
        for i in range(n): out[i] += c[i]
    return _line(out)
def _count_bins(x: list[float], start: int, end: int, e: list[float], n: int, even: bool) -> list[int]:
    out = [0] * n
    for i in range(start, end):
        k = _bin_of(x[i], e, n, even)
        if k >= 0: out[k] += 1
    return out
# The bin of v between the edges e, or -1
def _bin_of(v: float, e: list[float], n: int, even: bool) -> int:
    if not (v >= e[0] and v <= e[n]): return -1
    k = 0
    if even:
        k = min(int((v - e[0]) / (e[n] - e[0]) * n), n - 1)
        if v < e[k]: k -= 1
        elif v >= e[k + 1] and k != n - 1: k += 1
        return k
    hi = n
    while k < hi:
        m = (k + hi) // 2
        if e[m + 1] <= v and m < n - 1: k = m + 1
        else: hi = m
    return min(k, n - 1)
def histogram_density(a, bins=10, range=None): return histogram(a, bins, range, True)
def digitize(x, bins, right: bool = False):
    b = as_type(0.0, asarray(bins))
    n = b.size
    if n > 1 and b[0] > b[n - 1]: return binary(Sub(), n, searchsorted(flip(b), as_type(0.0, asarray(x)), "left" if not right else "right"))
    return searchsorted(b, as_type(0.0, asarray(x)), "left" if right else "right")

# ---------------------------------------------------------------- without nan

# The array with v in the place of nan, and where nan was. Only floats can be nan.
def nan_to(a, v: float):
    x = asarray(a)
    z = zero_of(x._d)
    if isinstance(z, (float, f32, complex128)): return where(unary(IsNan(), x), cast(z, v), x)
    else: return x
def as_real(x):
    # quantiles, nan functions and the like are not defined for complex numbers: an error at compile time
    z = zero_of(x._d)
    if isinstance(z, complex128): return as_type(0.0, x)
    else: return x
def real_only(a):
    if isinstance(a, ndarray): return as_real(a)
    elif isinstance(a, (list, tuple)): return as_real(array(a))
    else: return a
def nansum(a, axis=None, keepdims: Literal = False): return reduce(Sum(), nan_to(a, 0.0), axis, keepdims)
def nanprod(a, axis=None, keepdims: Literal = False): return reduce(Prod(), nan_to(a, 1.0), axis, keepdims)
def _numbers(x, axis=None, keepdims: Literal = False):
    # how many are not nan
    return reduce(Sum(), unary(LogicalNot(), unary(IsNan(), x)), axis, keepdims)
def nanmean(a, axis=None, keepdims: Literal = False):
    x = asarray(a)
    z = zero_of(x._d)
    if isinstance(z, (float, f32, complex128)): return _like(x, binary(Div(), nansum(x, axis, keepdims), _numbers(x, axis, keepdims)))
    else: return mean(x, axis, None, keepdims)
def nanvar(a, axis=None, ddof: int = 0, keepdims: Literal = False):
    x = floats(asarray(a))
    z = zero_of(x._d)
    d = x - nanmean(x, axis, True)
    n = asarray(binary(Sub(), _numbers(x, axis, keepdims), ddof))
    sq = fresh([v.real * v.real + v.imag * v.imag for v in flat_copy(d)], d.shape) if isinstance(z, complex128) else d * d
    r = binary(Div(), reduce(Sum(), where(unary(IsNan(), x), 0.0, sq), axis, keepdims), where(n > 0, n, NAN))
    return plain_result(r)
# a number instead of an array without dimensions
def plain_result(r):
    if isinstance(r, ndarray):
        s = r.shape
        if isinstance(s, ((),)): return r._d[r._o]
        else: return r
    else: return r
def nanstd(a, axis=None, ddof: int = 0, keepdims: Literal = False): return unary(Sqrt(), nanvar(a, axis, ddof, keepdims))
def _nan_extreme(op, a, v: float, axis=None, keepdims: Literal = False):
    x = asarray(a)
    z = zero_of(x._d)
    try: r = reduce(op, nan_to(x, v), axis, keepdims)
    except ValueError as e: raise ValueError(e.message.replace("maximum", "fmax").replace("minimum", "fmin"))
    if isinstance(z, (float, f32)): return plain_result(where(reduce(LogicalAnd(), unary(IsNan(), x), axis, keepdims), cast(z, NAN), r))
    else: return r
def nanmax(a, axis=None, keepdims: Literal = False): return _nan_extreme(Max(), a, -1e999, axis, keepdims)
def nanmin(a, axis=None, keepdims: Literal = False): return _nan_extreme(Min(), a, 1e999, axis, keepdims)
def nanquantile(a, q: float, axis=None, method: str = "linear", keepdims: Literal = False):
    if q < 0 or q > 1: raise ValueError("Quantiles must be in the range [0, 1]")
    return hold(_like(a, _rows_apply(a, lambda xs: _at_quantile(_sorted_floats([x for x in xs if x == x]), q, method), axis)), a, axis, keepdims)
def nanpercentile(a, q: float, axis=None, method: str = "linear", keepdims: Literal = False): return nanquantile(a, q / 100.0, axis, method, keepdims)
def nanmedian(a, axis=None, keepdims: Literal = False): return hold(_like(a, _rows_apply(a, lambda xs: _median([x for x in xs if x == x]), axis)), a, axis, keepdims)
def _nan_arg(op, a, v: float, axis=None):
    x = asarray(a)
    r = argmax(nan_to(x, v), axis) if isinstance(op, Max) else argmin(nan_to(x, v), axis)
    if any_(asarray(reduce(LogicalAnd(), unary(IsNan(), x), axis))): raise ValueError("All-NaN slice encountered")
    return r
def nanargmax(a, axis=None): return _nan_arg(Max(), a, -1e999, axis)
def nanargmin(a, axis=None): return _nan_arg(Min(), a, 1e999, axis)
def nan_to_num(a, nan: float = 0.0, posinf: float? = None, neginf: float? = None):
    x = asarray(a)
    z = zero_of(x._d)
    if isinstance(z, complex128): return plain_result(fresh([complex128(_finite(z.real, v.real, nan, posinf, neginf), _finite(z.real, v.imag, nan, posinf, neginf)) for v in flat_copy(x)], x.shape))
    elif isinstance(z, (float, f32)): return plain_result(fresh([_finite(z, v, nan, posinf, neginf) for v in flat_copy(x)], x.shape))
    else: return plain_result(x.copy())
def _finite(z, v, nan: float, posinf: float?, neginf: float?):
    most = 1.7976931348623157e308 if isinstance(z, float) else 3.4028234663852886e38
    return cast(z, nan) if v != v else v if v - v == 0.0 else cast(z, posinf ?? most) if v > 0.0 else cast(z, neginf ?? -most)

# ---------------------------------------------------------------- comparing

def isclose(a, b, rtol: float = 1e-05, atol: float = 1e-08, equal_nan: bool = False):
    if isinstance(a, (int, float)) and isinstance(b, (int, float)): return _close(float(a), float(b), rtol, atol, equal_nan)
    else:
        x = as_type(0.0, asarray(a))
        y = as_type(0.0, asarray(b))
        s = broadcast(x.shape, y.shape)
        u = flat_copy(broadcast_to(x, s))
        v = flat_copy(broadcast_to(y, s))
        return fresh([_close(u[i], v[i], rtol, atol, equal_nan) for i in range(len(u))], s)
def _close(x: float, y: float, rtol: float, atol: float, equal_nan: bool) -> bool:
    if x == y or (equal_nan and x != x and y != y): return True
    return abs(x - y) <= atol + rtol * abs(y) and y - y == 0.0
def allclose(a, b, rtol: float = 1e-05, atol: float = 1e-08, equal_nan: bool = False) -> bool: return bool(reduce(LogicalAnd(), asarray(isclose(a, b, rtol, atol, equal_nan))))
def array_equal(a, b) -> bool:
    x, y = asarray(a), asarray(b)
    m = same(x.shape, y.shape)
    if isinstance(m, Yes): return x.shape == y.shape and reduce(LogicalAnd(), binary(Eq(), x, y))
    else: return False

# ---------------------------------------------------------------- calculus and polynomials

def diff(a, n: int = 1, axis: int = -1):
    x = asarray(a)
    if n < 0: raise ValueError(f"order must be non-negative but got {n}")
    if n == 0: return x
    m = pick(x.shape, axis_of(axis, x.ndim))
    z = zero_of(x._d)
    d = binary(Xor() if isinstance(z, bool) else Sub(), _part(x, axis, 1, m), _part(x, axis, 0, max(m - 1, 0)))
    return d if n == 1 else diff(d, n - 1, axis)
def ediff1d(a): return diff(ravel(asarray(a)))
# Slopes of a line of numbers, or one array per dimension. `spacing` is a distance or the places of the values.
def gradient(f, spacing=None, spacing2=None, axis=None):
    x = floats(asarray(f))
    s = x.shape
    if axis is not None: return _gradient(x, axis_of(axis, x.ndim), spacing)
    elif isinstance(s, tuple[int]): return _gradient(x, 0, spacing)
    elif spacing2 is None: return _gradients(x, s, 0, spacing, spacing)
    else: return _gradients(x, s, 0, spacing, spacing2)
def _gradients(x, s, k: int, h=None, h2=None):
    if isinstance(s, ((),)): return ()
    else: return (_gradient(x, k, h),) + _gradients(x, s[1:], k + 1, h2, h2)
def _gradient(x, k: int, h=None):
    n = pick(x.shape, k)
    if n < 2: raise ValueError("Shape of array too small to calculate a numerical gradient, at least (edge_order + 1) elements are required.")
    at = lambda lo, hi: _part(x, k, lo, hi)
    if h is None: return _joined(at(1, 2) - at(0, 1), (at(2, n) - at(0, n - 2)) / 2.0, at(n - 1, n) - at(n - 2, n - 1), k)
    elif isinstance(h, (int, float)): return _joined((at(1, 2) - at(0, 1)) / h, (at(2, n) - at(0, n - 2)) / (2.0 * h), (at(n - 1, n) - at(n - 2, n - 1)) / h, k)
    else:
        p = line_only(as_type(0.0, asarray(h)))
        if p.size != n: raise ValueError("when 1d, distances must match the length of the corresponding dimension")
        d = diff(p)
        even = True
        for v in d: even = even and v == d[0]
        if even: return _gradient(x, k, d[0])
        shape = put(all_ones(x.shape), k, n - 2)
        d1, d2 = d[:n - 2], d[1:]
        a = (-d2 / (d1 * (d1 + d2))).reshape(shape)
        b = ((d2 - d1) / (d1 * d2)).reshape(shape)
        c = (d1 / (d2 * (d1 + d2))).reshape(shape)
        return _joined((at(1, 2) - at(0, 1)) / d[0], a * at(0, n - 2) + b * at(1, n - 1) + c * at(2, n), (at(n - 1, n) - at(n - 2, n - 1)) / d[n - 2], k)
def _joined(a, b, c, k: int): return _concatenate([a, b, c], k)
def trapezoid(y, x=None, dx: float = 1.0, axis: int = -1):
    v = floats(asarray(y))
    k = axis_of(axis, v.ndim)
    n = pick(v.shape, k)
    pairs = _part(v, k, 1, n) + _part(v, k, 0, max(n - 1, 0))
    if x is None: return reduce(Sum(), dx * pairs / 2.0, k)
    else:
        d = diff(as_type(0.0, line_only(asarray(x))))
        return reduce(Sum(), d.reshape(put(all_ones(v.shape), k, d.size)) * pairs / 2.0, k)
def interp(x, xp, fp, left: float? = None, right: float? = None, period: float? = None):
    xs = flat_copy(as_type(0.0, line_only(asarray(xp))))
    fs = flat_copy(as_type(0.0, line_only(asarray(fp))))
    if period is not None:
        if period == 0: raise ValueError("period must be a non-zero value")
        p = abs(period)
        at = asarray([v % p for v in xs])
        order = flat_copy(argsort(at))
        u = [at[i] for i in order]
        v = [fs[i] for i in order]
        return interp(binary(Mod(), as_real_numbers(x), p), [u[-1] - p] + u + [u[0] + p], [v[-1]] + v + [v[0]])
    if not xs: raise ValueError("array of sample points is empty")
    if len(xs) != len(fs): raise ValueError("fp and xp are not of the same length.")
    a = left ?? fs[0]
    b = right ?? fs[len(fs) - 1]
    if isinstance(x, (int, float)): return _interp(float(x), xs, fs, a, b)
    else:
        v = as_type(0.0, asarray(x))
        u = flat_copy(v)
        if len(u) < 10000: return fresh([_interp(t, xs, fs, a, b) for t in u], v.shape)
        out = [0.0] * len(u)
        parallel for i in range(len(u)): out[i] = _interp(u[i], xs, fs, a, b)
        return fresh(out, v.shape)
def as_real_numbers(x):
    if isinstance(x, (int, float)): return float(x)
    else: return as_type(0.0, asarray(x))
def _interp(x: float, xs: list[float], fs: list[float], left: float, right: float) -> float:
    n = len(xs)
    if x != x: return x
    if x < xs[0]: return left
    if x > xs[n - 1]: return right
    lo, hi = 0, n
    while lo < hi:
        m = (lo + hi) // 2
        if xs[m] <= x: lo = m + 1
        else: hi = m
    j = lo - 1
    if j == n - 1 or xs[j] == x: return fs[j]
    slope = (fs[j + 1] - fs[j]) / (xs[j + 1] - xs[j])
    r = slope * (x - xs[j]) + fs[j]
    if r != r:
        r = slope * (x - xs[j + 1]) + fs[j + 1]
        if r != r and fs[j] == fs[j + 1]: r = fs[j]
    return r
def correlate(a, v, mode: str = "valid"):
    x, y = asarray(a), conj(v)
    if x.size == 0: raise ValueError("first array argument cannot be empty")
    if y.size == 0: raise ValueError("second array argument cannot be empty")
    return _slide(x, y, mode) if x.size >= y.size else flip(_slide(y, x, mode)).copy()
def convolve(a, v, mode: str = "full"):
    x, y = asarray(a), asarray(v)
    if x.size == 0: raise ValueError("a cannot be empty")
    if y.size == 0: raise ValueError("v cannot be empty")
    return _slide(x, flip(y), mode) if x.size >= y.size else _slide(y, flip(x), mode)
# y, not longer than x, moves along x
def _slide(x, y, mode: str):
    z = common(zero_of(x._d), zero_of(y._d))
    p = flat_copy(as_type(z, line_only(x)))
    q = flat_copy(as_type(z, line_only(y)))
    n, m = len(p), len(q)
    lo, hi = 0, n + m - 1
    if mode == "valid": lo, hi = m - 1, n
    elif mode == "same": lo, hi = (m - 1) // 2, (m - 1) // 2 + n
    elif mode != "full": raise ValueError("mode must be one of 'full', 'valid' or 'same'")
    out = new(hi - lo, z)
    for i in range(lo, hi):
        # x[i - m + 1 .. i] times y
        s = max(i - m + 1, 0)
        e = min(i + 1, n)
        out[i - lo] = dot_row(z, p, s, 1, q, m - 1 - i + s, 1, e - s)
    return _line(out)
def polyval(p, x):
    c = asarray(p)
    if isinstance(x, (list, tuple)): return polyval(p, array(x))
    elif isinstance(x, ndarray):
        z = common(zero_of(c._d), zero_of(x._d))
        r = full(x.shape, cast(z, 0))
        for k in flat_copy(c): r = r * x + cast(z, k)
        return r
    else:
        z = common(zero_of(c._d), x)
        r = cast(z, 0)
        for k in flat_copy(c): r = apply(Add(), z, apply(Mul(), z, r, cast(z, x)), cast(z, k))
        return r
def polyder(p, m: int = 1):
    c = asarray(p)
    if m <= 0: return c
    n = c.size - 1
    return polyder(c[:n] * arange(n, 0, -1), m - 1)
def polyint(p) -> ndarray[float, (int,)]:
    c = asarray(p)
    return concatenate((c / arange(c.size, 0, -1), zeros(1)))
def vander(x, N: int? = None, increasing: bool = False):
    v = asarray(x)
    k = N ?? v.size
    if k <= 0: return ndarray(v._d[:0], 0, (v.size, 0), (0, 1))
    return stack([to_power(v, i if increasing else k - 1 - i) for i in range(k)], 1)
def polysub(a, b): return polyadd(a, unary(Neg(), asarray(b)))
def polyadd(a, b):
    x, y = asarray(a), asarray(b)
    n = max(x.size, y.size)
    return concatenate((full(n - x.size, zero_of(x._d)), x)) + concatenate((full(n - y.size, zero_of(y._d)), y))
def polymul(a, b): return convolve(_without_zeros(a), _without_zeros(b))
# without leading zeros, but not empty
def _without_zeros(a):
    x = line_only(asarray(a))
    k = 0
    while k < x.size and x[k] == 0: k += 1
    return x[k:] if k < x.size else as_type(zero_of(x._d), zeros(1))
def outer(a, b):
    x = ravel(asarray(a))
    y = ravel(asarray(b))
    return binary(Mul(), x.reshape((x.size, 1)), y)
def inner(a, b):
    x, y = asarray(a), asarray(b)
    s = y.shape
    t = x.shape
    if isinstance(s, ((),)) or isinstance(t, ((),)): return binary(Mul(), x, y)
    elif pick(s, len(s) - 1) != pick(t, len(t) - 1): raise ValueError(f"shapes {shape_text(t)} and {shape_text(s)} not aligned: {pick(t, len(t) - 1)} (dim {len(t) - 1}) != {pick(s, len(s) - 1)} (dim {len(s) - 1})")
    elif isinstance(s, tuple[int]): return matmul(x, y)
    elif isinstance(s, tuple[int, int]) and isinstance(t, (tuple[int], tuple[int, int])): return matmul(x, y.T)
    else: return contract(x, y)
def vdot(a, b): return dot(ravel(conj(asarray(a))), ravel(asarray(b)))
def kron(a, b):
    x, y = asarray(a), asarray(b)
    s, t = x.shape, y.shape
    if isinstance(s, tuple[int]): return ravel(outer(x, y))
    else:
        n, m = s
        k, w = t
        p = x.reshape((n, 1, m, 1)) * y.reshape((1, k, 1, w))
        return p.reshape((n * k, m * w))
def cross(a, b):
    x, y = asarray(a), asarray(b)
    s = x.shape
    t = y.shape
    n, m = pick(s, len(s) - 1), pick(t, len(t) - 1)
    if n != 3 or m != 3: raise ValueError(f"Both input arrays must be (arrays of) 3-dimensional vectors, but they are {n} and {m} dimensional instead.")
    if isinstance(s, tuple[int]) and not isinstance(t, tuple[int]): return stack([cross(x, y[i]) for i in range(t[0])])
    elif isinstance(t, tuple[int]) and not isinstance(s, tuple[int]): return stack([cross(x[i], y) for i in range(s[0])])
    elif isinstance(s, tuple[int]): return take(x, [1, 2, 0]) * take(y, [2, 0, 1]) - take(x, [2, 0, 1]) * take(y, [1, 2, 0])
    else: return stack([cross(x[i], y[i]) for i in range(x.shape[0])])
def apply_along_axis(func1d, axis: int, arr):
    # func1d takes arr 1-D array and gives arr number
    x = asarray(arr)
    k = axis_of(axis, x.ndim)
    shape = drop(x.shape, k)
    if count(shape) == 0: raise ValueError("Cannot apply_along_axis when any iteration dimensions are 0")
    return fresh([func1d(ndarray(x._d, p, (pick(x.shape, k),), (pick(x._s, k),))) for p in places(shape, drop(x._s, k), x._o)], shape)
def vectorize(f):
    # a function of one number that works on arrays
    return lambda a: _mapped(f, a)
def _mapped(f, a):
    if isinstance(a, ndarray): return fresh([f(x) for x in flat_copy(a)], a.shape)
    elif isinstance(a, (list, tuple)): return _mapped(f, array(a))
    else: return f(a)
