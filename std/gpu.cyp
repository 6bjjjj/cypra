# The graphics card as a calculator, and the language on it.
#
#     import gpu
#
#     @gpu
#     def heat(old: gpu.Array2[f32], new: gpu.Array2[f32], k: f32):    # an ordinary function; its parallel loops run on the graphics card
#         h, w = old.shape
#         parallel for y in range(1, h - 1):
#             for x in range(1, w - 1):
#                 new[y, x] = old[y, x] + k * (old[y - 1, x] + old[y + 1, x] + old[y, x - 1] + old[y, x + 1] - 4 * old[y, x])
#
#     a, b = gpu.zeros((512, 512)), gpu.zeros((512, 512))
#     a[256, 256] = 1000
#     for step in range(1000):
#         heat(a, b, 0.2)                    # does not wait and copies nothing
#         a, b = b, a
#     print(a[256, 256], a.sum())
#
# Lists work as well: they are copied to the card and back by every call. Without a graphics card (or with CYPRA_GPU=0 in the environment) everything
# runs on the processor, with the same results. docs/gpu.md tells what the loops may contain and what is different on the card.

from glm import vec2, vec3, vec4

import bits
extern "gpu.h" def cyg_new(n: int, size: int, zero: bool) -> File threadsafe
extern "gpu.h" def cyg_fresh(n: int, size: int) -> File threadsafe
extern "gpu.h" def cyg_blank(n: int, size: int) -> File threadsafe
extern "gpu.h" def cyg_same(a: File, b: File) -> bool threadsafe
extern "gpu.h" def cyg_tell(m: File, i: int, x: u64) threadsafe
extern "gpu.h" def cyg_told(m: File, i: int) -> u64 threadsafe
extern "gpu.h" def cyg_get(m: File, xs: ptr, bytes: int) threadsafe changes xs
extern "gpu.h" def cyg_put(m: File, xs: ptr, bytes: int) threadsafe changes m
extern "gpu.h" def cyg_name(m: File) -> int
extern "gpu.h" def cyg_look(m: File) threadsafe
extern "gpu.h" def cyg_bind(m: File, slot: int)
extern "gpu.h" def cyg_sync()
extern "gpu.h" def cyg_available() -> bool
extern "gpu.h" def cyg_about(what: int) -> str
extern "gpu.h" def cyg_switch(on: bool) -> bool
extern "gpu.h" def cyg_number(what: int) -> float
extern "gpu.h" def cyg_all(on: bool) -> bool
extern "gpu.h" def cyg_processor() -> str
extern "gpu.h" def cyg_longs() -> bool
extern "gpu.h" def cyg_teams() -> bool threadsafe
extern "gpu.h" def cyg_shares(bytes: int) -> bool threadsafe
extern "gpu.h" def cyg_kept(what: int) -> float
extern "gpu.h" def cyg_kept_is(what: int, v: float)
extern "gpu.h" def cyg_clock() -> float

# ---------------------------------------------------------------- the card

# Is there a graphics card that can calculate, and is it switched on?
def available() -> bool: return cyg_available()
# Its name, for example "AMD Radeon(TM) 890M Graphics"; "" without one
def name() -> str: return cyg_about(0)
# Why it cannot be used
def reason() -> str: return cyg_about(9)
# gpu.use(False): @gpu functions run on the processor from now on, for example to compare or to find a mistake. Returns the old setting.
def use(on: bool) -> bool: return cyg_switch(on)
# Waits until the card has finished everything, and raises what went wrong there
def sync(): cyg_sync()
# What the running program knows of the processor; "" when the runtime does not tell
def processor() -> str: return cyg_processor()
# What was recognised, in one line; what the numbers mean stands in gpucard.h
def describe() -> str:
    if not available(): return f"no graphics card for loops: {reason()}"
    n = cyg_number
    memory = "without shared memory" if n(8) == 0.0 else f"memory of its own (reads {n(2) / 1e9:.0f} GB/s, that of the processor {n(1) / 1e9:.0f})" if n(0) else f"works in the memory of the processor ({n(2) / 1e9:.0f} GB/s)"
    lacks = [name for bit, name in [(1, "64-bit whole numbers"), (2, "64-bit floats")] if int(n(11)) & bit == 0]
    return (f"{name()}: " + ("CUDA" if _teams() or n(12) == 0.0 else f"OpenGL {n(12) / 100:.2f}".removesuffix("0")) + f", {memory}, {n(3) / 1e9:.0f} billion operations per second (the processor {n(4) / 1e9:.0f}), "
        + (f"{n(15):.0f} units with {n(16) / 1024:.0f} KB of shared memory and {n(17) / 1024:.0f}K registers each, L2 {n(19) / 1048576:.0f} MB, " if n(15) else "") + f"a start and the wait for it {n(5) * 1e3:.2f} ms" + ("".join([f", no {l}" for l in lacks])) + (", loops run on the processor because it is faster" if n(13) else ""))
# For tests: all loops go to the card, also those for which the processor would be chosen
def _all(on: bool) -> bool: return cyg_all(on)
# Does the driver calculate with whole numbers of 64 bits?
def _longs() -> bool: return cyg_longs()
# How many loops the card has done so far
def _done() -> int: return int(cyg_number(14))

# ---------------------------------------------------------------- shapes: tuples of one to three sizes

def _size(s) -> int:
    n = 1
    for k in s: n *= k
    return n
def _shape(s):
    if isinstance(s, int): return (s,)
    else: return s
@inline
def _inside(i: int, n: int, axis: int) -> int:
    k = i + n if i < 0 else i
    if k < 0 or k >= n: raise IndexError(f"index {i} is out of bounds for axis {axis} with size {n}")
    return k

# ---------------------------------------------------------------- arrays

