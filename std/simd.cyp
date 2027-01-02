# Fast loops over lists of numbers: several elements per instruction (SIMD).
#
#     import simd
#     simd.dot(x, y)                    # x[0] * y[0] + x[1] * y[1] + ...        x, y: list[f32] or list[float]
#     simd.dot(x, y, 100, 0, 50)        # the 50 elements from x[100] and from y[0] on
#     simd.axpy(0.5, x, y)              # y[k] += 0.5 * x[k]
#     simd.softmax(x)                   # in place
#
# Plain Cypra adds floats strictly from left to right, which forbids the C compiler to use vectors. The functions here add in 64 lanes
# and join the lanes at the end. So a sum differs from the plain loop in the last digits, but it is the same on every processor. Only the
# speed depends on it: the program contains the loops for vectors of 64 bytes (AVX-512 with VNNI), 32 (AVX2) and 16, and takes the widest
# that the processor has, also without --native.
#
# A range is given by the lists, then the first position in each of them, then the number of elements. Without a number it reaches to the
# end of the shorter list. Ranges are checked once: a wrong one raises IndexError. Two ranges of one list may be the same, but may not
# overlap in part. Python programmers know these operations as numpy.dot, numpy.exp ...; numpy.cyp is the general module, this one is for
# inner loops that must not create lists.
#
# The product of a big matrix of 4, 6, 8, 16 or 32 bits with vectors is in llm/kernels.cyp.

extern "simd.h" def cyx_dot(x: list[f32], i: int, y: list[f32], j: int, n: int) -> f32 threadsafe
extern "simd.h" def cyx_sum(x: list[f32], i: int, n: int) -> f32 threadsafe
extern "simd.h" def cyx_dot64(x: list[float], i: int, y: list[float], j: int, n: int) -> float threadsafe
extern "simd.h" def cyx_sum64(x: list[float], i: int, n: int) -> float threadsafe
extern "simd.h" def cyx_dot_u8i8(x: list[u8], i: int, y: list[i8], j: int, n: int) -> int threadsafe
extern "simd.h" def cyx_largest(x: list[f32], i: int, n: int) -> f32 threadsafe
extern "simd.h" def cyx_argmax(x: list[f32], i: int, n: int) -> int threadsafe
extern "simd.h" def cyx_axpy(f: f32, x: list[f32], i: int, y: list[f32], j: int, n: int) threadsafe changes y
extern "simd.h" def cyx_scale(f: f32, x: list[f32], i: int, y: list[f32], j: int, n: int) threadsafe changes y
extern "simd.h" def cyx_add(x: list[f32], i: int, y: list[f32], j: int, n: int) threadsafe changes y
extern "simd.h" def cyx_mul(x: list[f32], i: int, y: list[f32], j: int, n: int) threadsafe changes y
extern "simd.h" def cyx_exp(x: list[f32], i: int, y: list[f32], j: int, n: int) threadsafe changes y
extern "simd.h" def cyx_tanh(x: list[f32], i: int, y: list[f32], j: int, n: int) threadsafe changes y
extern "simd.h" def cyx_gelu(x: list[f32], i: int, y: list[f32], j: int, n: int) threadsafe changes y
extern "simd.h" def cyx_copy(x: list[f32], i: int, y: list[f32], j: int, n: int) threadsafe changes y
extern "simd.h" def cyx_fill(v: f32, y: list[f32], j: int, n: int) threadsafe changes y
extern "simd.h" def cyx_rows_dot(a: list[f32], p: int, step: int, rows: int, x: list[f32], i: int, n: int, out: list[f32], j: int) threadsafe changes out
extern "simd.h" def cyx_rows_sum(w: list[f32], i: int, a: list[f32], p: int, step: int, rows: int, n: int, out: list[f32], j: int) threadsafe changes out
extern "simd.h" def cyx_softmax(x: list[f32], i: int, n: int) threadsafe changes x
extern "simd.h" def cyx_width() -> int threadsafe

# ---------------------------------------------------------------- ranges

def outside(i: int, n: int, size: int) -> Never: raise IndexError(f"the {n} elements from {i} on are not inside a list of {size}")
@inline
def check(size: int, i: int, n: int):
    if i < 0 or n < 0 or n > size - i: outside(i, n, size)
@inline
def _one(size: int, i: int, n: int?) -> int:
    k = size - i if n is None else n
    check(size, i, k)
    return k
@inline
def _two(size: int, i: int, size2: int, j: int, n: int?) -> int:
    k = min(size - i, size2 - j) if n is None else n
    check(size, i, k)
    check(size2, j, k)
    return k
# A write that changes nothing: it tells the compiler that a parallel loop must not call the function on a shared list.
@inline
def _writes(y: list[f32], j: int, n: int):
    if n > 0: y[j] = y[j]

# Bytes of a vector: 64, 32 or 16. The variable CYPRA_SIMD of the environment can limit it, to try the others.
def width() -> int: return cyx_width()

# ---------------------------------------------------------------- one number from many