# Memory of the graphics card that ordinary code can use like a list. T: numbers, or structs of numbers. S: the type of the shape.
class ndarray[T, S]:
    _m: File
    shape: S

    # a[i] and a[y, x] are elements of this list: the compiler uses these two methods. It waits for the card before every access; reading waits
    # for loops that write the array, writing also for those that read it.
    @inline
    def __elements__(self) -> list[T]: return __gpu_list(self._m)
    @inline
    def __place__(self, k) -> int:
        s = self.shape
        if isinstance(k, tuple[int]): return k[0]
        elif isinstance(k, tuple[int, int]):
            if isinstance(s, tuple[int, int]): return _inside(k[0], s[0], 0) * s[1] + _inside(k[1], s[1], 1)
            else: static_error("this array does not have two dimensions")
        elif isinstance(k, tuple[int, int, int]):
            if isinstance(s, tuple[int, int, int]): return (_inside(k[0], s[0], 0) * s[1] + _inside(k[1], s[1], 1)) * s[2] + _inside(k[2], s[2], 2)
            else: static_error("this array does not have three dimensions")
        else:
            if isinstance(s, tuple[int]): return k
            else: static_error("an array with several dimensions needs an index for each of them: a[y, x]")
    def __getitem__(self, k): static_error("an array takes whole numbers as its index; a slice is a.tolist()[2:5]")
    def __iter__(self):
        s = self.shape
        if isinstance(s, tuple[int]):
            for i in range(s[0]): yield self[i]
        else: static_error("a loop over the elements needs an array with one dimension")

    def __len__(self) -> int: return self.shape[0]
    @property
    def size(self) -> int: return _size(self.shape)
    @property
    def ndim(self) -> int: return len(self.shape)
    @property
    def itemsize(self) -> int: return __itemsize(self.__elements__())
    @property
    def nbytes(self) -> int: return self.size * self.itemsize
    # The number of the buffer in OpenGL, for drawing with it: ctx.external_buffer(a.glo)
    @property
    def glo(self) -> int: return cyg_name(self._m)
    # Makes it the storage buffer with this number: what the lists in the parameters of @vertex and @fragment functions are read from
    def bind(self, slot: int): cyg_bind(self._m, slot)

    def tolist(self):
        s = self.shape
        if isinstance(s, tuple[int]): return self._part(0, s[0])
        elif isinstance(s, tuple[int, int]): return [self._part(y * s[1], s[1]) for y in range(s[0])]
        else: return [[self._part((z * s[1] + y) * s[2], s[2]) for y in range(s[1])] for z in range(s[0])]
    # n elements from number i on, as they lie in memory
    def _part(self, i: int, n: int) -> list[T]: return self._now()[i:i + n]
    # The elements as a list when the card has finished writing them
    def _now(self) -> list[T]:
        cyg_look(self._m)
        return self.__elements__()
    # All elements in one list, whatever the shape is
    def ravel(self) -> list[T]: return self._now()[:]
    def copy(self) -> ndarray[T, S]:
        r = _like(self)
        _copy(self, r)
        return r
    def fill(self, v: T): _fill(self, v)
    # All elements into a list of the same length that is there already: the quickest way back
    def read_into(self, xs: list[T]):
        if len(xs) != self.size: raise ValueError(f"a list with {len(xs)} elements for an array of size {self.size}")
        if xs: cyg_get(self._m, xs, len(xs) * __itemsize(xs))
    # The same memory with another shape
    def reshape(self, shape):
        s = _shape(shape)
        if _size(s) != self.size: raise ValueError(f"cannot reshape an array of size {self.size} into shape {s}")
        return _retype(self, s)
    def sum(self): return _sum(self)
    def min(self) -> T:
        if self.size == 0: raise ValueError("min() of an empty array")
        return _least(self)
    def max(self) -> T:
        if self.size == 0: raise ValueError("max() of an empty array")
        return _largest(self)
    def mean(self) -> float: return float(_sum(self)) / self.size
    def __repr__(self) -> str: return f"gpu.array({self.tolist()})"
    def __str__(self) -> str: return str(self.tolist())
    def __contains__(self, v: T) -> bool:
        for x in self._now():
            if x == v: return True
        return False
    # a * 2 + b: every operator is a loop on the card and makes a new array, and the compiler makes one loop of an expression (check/fuse_card.rs); b has the same shape, or is a number. a += b changes the array itself.
    def __add__(self, o): return _two(lambda x, y: x + y, self, o)
    def __sub__(self, o): return _two(lambda x, y: x - y, self, o)
    def __mul__(self, o): return _two(lambda x, y: x * y, self, o)
    def __truediv__(self, o): return _two(lambda x, y: x / y, self, o)
    def __mod__(self, o): return _two(lambda x, y: x % y, self, o)
    def __pow__(self, o): return _two(lambda x, y: x ** y, self, o)
    def __radd__(self, o): return _two(lambda x, y: y + x, self, o)
    def __rsub__(self, o): return _two(lambda x, y: y - x, self, o)
    def __rmul__(self, o): return _two(lambda x, y: y * x, self, o)
    def __rtruediv__(self, o): return _two(lambda x, y: y / x, self, o)
    def __iadd__(self, o) -> ndarray[T, S]: return _change(lambda x, y: x + y, self, o)
    def __isub__(self, o) -> ndarray[T, S]: return _change(lambda x, y: x - y, self, o)
    def __imul__(self, o) -> ndarray[T, S]: return _change(lambda x, y: x * y, self, o)
    def __itruediv__(self, o) -> ndarray[T, S]: return _change(lambda x, y: x / y, self, o)
    def __neg__(self): return map(lambda x: -x, self)
    def __abs__(self): return map(lambda x: abs(x), self)
    def __matmul__(self, o): return dot(self, o)

    # Replaces the elements by those of a list
    def set(self, xs: list[T]):
        if len(xs) != self.size: raise ValueError(f"{len(xs)} elements for an array of size {self.size}")
        if xs: cyg_put(self._m, xs, len(xs) * __itemsize(xs))

# Names for annotations: gpu.Array[f32] has one dimension, gpu.Array2[f32] two
type Array[T] = ndarray[T, (int,)]
type Array2[T] = ndarray[T, (int, int)]
type Array3[T] = ndarray[T, (int, int, int)]

def _retype[T, S, R](a: ndarray[T, S], shape: R) -> ndarray[T, R]: return ndarray[T, R](a._m, shape)
def _make[T, S](like: list[T], shape: S) -> ndarray[T, S]:
    for n in shape:
        if n < 0: raise ValueError("negative dimensions are not allowed")
    return ndarray[T, S](cyg_new(_size(shape), __itemsize(like), True), shape)
# All of it is 0, and whoever writes says so: only _elements_ alone does not, see arange
def _blank[T, S](like: list[T], shape: S) -> ndarray[T, S]:
    for n in shape:
        if n < 0: raise ValueError("negative dimensions are not allowed")
    return ndarray[T, S](cyg_blank(_size(shape), __itemsize(like)), shape)
# For results: the loop that comes next writes every element
def _fresh[T, S](like: list[T], shape: S) -> ndarray[T, S]:
    return ndarray[T, S](cyg_fresh(_size(shape), __itemsize(like)), shape)
def _like[T, S](a: ndarray[T, S]) -> ndarray[T, S]:
    xs: list[T] = []
    return _make(xs, a.shape)

# gpu.zeros(10), gpu.zeros((480, 640), u32): f32 is the default type, because the card is made for it
def zeros(shape, dtype=f32): return _blank([dtype(0)], _shape(shape))
def empty(shape, dtype=f32): return zeros(shape, dtype)
def ones(shape, dtype=f32):
    a = zeros(shape, dtype)
    a.fill(dtype(1))
    return a
# The type of the array is the one of the value: gpu.full(100, f32(0.5)), gpu.full(100, Particle(...))
def full(shape, value):
    a = _make([value], _shape(shape))
    a.fill(value)
    return a
def zeros_like[T, S](a: ndarray[T, S]) -> ndarray[T, S]: return _like(a)
def arange(start: int, stop: int? = None, step: int = 1, dtype=i32):
    lo = 0 if stop is None else start
    hi = start if stop is None else stop
    n = len(range(lo, hi, step))
    a = _make([dtype(0)], (n,))
    xs = a.__elements__()                                # nobody uses it yet
    for i in range(n): xs[i] = dtype(lo + i * step)
    return a

# From a list of numbers or structs, a list of rows, or a numpy array. With a type the numbers are converted: gpu.array(xs, f32)
def array(xs, dtype=None):
    if dtype is None:
        if isinstance(xs, list): return _of_list(xs)
        elif isinstance(xs, ndarray): return xs.copy()
        elif hasattr(xs, "ravel"): return _of_list(xs.ravel().tolist()).reshape(xs.shape)
        else: return _of_list(list(xs))
    else: return _cast(array(xs), dtype)
def asarray(xs, dtype=None): return array(xs, dtype)
def _cast(a, dtype):
    r = zeros(a.shape, dtype)
    _convert(a, r, dtype)
    return r
def _of_list(xs):
    z = __zero(xs)                                   # only its type matters
    if isinstance(z, list):
        shape = _shape_of(xs)
        all = _pour(xs)
        return _filled(all, shape)
    else: return _filled(xs, (len(xs),))
# An array with the elements of a list
def _filled[T, S](xs: list[T], shape: S) -> ndarray[T, S]:
    m = cyg_new(len(xs), __itemsize(xs), len(xs) == 0)
    if xs: cyg_put(m, xs, len(xs) * __itemsize(xs))
    return ndarray[T, S](m, shape)
def _shape_of(xs):
    z = __zero(xs)
    if isinstance(z, list):
        if not xs: raise ValueError("the shape of an empty list of lists is unknown: use gpu.zeros((0, 0))")
        s = _shape_of(xs[0])
        for x in xs:
            if _shape_of(x) != s: raise ValueError("the rows of an array need one length")
        return (len(xs),) + s
    else: return (len(xs),)
def _bucket(xs):
    z = __zero(xs)
    if isinstance(z, list): return _bucket(z)
    else:
        empty = [z]
        empty.clear()
        return empty
def _pour(xs):
    z = __zero(xs)
    if isinstance(z, list):
        out = _bucket(xs)
        for x in xs: out.extend(_pour(x))
        return out
    else: return xs

# ---------------------------------------------------------------- work on whole arrays

@gpu
def _copy(a, b):
    xs = _line(a)
    ys = _line(b)
    parallel for i in range(len(xs)): ys[i] = xs[i]
@gpu
def _fill(a, v):
    xs = _line(a)
    parallel for i in range(len(xs)): xs[i] = v
@gpu
def _convert(a, b, dtype):
    xs = _line(a)
    ys = _line(b)
    parallel for i in range(len(xs)): ys[i] = dtype(xs[i])
@gpu
def _sum(a):
    xs = _line(a)
    s = _zero(a)
    parallel for i in range(len(xs)): s += xs[i]
    return s
@gpu
def _least(a):
    xs = _line(a)
    s = xs[0]
    parallel for i in range(len(xs)): s = min(s, xs[i])
    return s
@gpu
def _largest(a):
    xs = _line(a)
    s = xs[0]
    parallel for i in range(len(xs)): s = max(s, xs[i])
    return s
# gpu.map(f, a): a new array with f(x) for every element x of a. f is any function that can run on the card, also a lambda.
def map(f, a):
    r = _fresh([f(_one(a.__elements__()))], a.shape)
    _each(f, a, r)
    return r
# gpu.map2(f, a, b): the same with two arrays of one shape
def map2(f, a, b):
    if a.shape != b.shape: raise ValueError(f"operands could not be broadcast together with shapes {a.shape} {b.shape}")
    r = _fresh([f(_one(a.__elements__()), _one(b.__elements__()))], a.shape)
    _pairs(f, a, b, r)
    return r
@gpu
def _each(f, a, r):
    xs, zs = _line(a), _line(r)
    parallel for i in range(len(zs)): zs[i] = f(xs[i])
@gpu
def _pairs(f, a, b, r):
    xs, ys, zs = _line(a), _line(b), _line(r)
    parallel for i in range(len(zs)): zs[i] = f(xs[i], ys[i])
def _one(xs):                                       # only its type matters
    z = __zero(xs)
    if isinstance(z, (int, float, f32, i32, u32, i16, u16, i8, u8, u64)): return _as(z, 1)
    else: return z
# A number that is combined with an array takes its type, if that loses nothing
def _fit[T](xs: list[T], v):
    if isinstance(v, int) and not isinstance(xs, list[bool]): return T(v)
    elif isinstance(v, float) and isinstance(xs, (list[f32], list[float])): return T(v)
    else: return v
def _two(f, a, b):
    if isinstance(b, ndarray): return map2(f, a, b)
    else:
        v = _fit(a.__elements__(), b)
        return map(lambda x: f(x, v), a)
def _change(f, a, b):
    if isinstance(b, ndarray):
        if a.shape != b.shape: raise ValueError(f"operands could not be broadcast together with shapes {a.shape} {b.shape}")
        _pairs_in(f, a, b)
    else:
        v = _fit(a.__elements__(), b)
        _each_in(lambda x: f(x, v), a)
    return a
@gpu
def _each_in(f, a):
    xs = _line(a)
    parallel for i in range(len(xs)): xs[i] = f(xs[i])
@gpu(races=True)                                    # a += a is fine: every iteration stays with its element
def _pairs_in(f, a, b):
    xs, ys = _line(a), _line(b)
    parallel for i in range(len(xs)): xs[i] = f(xs[i], ys[i])

# Products: of two rows of numbers (a number), of matrices, of a matrix and a row. a @ b is the same.
def dot(a, b):
    s, t = a.shape, b.shape
    if s[-1] != t[0]: raise ValueError(f"matmul: the last size of {s} and the first size of {t} must be equal")
    if isinstance(s, tuple[int]) and isinstance(t, tuple[int]): return _dot(a, b)
    elif isinstance(s, tuple[int, int]) and isinstance(t, tuple[int]):
        r = _fresh(a.__elements__(), (s[0],))
        _rows(a, b, r)
        return r
    elif isinstance(s, tuple[int, int]) and isinstance(t, tuple[int, int]):
        n, m = s[0], t[1]
        r = _fresh(a.__elements__(), (n, m))
        if n * m >= 4096 and _with_blocks(a, b):
            _tiles(a, b, r)
            return r
        _by_fours(a, b, r)
        return r
    else: static_error("dot() needs arrays with one or two dimensions")
@gpu
def _dot(a, b):
    s = _zero(a)
    parallel for i in range(len(a)): s += a[i] * b[i]
    return s
@gpu
def _rows(a, b, r):
    n, m = a.shape
    parallel for i in range(n):
        s = __zero(a.__elements__())
        for k in range(m): s += a[i, k] * b[k]
        r[i] = s
# Every iteration makes a square of 4 x 4 numbers: it reads 8 numbers for 16 products, not two for each.
def _by_fours(a, b, r):
    n, m = r.shape
    _blocks(a, b, r)
    _part(a, b, r, n - n % 4, n, 0, m)
    _part(a, b, r, 0, n - n % 4, m - m % 4, m)