def dot[T](x: list[T], y: list[T], i: int = 0, j: int = 0, n: int? = None):
    k = _two(len(x), i, len(y), j, n)
    if isinstance(x, list[f32]): return cyx_dot(x, i, y, j, k)
    else: return cyx_dot64(x, i, y, j, k)
def sum[T](x: list[T], i: int = 0, n: int? = None):
    k = _one(len(x), i, n)
    if isinstance(x, list[f32]): return cyx_sum(x, i, k)
    else: return cyx_sum64(x, i, k)
# Exact: the sum of x[k] * y[k] as an int
def dot_u8i8(x: list[u8], y: list[i8], i: int = 0, j: int = 0, n: int? = None) -> int: return cyx_dot_u8i8(x, i, y, j, _two(len(x), i, len(y), j, n))
# The largest element and its position (of several the first). NaN does not count; ValueError for an empty range
def max(x: list[f32], i: int = 0, n: int? = None) -> f32:
    k = _one(len(x), i, n)
    if k == 0: raise ValueError("simd.max of an empty range")
    return cyx_largest(x, i, k)
def argmax(x: list[f32], i: int = 0, n: int? = None) -> int:
    k = _one(len(x), i, n)
    if k == 0: raise ValueError("simd.argmax of an empty range")
    return cyx_argmax(x, i, k)

# ---------------------------------------------------------------- element by element

# y[k] += f * x[k]
def axpy(f: f32, x: list[f32], y: list[f32], i: int = 0, j: int = 0, n: int? = None):
    k = _two(len(x), i, len(y), j, n)
    _writes(y, j, k)
    cyx_axpy(f, x, i, y, j, k)
# y[k] += x[k]
def add(x: list[f32], y: list[f32], i: int = 0, j: int = 0, n: int? = None):
    k = _two(len(x), i, len(y), j, n)
    _writes(y, j, k)
    cyx_add(x, i, y, j, k)
# y[k] *= x[k]
def mul(x: list[f32], y: list[f32], i: int = 0, j: int = 0, n: int? = None):
    k = _two(len(x), i, len(y), j, n)
    _writes(y, j, k)
    cyx_mul(x, i, y, j, k)
# y[k] = x[k]; here the ranges may overlap
def copy(x: list[f32], y: list[f32], i: int = 0, j: int = 0, n: int? = None):
    k = _two(len(x), i, len(y), j, n)
    _writes(y, j, k)
    cyx_copy(x, i, y, j, k)
# The others change x in place: x[k] = f, x[k] *= f, x[k] = e ** x[k] ...
def fill(f: f32, x: list[f32], i: int = 0, n: int? = None):
    k = _one(len(x), i, n)
    _writes(x, i, k)
    cyx_fill(f, x, i, k)
def scale(f: f32, x: list[f32], i: int = 0, n: int? = None):
    k = _one(len(x), i, n)
    _writes(x, i, k)
    cyx_scale(f, x, i, x, i, k)
def exp(x: list[f32], i: int = 0, n: int? = None):
    k = _one(len(x), i, n)
    _writes(x, i, k)
    cyx_exp(x, i, x, i, k)
def tanh(x: list[f32], i: int = 0, n: int? = None):
    k = _one(len(x), i, n)
    _writes(x, i, k)
    cyx_tanh(x, i, x, i, k)
# x * P(X <= x) for a normal distribution, in the approximation with tanh that neural networks use
def gelu(x: list[f32], i: int = 0, n: int? = None):
    k = _one(len(x), i, n)
    _writes(x, i, k)
    cyx_gelu(x, i, x, i, k)
# e ** x[k] / sum of all e ** x[k]
def softmax(x: list[f32], i: int = 0, n: int? = None):
    k = _one(len(x), i, n)
    if k == 0: return
    _writes(x, i, k)
    cyx_softmax(x, i, k)

# ---------------------------------------------------------------- many rows at once

# `a` holds rows of a matrix, `step` elements apart, the first one at p. out[j + r] = dot(row r, x[i:i + n])
def rows_dot(a: list[f32], step: int, rows: int, x: list[f32], n: int, out: list[f32], p: int = 0, i: int = 0, j: int = 0):
    _rows(len(a), p, step, rows, n)
    check(len(x), i, n)
    check(len(out), j, rows)
    _writes(out, j, rows)
    cyx_rows_dot(a, p, step, rows, x, i, n, out, j)
# out[j + c] += sum over r of w[i + r] * a[p + r * step + c] for c < n
def rows_sum(w: list[f32], a: list[f32], step: int, rows: int, n: int, out: list[f32], i: int = 0, p: int = 0, j: int = 0):
    _rows(len(a), p, step, rows, n)
    check(len(w), i, rows)
    check(len(out), j, n)
    _writes(out, j, n)
    cyx_rows_sum(w, i, a, p, step, rows, n, out, j)
def _rows(size: int, p: int, step: int, rows: int, n: int):
    if step < 0 or rows < 0: raise IndexError("the distance and the number of rows cannot be negative")
    check(size, p, (rows - 1) * step + n if rows > 0 else 0)