@gpu
def _blocks(a, b, r):
    n, m = r.shape
    inner = b.shape[0]
    parallel for i in range(n // 4):
        for j in range(m // 4):
            zero = __zero(a.__elements__())
            s, x, y = [zero] * 16, [zero] * 4, [zero] * 4
            for k in range(inner):
                for p in range(4):
                    x[p] = a[i * 4 + p, k]
                    y[p] = b[k, j * 4 + p]
                for p in range(4):
                    for q in range(4): s[p * 4 + q] += x[p] * y[q]
            for p in range(4):
                for q in range(4): r[i * 4 + p, j * 4 + q] = s[p * 4 + q]
# For cards whose threads share memory in blocks: a block makes 208 x 128 numbers, and each of its 256 threads 13 x 8 of them: thread t has the rows t // 16 * 12 ... + 11 and
# 192 + t // 16, and the columns t % 16 * 4 ... + 3 and 64 more. Eight columns of a and eight rows of b are in the shared memory at a time, just as they lie in the arrays, so
# that four neighbours move together everywhere. There is room for two times eight: while a thread multiplies one half, the next numbers are on their way to it, and
# then it puts them into the other half. The numbers of each element are added up in the order of k.
@gpu
def _oblongs(a, b, r):
    n, m = r.shape
    inner = b.shape[0]
    parallel for ti in range((n + 207) // 208):
        for tj in range((m + 127) // 128):
            zero = __zero(a.__elements__())
            x, y, c = _room(zero, 3328), _room(zero, 2048), _room(zero, 26624)
            f, g = _room(zero, 1664), _room(zero, 1024)
            parallel for t in range(256):
                for u in range(104): c[t * 104 + u] = zero
            parallel for t in range(104):
                for k in range(4):
                    for p in range(4):
                        i, h = ti * 208 + t // 2 * 4 + p, t % 2 * 4 + k
                        x[h * 208 + t // 2 * 4 + p] = a[i, h] if i < n and h < inner else zero
            parallel for t in range(256):
                for q in range(4):
                    h, j = t // 32, tj * 128 + t % 32 * 4 + q
                    y[t * 4 + q] = b[h, j] if h < inner and j < m else zero
            for k0 in range(0, inner, 8):
                half = k0 // 8 % 2
                parallel for t in range(104):
                    for p in range(4):
                        for k in range(4):
                            i, h = ti * 208 + t // 2 * 4 + p, k0 + 8 + t % 2 * 4 + k
                            f[t * 16 + p * 4 + k] = a[i, h] if i < n and h < inner else zero
                parallel for t in range(256):
                    for q in range(4):
                        h, j = k0 + 8 + t // 32, tj * 128 + t % 32 * 4 + q
                        g[t * 4 + q] = b[h, j] if h < inner and j < m else zero
                parallel for t in range(256):
                    u, v = [zero] * 13, [zero] * 8
                    for k in range(8):
                        for p in range(12): u[p] = x[half * 1664 + k * 208 + t // 16 * 12 + p]
                        u[12] = x[half * 1664 + k * 208 + 192 + t // 16]
                        for o in range(2):
                            for q in range(4): v[o * 4 + q] = y[half * 1024 + k * 128 + o * 64 + t % 16 * 4 + q]
                        for p in range(13):
                            for q in range(8): c[t * 104 + p * 8 + q] += u[p] * v[q]
                parallel for t in range(104):
                    for k in range(4):
                        for p in range(4): x[(1 - half) * 1664 + (t % 2 * 4 + k) * 208 + t // 2 * 4 + p] = f[t * 16 + p * 4 + k]
                parallel for t in range(256):
                    for q in range(4): y[(1 - half) * 1024 + t * 4 + q] = g[t * 4 + q]
            parallel for t in range(256):
                for p in range(12):
                    for o in range(2):
                        for q in range(4):
                            i, j = ti * 208 + t // 16 * 12 + p, tj * 128 + o * 64 + t % 16 * 4 + q
                            if i < n and j < m: r[i, j] = c[t * 104 + p * 8 + o * 4 + q]
            parallel for t in range(256):
                for o in range(2):
                    for q in range(4):
                        i, j = ti * 208 + 192 + t // 16, tj * 128 + o * 64 + t % 16 * 4 + q
                        if i < n and j < m: r[i, j] = c[t * 104 + 96 + o * 4 + q]
# ... and 128 x 128, 8 x 8 for each thread: for when such blocks share the card more evenly
@gpu
def _squares(a, b, r):
    n, m = r.shape
    inner = b.shape[0]
    parallel for ti in range((n + 127) // 128):
        for tj in range((m + 127) // 128):
            zero = __zero(a.__elements__())
            x, y, c = _room(zero, 2048), _room(zero, 2048), _room(zero, 16384)
            f, g = _room(zero, 1024), _room(zero, 1024)
            parallel for t in range(256):
                for u in range(64): c[t * 64 + u] = zero
            parallel for t in range(64):
                for k in range(4):
                    for p in range(4):
                        i, h = ti * 128 + t // 2 * 4 + p, t % 2 * 4 + k
                        x[h * 128 + t // 2 * 4 + p] = a[i, h] if i < n and h < inner else zero
            parallel for t in range(256):
                for q in range(4):
                    h, j = t // 32, tj * 128 + t % 32 * 4 + q
                    y[t * 4 + q] = b[h, j] if h < inner and j < m else zero
            for k0 in range(0, inner, 8):
                half = k0 // 8 % 2
                parallel for t in range(64):
                    for p in range(4):
                        for k in range(4):
                            i, h = ti * 128 + t // 2 * 4 + p, k0 + 8 + t % 2 * 4 + k
                            f[t * 16 + p * 4 + k] = a[i, h] if i < n and h < inner else zero
                parallel for t in range(256):
                    for q in range(4):
                        h, j = k0 + 8 + t // 32, tj * 128 + t % 32 * 4 + q
                        g[t * 4 + q] = b[h, j] if h < inner and j < m else zero
                parallel for t in range(256):
                    u, v = [zero] * 8, [zero] * 8
                    for k in range(8):
                        for p in range(8): u[p] = x[half * 1024 + k * 128 + t // 16 * 8 + p]
                        for o in range(2):
                            for q in range(4): v[o * 4 + q] = y[half * 1024 + k * 128 + o * 64 + t % 16 * 4 + q]
                        for p in range(8):
                            for q in range(8): c[t * 64 + p * 8 + q] += u[p] * v[q]
                parallel for t in range(64):
                    for k in range(4):
                        for p in range(4): x[(1 - half) * 1024 + (t % 2 * 4 + k) * 128 + t // 2 * 4 + p] = f[t * 16 + p * 4 + k]
                parallel for t in range(256):
                    for q in range(4): y[(1 - half) * 1024 + t * 4 + q] = g[t * 4 + q]
            parallel for t in range(256):
                for p in range(8):
                    for o in range(2):
                        for q in range(4):
                            i, j = ti * 128 + t // 16 * 8 + p, tj * 128 + o * 64 + t % 16 * 4 + q
                            if i < n and j < m: r[i, j] = c[t * 64 + p * 8 + o * 4 + q]
# ... and blocks of any size: 256 threads in 16 rows and 16 columns, each with rows x cols numbers, and steps columns of a at a time. These three are written down in _tiles,
# so every shape is a text of its own. A thread takes four steps of one row of a at once here, because its rows are not always a multiple of four. A thread fetches four
# neighbours of a and four of b for the next steps; where a block needs more than 256 such fours, the first threads fetch four more (`more`).
@gpu
def _grid(a, b, r, rows: Literal, cols: Literal, steps: Literal):
    n, m = r.shape
    inner = b.shape[0]
    parallel for ti in range((n + rows * 16 - 1) // (rows * 16)):
        for tj in range((m + cols * 16 - 1) // (cols * 16)):
            zero = __zero(a.__elements__())
            x, y, c = _room(zero, rows * steps * 32), _room(zero, cols * steps * 32), _room(zero, rows * cols * 256)
            f, g, more_f, more_g = _room(zero, 1024), _room(zero, 1024), _room(zero, 1024), _room(zero, 1024)
            parallel for t in range(256):
                for u in range(rows * cols): c[t * (rows * cols) + u] = zero
            parallel for t in range(rows * steps * 4):
                for k in range(4):
                    i, h = ti * (rows * 16) + t // (steps // 4), t % (steps // 4) * 4 + k
                    x[t * 4 + k] = a[i, h] if i < n and h < inner else zero
            parallel for t in range(cols * steps * 4):
                for q in range(4):
                    h, j = t // (cols * 4), tj * (cols * 16) + t % (cols * 4) * 4 + q
                    y[t * 4 + q] = b[h, j] if h < inner and j < m else zero
            for k0 in range(0, inner, steps):
                half = k0 // steps % 2
                parallel for t in range(256 if rows * steps > 64 else rows * steps * 4):
                    for k in range(4):
                        i, h = ti * (rows * 16) + t // (steps // 4), k0 + steps + t % (steps // 4) * 4 + k
                        f[t * 4 + k] = a[i, h] if i < n and h < inner else zero
                if rows * steps > 64:
                    parallel for t in range(rows * steps * 4 - 256):
                        for k in range(4):
                            i, h = ti * (rows * 16) + 256 // (steps // 4) + t // (steps // 4), k0 + steps + t % (steps // 4) * 4 + k
                            more_f[t * 4 + k] = a[i, h] if i < n and h < inner else zero
                parallel for t in range(256 if cols * steps > 64 else cols * steps * 4):
                    for q in range(4):
                        h, j = k0 + steps + t // (cols * 4), tj * (cols * 16) + t % (cols * 4) * 4 + q
                        g[t * 4 + q] = b[h, j] if h < inner and j < m else zero
                if cols * steps > 64:
                    parallel for t in range(cols * steps * 4 - 256):
                        for q in range(4):
                            h, j = k0 + steps + 64 // cols + t // (cols * 4), tj * (cols * 16) + t % (cols * 4) * 4 + q
                            more_g[t * 4 + q] = b[h, j] if h < inner and j < m else zero
                parallel for t in range(256):
                    u, v = [zero] * (rows * 4), [zero] * cols
                    for e in range(steps // 4):
                        for p in range(rows):
                            for k in range(4): u[p * 4 + k] = x[half * (rows * steps * 16) + (t // 16 * rows + p) * steps + e * 4 + k]
                        for k in range(4):
                            for o in range(cols // 4):
                                for q in range(4): v[o * 4 + q] = y[half * (cols * steps * 16) + (e * 4 + k) * (cols * 16) + o * 64 + t % 16 * 4 + q]
                            for p in range(rows):
                                for q in range(cols): c[t * (rows * cols) + p * cols + q] += u[p * 4 + k] * v[q]
                parallel for t in range(256 if rows * steps > 64 else rows * steps * 4):
                    for k in range(4): x[(1 - half) * (rows * steps * 16) + t * 4 + k] = f[t * 4 + k]
                if rows * steps > 64:
                    parallel for t in range(rows * steps * 4 - 256):
                        for k in range(4): x[(1 - half) * (rows * steps * 16) + 1024 + t * 4 + k] = more_f[t * 4 + k]
                parallel for t in range(256 if cols * steps > 64 else cols * steps * 4):
                    for q in range(4): y[(1 - half) * (cols * steps * 16) + t * 4 + q] = g[t * 4 + q]
                if cols * steps > 64:
                    parallel for t in range(cols * steps * 4 - 256):
                        for q in range(4): y[(1 - half) * (cols * steps * 16) + 1024 + t * 4 + q] = more_g[t * 4 + q]
            parallel for t in range(256):
                for p in range(rows):
                    for o in range(cols // 4):
                        for q in range(4):
                            i, j = ti * (rows * 16) + t // 16 * rows + p, tj * (cols * 16) + o * 64 + t % 16 * 4 + q
                            if i < n and j < m: r[i, j] = c[t * (rows * cols) + p * cols + o * 4 + q]
# ... and the plain way for the cards of AMD and Intel: 16 columns of a and 16 rows of b come into the shared memory, then every thread multiplies its 8 x 8 numbers, and so on.
# Nothing is fetched ahead: their units have several blocks at once, and one of them always has something to do.
@gpu
def _quads(a, b, r):
    n, m = r.shape
    inner = b.shape[0]
    parallel for ti in range((n + 127) // 128):
        for tj in range((m + 127) // 128):
            zero = __zero(a.__elements__())
            x, y, c = _room(zero, 2048), _room(zero, 2048), _room(zero, 16384)
            parallel for t in range(256):
                for u in range(64): c[t * 64 + u] = zero
            for k0 in range(0, inner, 16):
                parallel for t in range(256):
                    for p in range(8):
                        i, h = ti * 128 + t // 2, k0 + t % 2 * 8 + p
                        x[t * 8 + p] = a[i, h] if i < n and h < inner else zero
                parallel for t in range(256):
                    for q in range(8):
                        h, j = k0 + t // 16, tj * 128 + t % 16 * 8 + q
                        y[t * 8 + q] = b[h, j] if h < inner and j < m else zero
                parallel for t in range(256):
                    v = [zero] * 8
                    for k in range(16):
                        for q in range(8): v[q] = y[k * 128 + t % 16 * 8 + q]
                        for p in range(8):
                            u = x[(t // 16 * 8 + p) * 16 + k]
                            for q in range(8): c[t * 64 + p * 8 + q] += u * v[q]
            parallel for t in range(256):
                for p in range(8):
                    for q in range(8):
                        i, j = ti * 128 + t // 16 * 8 + p, tj * 128 + t % 16 * 8 + q
                        if i < n and j < m: r[i, j] = c[t * 64 + p * 8 + q]
# Is this product quicker with blocks? On NVIDIA's cards always; on the others when the matrices are larger than what the card keeps near itself, which every card
# has to show once: from this many bytes of both matrices on. Both ways give the same bits, so nobody can see which one it was.
_from = [-1.0]
def _with_blocks(a, b) -> bool:
    if _teams(): return _shares(a, 8064)
    if a.nbytes + b.nbytes < 2097152 or not _shares(a, 4096): return False
    if _from[0] < 0.0: _from[0] = cyg_kept(1)
    if _from[0] < 0.0:
        _from[0] = _try_products()
        cyg_kept_is(1, _from[0])
    return float(a.nbytes + b.nbytes) >= _from[0]
def _try_products() -> float:
    try:
        for m in (512, 768, 1024, 1536, 2048):
            a, r = zeros((m, m)), zeros((m, m))
            _blocks(a, a, r)
            _quads(a, a, r)
            sync()
            one, two = 1e9, 1e9
            for k in range(4):
                t = cyg_clock()
                _blocks(a, a, r)
                sync()
                u = cyg_clock()
                _quads(a, a, r)
                sync()
                one, two = min(one, u - t), min(two, cyg_clock() - u)
            if two < one * 0.95: return float(a.nbytes * 2)
    except MemoryError: pass
    return 1e18
# The product with the blocks that this card finishes first
def _tiles(a, b, r):
    if not _teams():
        _quads(a, b, r)
        return
    n, m = r.shape
    spans = [_span(n, m, 8, 8, 8), _span(n, m, 13, 8, 8), _span(n, m, 10, 8, 8), _span(n, m, 5, 8, 16), _span(n, m, 6, 4, 16), _span(n, m, 4, 4, 16), _span(n, m, 2, 4, 16)]
    best = spans.index(min(spans))
    if best == 0: _squares(a, b, r)
    elif best == 1: _oblongs(a, b, r)
    elif best == 2: _grid(a, b, r, 10, 8, 8)
    elif best == 3: _grid(a, b, r, 5, 8, 16)
    elif best == 4: _grid(a, b, r, 6, 4, 16)
    elif best == 5: _grid(a, b, r, 4, 4, 16)
    else: _grid(a, b, r, 2, 4, 16)
# Three loops that multiply matrices (compiler/src/check/products.rs): true when it is done. The numbers of each element are added up in the order of the loop.
def _product(a: ndarray[f32, (int, int)], b: ndarray[f32, (int, int)], r: ndarray[f32, (int, int)], n: int, m: int, inner: int) -> bool:
    if n * m < 4096 or inner < 16 or not available(): return False
    if a.shape != (n, inner) or b.shape != (inner, m) or r.shape != (n, m): return False
    if cyg_same(r._m, a._m) or cyg_same(r._m, b._m): return False
    if _with_blocks(a, b): _tiles(a, b, r)
    elif _teams(): return False
    else: _by_fours(a, b, r)
    return True
# How long a product takes with blocks of 256 threads that make rows x cols numbers each, compared with others: cycles of a unit of the card for every step of k. All units take one
# block after the other, so the last round of blocks takes as long as a full one, even if most units have nothing to do in it. For one step a unit makes 64 products in a cycle
# and fetches 16 numbers from its shared memory in a cycle, whichever takes longer (a Tesla T4; newer cards do up to twice as much of one or of both, and the
# choice stays nearly the same). Between two rounds of steps the threads wait for each other, which costs about 384 cycles.
def _span(n: int, m: int, rows: int, cols: int, steps: int) -> int:
    units = max(1, int(cyg_number(15)))
    blocks = (n + rows * 16 - 1) // (rows * 16) * ((m + cols * 16 - 1) // (cols * 16))
    return (blocks + units - 1) // units * (max(rows * cols * 4, (rows + cols) * 16) + 384 // steps)
@gpu
def _part(a, b, r, i0: int, i1: int, j0: int, j1: int):
    inner = b.shape[0]
    parallel for i in range(i0, i1):
        for j in range(j0, j1):
            s = __zero(a.__elements__())
            for k in range(inner): s += a[i, k] * b[k, j]
            r[i, j] = s

# The sums of the first 1, 2, 3 ... elements
def cumsum[T](a: ndarray[T, (int,)]) -> ndarray[T, (int,)]:
    r = _fresh(a.__elements__(), a.shape)
    n = len(a)
    if _shares(a, 4640):
        if n <= 4096:
            _running(a, a, r, False)
        else:
            z = __zero(a.__elements__())
            if isinstance(z, f32) and _teams():
                own, before = _blank([u64(0)], ((n + 4095) // 4096,)), _blank([u64(0)], (n // 262144 + 2,))
                _scan(a, own, before, r)
            else:
                sums = _fresh(a.__elements__(), ((n + 4095) // 4096,))
                _sums(a, sums)
                _running(a, cumsum(sums), r, True)
        return r
    sums = _fresh(a.__elements__(), ((n + 255) // 256,))
    _short_sums(a, sums)
    s = __zero(a.__elements__())
    for i in range(len(sums)):
        x = sums[i]
        sums[i] = s
        s += x
    _short_running(a, sums, r)
    return r
@gpu
def _short_sums(a, sums):
    parallel for b in range(len(sums)):
        s = __zero(a.__elements__())
        for i in range(b * 256, min(b * 256 + 256, len(a))): s += a[i]
        sums[b] = s
@gpu
def _short_running(a, sums, r):
    parallel for b in range(len(sums)):
        s = sums[b]
        for i in range(b * 256, min(b * 256 + 256, len(a))):
            s += a[i]
            r[i] = s
# For cards whose threads share memory in blocks: a block has 4096 numbers
@gpu
def _sums(a, sums):
    n = len(a)
    parallel for b in range(len(sums)):
        s = __zero(a.__elements__())
        parallel for i in range(4096):
            s += a[b * 4096 + i] if b * 4096 + i < n else __zero(a.__elements__())
        sums[b] = s
@gpu
def _running(a, sums, r, more: bool):
    n = len(a)
    parallel for b in range((n + 4095) // 4096):
        zero = __zero(a.__elements__())
        part, ends, tops = _room(zero, 4352), _room(zero, 272), _room(zero, 16)
        parallel for i in range(4096): part[i + i // 16] = a[b * 4096 + i] if b * 4096 + i < n else zero
        # the running sums of 16 numbers; then those of the 16 rows of a group. (17 places for 16 numbers: so threads that follow one another take different parts of the memory)
        parallel for t in range(256):
            s = zero
            for k in range(16):
                s += part[t * 17 + k]
                part[t * 17 + k] = s
            ends[t + t // 16] = s
        parallel for t in range(16):
            s = zero
            for k in range(16):
                x = ends[t * 17 + k]
                ends[t * 17 + k] = s
                s += x
            tops[t] = s
        first = sums[b - 1] if more and b > 0 else zero
        parallel for t in range(256):
            s = first
            for k in range(16): s += tops[k] if k < t // 16 else zero
            s += ends[t + t // 16]
            for k in range(16): part[t * 17 + k] += s
        # neighbours in memory are written by neighbours: this is what the card is quick at
        parallel for i in range(4096):
            if b * 4096 + i < n: r[b * 4096 + i] = part[i + i // 16]

# A list for a loop on the card whose elements are all set before they are read
def _room[T](x: T, n: int) -> list[T]: return [x] * n
# One iteration of a loop waits for a number of an earlier one: _tell(notes, i, x) puts x there, once and never 0, and _told(notes, i) waits until it is there.
# Only for loops whose iterations start in order, and where _teams() is true.
def _tell(notes: ndarray[u64, (int,)], i: int, x: u64): cyg_tell(notes._m, i, x)
def _told(notes: ndarray[u64, (int,)], i: int) -> u64: return cyg_told(notes._m, i)
# Running sums in one go: every number is read once and written once. A block needs the sum of everything before it: it waits for the sums of at most 63 blocks,
# and for the running sum of all blocks before those. The numbers are always added up in the same order, so that every run gives the same.
@gpu
def _scan(a, own, before, r):
    n = len(a)
    parallel for b in range((n + 4095) // 4096):
        zero = f32(0)
        part, sums, ends, tops, got, few = _room(zero, 5120), _room(zero, 4096), _room(zero, 272), _room(zero, 16), _room(zero, 65), _room(zero, 8)
        # neighbours in memory are read and written by neighbours: this is what the card is quick at. Four numbers at a time, and 20 places for 16 of them, so that
        # threads that follow one another take different parts of the memory of the block
        # (All blocks but the last one are full. They do not have to ask for every number.)
        full = (b + 1) * 4096 <= n
        if full:
            parallel for t in range(256):
                for q in range(4):
                    for o in range(4): part[q * 1280 + t // 4 * 20 + t % 4 * 4 + o] = a[b * 4096 + q * 1024 + t * 4 + o]
        else:
            parallel for i in range(4096): part[i // 16 * 20 + i % 16] = a[b * 4096 + i] if b * 4096 + i < n else zero
        # the running sums of 16 numbers stay with their thread; then those of the 16 rows of a group
        parallel for t in range(256):
            u, s = [zero] * 16, zero
            for q in range(4):
                for o in range(4): u[q * 4 + o] = part[t * 20 + q * 4 + o]
            for k in range(16):
                s += u[k]
                sums[t * 16 + k] = s
            ends[t + t // 16] = s
        parallel for t in range(16):
            s = zero
            for k in range(16):
                x = ends[t * 17 + k]
                ends[t * 17 + k] = s
                s += x
            tops[t] = s
        total = zero
        for k in range(16): total += tops[k]
        _tell(own, b, u64(bits.f32_bits(total)) | (u64(1) << 32))
        g = b // 64
        parallel for t in range(65):
            x = zero
            if t == 64:
                if g > 0: x = bits.f32_from(u32(_told(before, g) & u64(4294967295)))
            elif g * 64 + t < b: x = bits.f32_from(u32(_told(own, g * 64 + t) & u64(4294967295)))
            got[t] = x
        parallel for t in range(8):
            s = zero
            for k in range(8): s += got[t * 8 + k]
            few[t] = s
        first = got[64]
        for k in range(8): first += few[k]
        if b % 64 == 63: _tell(before, g + 1, u64(bits.f32_bits(first + total)) | (u64(1) << 32))
        parallel for t in range(256):
            s = first
            for k in range(16): s += tops[k] if k < t // 16 else zero
            s += ends[t + t // 16]
            for q in range(4):
                for o in range(4): part[t * 20 + q * 4 + o] = sums[t * 16 + q * 4 + o] + s
        if full:
            parallel for t in range(256):
                for q in range(4):
                    for o in range(4): r[b * 4096 + q * 1024 + t * 4 + o] = part[q * 1280 + t // 4 * 20 + t % 4 * 4 + o]
        else:
            parallel for i in range(4096):
                if b * 4096 + i < n: r[b * 4096 + i] = part[i // 16 * 20 + i % 16]

# The same memory as one row
# Do the threads of a block share inner loops and memory on this card, and is there room for n numbers like those of a?
def _shares(a, n: int) -> bool: return cyg_shares(n * a.itemsize)
# ... and may a block wait for another one?
def _teams() -> bool: return cyg_teams()
def _line[T, S](a: ndarray[T, S]) -> ndarray[T, (int,)]: return ndarray[T, (int,)](a._m, (_size(a.shape),))
def _zero[T, S](a: ndarray[T, S]) -> T:
    xs: list[T] = []
    return __zero(xs)

# ---------------------------------------------------------------- inside of loops

# Adds v to a[i] in one step, whatever the other iterations do at that moment, and returns the number that stood there before. With v = 1 every caller
# gets a number of its own: the place for a result, when only some iterations have one.
#
#     k = gpu.fetch_add(count, 0, 1)
#     out[int(k)] = x
def fetch_add(a, i: int, v):
    old = a[i]
    a[i] += _as(old, v)
    return old
def _as[T](like: T, v) -> T: return T(v)

# Random numbers for one iteration: the numbers depend only on the seed and the number that are given, so the card and the processor make the same
# ones, in any order. The names are those of numpy's Generator.
#
#     parallel for i in range(n):
#         rng = gpu.Random(step, i)
#         x[i] = rng.random()                 # f32 in [0, 1)
struct Random:
    _a: u32
    _b: u32
    def __init__(self, seed: int, i: int = 0):
        # two rounds of mixing: neighbouring numbers have nothing in common
        self._a = _mix(u32(seed & 0xFFFFFFFF) +% 0x9E3779B9)
        self._b = _mix(self._a ^ u32(i & 0xFFFFFFFF)) | 1
        self._a = _mix(self._b +% u32((i >> 32) & 0xFFFFFFFF) +% 0x85EBCA6B)
    # 32 random bits
    def bits(self) -> u32:
        old = self._a
        self._a = old *% 747796405 +% self._b
        w = ((old >> ((old >> 28) +% 4)) ^ old) *% 277803737
        return (w >> 22) ^ w
    def random(self) -> f32: return f32(int(self.bits() >> 8)) * 5.9604644775390625e-8
    def uniform(self, low: f32 = 0.0, high: f32 = 1.0) -> f32: return low + (high - low) * self.random()
    # low <= x < high; with one argument 0 <= x < low
    def integers(self, low: int, high: int? = None) -> int:
        lo = 0 if high is None else low
        n = (low if high is None else high) - lo
        if n <= 0: raise ValueError("low >= high")
        return lo + ((int(self.bits()) * (n & 0xFFFFFFFF)) >> 32)
    # Normal distribution (Box and Muller)
    def normal(self, loc: f32 = 0.0, scale: f32 = 1.0) -> f32:
        r = 1.0 - self.random()
        return loc + scale * sqrt(-2.0 * log(r)) * cos(6.283185307 * self.random())
def _mix(x: u32) -> u32:
    h = (x ^ (x >> 16)) *% 0x7FEB352D
    h = (h ^ (h >> 15)) *% 0x846CA68B
    return h ^ (h >> 16)

# Functions of mathematics that stay in f32 when their argument is one, and work on whole arrays, too; those of the module math always calculate with 64 bits, which is slow on the
# card. Outside of their domain they give nan or inf instead of raising.
extern "gpu.h" def sinf(x: f32) -> f32 threadsafe
extern "gpu.h" def cosf(x: f32) -> f32 threadsafe
extern "gpu.h" def tanf(x: f32) -> f32 threadsafe
extern "gpu.h" def asinf(x: f32) -> f32 threadsafe
extern "gpu.h" def acosf(x: f32) -> f32 threadsafe
extern "gpu.h" def atanf(x: f32) -> f32 threadsafe
extern "gpu.h" def atan2f(y: f32, x: f32) -> f32 threadsafe
extern "gpu.h" def expf(x: f32) -> f32 threadsafe
extern "gpu.h" def logf(x: f32) -> f32 threadsafe
extern "gpu.h" def log2f(x: f32) -> f32 threadsafe
extern "gpu.h" def powf(x: f32, y: f32) -> f32 threadsafe
extern "gpu.h" def tanhf(x: f32) -> f32 threadsafe
extern "gpu.h" def __builtin_sqrtf(x: f32) -> f32 threadsafe
extern "gpu.h" def __builtin_floorf(x: f32) -> f32 threadsafe
extern "gpu.h" def __builtin_sin(x: float) -> float threadsafe
extern "gpu.h" def __builtin_cos(x: float) -> float threadsafe
extern "gpu.h" def __builtin_tan(x: float) -> float threadsafe
extern "gpu.h" def __builtin_asin(x: float) -> float threadsafe
extern "gpu.h" def __builtin_acos(x: float) -> float threadsafe
extern "gpu.h" def __builtin_atan(x: float) -> float threadsafe
extern "gpu.h" def __builtin_atan2(y: float, x: float) -> float threadsafe
extern "gpu.h" def __builtin_exp(x: float) -> float threadsafe
extern "gpu.h" def __builtin_log(x: float) -> float threadsafe
extern "gpu.h" def __builtin_log2(x: float) -> float threadsafe
extern "gpu.h" def __builtin_pow(x: float, y: float) -> float threadsafe
extern "gpu.h" def __builtin_tanh(x: float) -> float threadsafe
extern "gpu.h" def __builtin_sqrt(x: float) -> float threadsafe
extern "gpu.h" def __builtin_floor(x: float) -> float threadsafe
@inline
def sin(x):
    if isinstance(x, f32): return sinf(x)
    elif isinstance(x, ndarray): return map(sin, x)
    else: return __builtin_sin(x)
@inline
def cos(x):
    if isinstance(x, f32): return cosf(x)
    elif isinstance(x, ndarray): return map(cos, x)
    else: return __builtin_cos(x)
@inline
def tan(x):
    if isinstance(x, f32): return tanf(x)
    elif isinstance(x, ndarray): return map(tan, x)
    else: return __builtin_tan(x)
@inline
def asin(x):
    if isinstance(x, f32): return asinf(x)
    elif isinstance(x, ndarray): return map(asin, x)
    else: return __builtin_asin(x)
@inline
def acos(x):
    if isinstance(x, f32): return acosf(x)
    elif isinstance(x, ndarray): return map(acos, x)
    else: return __builtin_acos(x)
@inline
def atan(x):
    if isinstance(x, f32): return atanf(x)
    elif isinstance(x, ndarray): return map(atan, x)
    else: return __builtin_atan(x)
@inline
def exp(x):
    if isinstance(x, f32): return expf(x)
    elif isinstance(x, ndarray): return map(exp, x)
    else: return __builtin_exp(x)
@inline
def log(x):
    if isinstance(x, f32): return logf(x)
    elif isinstance(x, ndarray): return map(log, x)
    else: return __builtin_log(x)
@inline
def log2(x):
    if isinstance(x, f32): return log2f(x)
    elif isinstance(x, ndarray): return map(log2, x)
    else: return __builtin_log2(x)
@inline
def tanh(x):
    if isinstance(x, f32): return tanhf(x)
    elif isinstance(x, ndarray): return map(tanh, x)
    else: return __builtin_tanh(x)
@inline
def sqrt(x):
    if isinstance(x, f32): return __builtin_sqrtf(x)
    elif isinstance(x, ndarray): return map(sqrt, x)
    else: return __builtin_sqrt(x)
# (a float, unlike math.floor)
@inline
def floor(x):
    if isinstance(x, f32): return __builtin_floorf(x)
    elif isinstance(x, ndarray): return map(floor, x)
    else: return __builtin_floor(x)
@inline
def atan2(y, x):
    if isinstance(y, f32) and isinstance(x, f32): return atan2f(y, x)
    else: return __builtin_atan2(y, x)
@inline
def pow(x, y):
    if isinstance(x, f32) and isinstance(y, f32): return powf(x, y)
    else: return __builtin_pow(x, y)

# ---------------------------------------------------------------- drawing
#
#     struct Vertex:                       # what a corner of a triangle has
#         pos: vec3
#         color: vec3
#     struct Varying:                      # what the @vertex function hands on; between the corners the numbers change evenly
#         position: vec4                   # the place on the screen
#         color: vec3
#
#     @vertex
#     def scene(v: Vertex, camera: mat4) -> Varying: return Varying(camera * vec4(v.pos, 1), v.color)
#     @fragment
#     def paint(v: Varying, light: f32) -> vec4: return vec4(v.color * light, 1)
#
#     prog = gpu.program(ctx, scene, paint)        # ctx: a context of moderngl
#     prog["camera"], prog["light"] = camera, 0.8  # the other parameters are uniforms with their names
#     gpu.mesh(ctx, prog, corners).render()        # corners: a list of Vertex

# The text of such a function in the shading language GLSL, for ctx.program(vertex_shader=..., fragment_shader=...)
def glsl(f) -> str: return __gpu_glsl(f)
# Both functions as a program of moderngl. The compiler makes sure that they fit together.
def program(ctx, vertex, fragment):
    __gpu_fits(vertex, fragment)
    return ctx.program(vertex_shader=__gpu_glsl(vertex), fragment_shader=__gpu_glsl(fragment))
# How the structs of a list lie in a buffer: the format and the names, as in ctx.vertex_array(prog, [(buffer, *gpu.layout(xs))])
def layout(xs) -> (str, str):
    if isinstance(xs, list): return __gpu_layout(xs)
    else: return __gpu_layout(xs.__elements__())
# A vertex array of moderngl whose corners are the structs of a list or array. index: which corners make up the triangles, a list of u32 or u16
def mesh(ctx, prog, corners, index=None):
    fmt, names = layout(corners)
    if isinstance(corners, list): b = ctx.buffer(corners)
    else: b = ctx.external_buffer(corners.glo, corners.nbytes)
    if index is None: return ctx.vertex_array(prog, [(b, fmt, names)], skip_errors=True)
    else: return ctx.vertex_array(prog, [(b, fmt, names)], index_buffer=ctx.buffer(index), index_element_size=__itemsize(index), skip_errors=True)

extern "gpu.h" def cyg_discard() threadsafe
extern "gpu.h" def cyg_dfdx(x: f32) -> f32 threadsafe
extern "gpu.h" def cyg_dfdy(x: f32) -> f32 threadsafe
extern "gpu.h" def cyg_fwidth(x: f32) -> f32 threadsafe
extern "gpu.h" def cyg_vertex() -> int threadsafe
extern "gpu.h" def cyg_instance() -> int threadsafe
extern "gpu.h" def cyg_drawing() -> int threadsafe
extern "gpu.h" def cyg_front() -> bool threadsafe
extern "gpu.h" def cyg_pixel_x() -> f32 threadsafe
extern "gpu.h" def cyg_pixel_y() -> f32 threadsafe

# In @vertex functions: the number of the corner, of the instance, and of the drawing command
def vertex_id() -> int: return cyg_vertex()
def instance_id() -> int: return cyg_instance()
def draw_id() -> int: return cyg_drawing()
# In @fragment functions: leaves the pixel as it is, and ends the function
def discard(): cyg_discard()
# ... the place of the pixel, the middle of the first one is (0.5, 0.5), and whether it is the front of the triangle
def pixel() -> vec2: return vec2(cyg_pixel_x(), cyg_pixel_y())
def front_facing() -> bool: return cyg_front()
# ... how much a value changes to the next pixel on the right, to the one above, and in both directions together
def dfdx(x: f32) -> f32: return cyg_dfdx(x)
def dfdy(x: f32) -> f32: return cyg_dfdy(x)
def fwidth(x: f32) -> f32: return cyg_fwidth(x)

# Pictures as parameters of drawing functions. There they are what moderngl has bound: tex.use(0) and prog["tex"] = 0. Ordinary code that calls such
# a function gives it a gpu.Texture with a list of colors.
class Texture:
    _px: list[vec4]
    width: int
    height: int
    smooth: bool = True
    # The color at a place from (0, 0) to (1, 1); outside of it the picture is repeated
    def sample(self, uv) -> vec4: return self._sample(uv.x, uv.y)
    # From a smaller version of the picture: 0 is the original
    def sample_lod(self, uv, lod: f32) -> vec4: return self._level(uv.x, uv.y, lod)
    # One pixel
    def fetch(self, x: int, y: int, lod: int = 0) -> vec4: return self._fetch(x, y, lod)
    def size(self, lod: int = 0) -> (int, int): return self._extent(lod)

    def _extent(self, lod: int) -> (int, int): return (max(self.width >> lod, 1), max(self.height >> lod, 1))
    def _fetch(self, x: int, y: int, lod: int) -> vec4: return self._px[y * self.width + x] if 0 <= x < self.width and 0 <= y < self.height and lod == 0 else vec4(0)
    def _level(self, u: f32, v: f32, lod: f32) -> vec4: return self._sample(u, v)
    def _sample(self, u: f32, v: f32) -> vec4:
        w, h = self.width, self.height
        if not self.smooth: return self._px[int(floor(v * f32(h))) % h * w + int(floor(u * f32(w))) % w]
        x, y = u * f32(w) - 0.5, v * f32(h) - 0.5
        a, b = floor(x), floor(y)
        i, j = int(a) % w, int(b) % h
        k, l = (i + 1) % w, (j + 1) % h * w
        top = self._px[j * w + i] * (1 - (x - a)) + self._px[j * w + k] * (x - a)
        low = self._px[l + i] * (1 - (x - a)) + self._px[l + k] * (x - a)
        return top * (1 - (y - b)) + low * (y - b)
# Many pictures of one size
class TextureArray:
    layers: list[Texture]
    def sample(self, uv, layer) -> vec4: return self._sample(uv.x, uv.y, f32(layer))
    def sample_lod(self, uv, layer, lod: f32) -> vec4: return self._level(uv.x, uv.y, f32(layer), lod)
    def fetch(self, x: int, y: int, layer: int, lod: int = 0) -> vec4: return self._fetch(x, y, layer, lod)
    def size(self, lod: int = 0) -> (int, int, int): return self._extent(lod)

    def _layer(self, z: f32) -> Texture: return self.layers[min(max(int(floor(z + 0.5)), 0), len(self.layers) - 1)]
    def _extent(self, lod: int) -> (int, int, int):
        w, h = self.layers[0].size(lod)
        return (w, h, len(self.layers))
    def _fetch(self, x: int, y: int, z: int, lod: int) -> vec4: return self.layers[z].fetch(x, y, lod)
    def _level(self, u: f32, v: f32, z: f32, lod: f32) -> vec4: return self._layer(z)._sample(u, v)
    def _sample(self, u: f32, v: f32, z: f32) -> vec4: return self._layer(z)._sample(u, v)

# These can only be read by shaders.
def _nowhere() -> Never: raise RuntimeError("this kind of picture can only be read on the graphics card")
class Texture3D:
    _none: int = 0
    def sample(self, at) -> vec4: return self._sample(at.x, at.y, at.z)
    def sample_lod(self, at, lod: f32) -> vec4: return self._level(at.x, at.y, at.z, lod)
    def fetch(self, x: int, y: int, z: int, lod: int = 0) -> vec4: return self._fetch(x, y, z, lod)
    def size(self, lod: int = 0) -> (int, int, int): return self._extent(lod)
    def _sample(self, x: f32, y: f32, z: f32) -> vec4: _nowhere()
    def _level(self, x: f32, y: f32, z: f32, lod: f32) -> vec4: _nowhere()
    def _fetch(self, x: int, y: int, z: int, lod: int) -> vec4: _nowhere()
    def _extent(self, lod: int) -> (int, int, int): _nowhere()
# Six pictures around a point: sample(direction)
class TextureCube:
    _none: int = 0
    def sample(self, direction) -> vec4: return self._sample(direction.x, direction.y, direction.z)
    def sample_lod(self, direction, lod: f32) -> vec4: return self._level(direction.x, direction.y, direction.z, lod)
    def _sample(self, x: f32, y: f32, z: f32) -> vec4: _nowhere()
    def _level(self, x: f32, y: f32, z: f32, lod: f32) -> vec4: _nowhere()
# A depth texture whose compare_func is set: how much of the light arrives, 0 to 1
class ShadowMap:
    _none: int = 0
    def compare(self, uv, depth: f32) -> f32: return self._shade(uv.x, uv.y, depth)
    def _shade(self, u: f32, v: f32, depth: f32) -> f32: _nowhere()
