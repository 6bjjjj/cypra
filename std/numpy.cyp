# numpy: arrays of numbers with any number of dimensions, written in Cypra. No Python, no C library.
#
#   import numpy as np
#   a = np.arange(12).reshape(3, 4)
#   print(a[a % 2 == 0], a[1:, ::2], a.sum(axis=0), (a / 2) @ np.ones(4))
#   x = np.linalg.solve(np.eye(3) * 2, np.array([1, 2, 3]));  rng = np.random.default_rng(42);  print(rng.normal(size=3))
#
# Names, results, printed form and error messages are numpy's; most programs run unchanged. np.linalg, np.random (equal seeds
# give numpy's numbers), np.fft and np.testing exist as modules, too.
#
# What differs follows from static types. The type of an array is ndarray[T, S]: element type and type of the shape, so the
# number of dimensions is known at compile time: `def f(a: np.ndarray[float, (int, int)])` takes a matrix of any size, and a
# function without annotations takes every array.
# * A variable, list or field holds arrays with one number of dimensions and one element type.
# * What decides the number of dimensions or the element type of a result has to be written in the call: a shape as an int, a tuple
#   or [2, n], keepdims=True, return_counts=True, density=True, the subscripts of einsum, the axes of tensordot, a dtype as a text.
#   squeeze() needs its axis; a.shape cannot be assigned; loadtxt() and genfromtxt() always give a matrix.
# * np.load() has to know the type of the array: from an annotation, `a: np.ndarray[float, (int, int)] = np.load("a.npy")`, from
#   np.save() with the same name earlier in the program, or from the file when it exists while the program is compiled.
# * An element is a plain float, int or bool, and dividing it by zero raises ZeroDivisionError, while arrays give inf or nan.
#   np.complex128(0, 1) stands for 1j. eig(), eigvals() and roots() always give complex numbers; quantiles are floats whatever
#   `method` says.
# * There are no arrays of texts, dates, objects or records, no masked arrays, no np.matrix, and numbers that a program cannot check,
#   like a division by zero, give no warnings. vectorize() takes functions of one number.
# * Parts of complex arrays (z.real, z.imag) are copies; the result of broadcast_to() and diagonal() can be written to.
# Element types: float (float64), int (int64), bool and complex128 work everywhere. Of float32 and the smaller integers, arithmetic,
# functions of elements, sums, statistics, sorting, @, files and printing work; np.linalg, np.fft, interp and histogram give float64.
# Sums of unsigned integers are int64, and where numpy answers small integers or bools with float16 or int8 the result is float64 or
# int64. Integers wrap around like numpy's.
#
# The last digit of @, dot, einsum, exp, sin, np.fft and np.linalg may differ from numpy, and so may the sign of a zero; sum, mean, std
# and cumsum agree. Eigenvectors and singular vectors may have the opposite sign. sort and argsort are stable. Large arrays use all cores.
# @ uses the widest vectors of the processor in every program (runtime/blas.c); `cypra run --native` makes most other functions faster.

import _np_kernel as _k
import _np_core as _c
import _np_more as _m
import _np_extra as _x
import _np_ufunc as _u
import _np_fuse
import _np_format as _f
from _np_format import printoptions
import _np_linalg as linalg
import _np_random as random
import _np_fft as fft
import _np_testing as testing
from _np_kernel import complex128
from _np_core import ndarray, dtype, newaxis, array, asarray, zeros, ones, full, zeros_like, ones_like, full_like, arange, linspace, eye
from _np_core import reshape, ravel, transpose, swapaxes, squeeze, expand_dims, broadcast_to, where
from _np_core import sort, argsort, searchsorted, nonzero, repeat, diagonal
from _np_more import concatenate, stack, vstack, hstack, dstack, column_stack, atleast_1d, atleast_2d, split, array_split, hsplit, vsplit, tile
from _np_more import flip, rot90, roll, append, delete, insert, moveaxis, diag, tril, triu, tri, meshgrid, ix_, fromfunction, logspace, geomspace
from _np_more import unravel_index, ravel_multi_index, ndindex, ndenumerate, fill_diagonal, vander, polysub
from _np_more import flatnonzero, argwhere, count_nonzero, select, compress, extract, unique, isin, intersect1d, setdiff1d, union1d, setxor1d
from _np_more import median, quantile, percentile, average, ptp, cov, corrcoef, bincount, histogram, histogram_bin_edges, histogram_density, digitize
from _np_more import nansum, nanprod, nanmean, nanvar, nanstd, nanmax, nanmin, nanmedian, nanquantile, nanpercentile, nanargmax, nanargmin, nan_to_num
from _np_more import isclose, allclose, array_equal, diff, ediff1d, gradient, trapezoid, interp, correlate, convolve
from _np_more import polyval, polyder, polyint, polyadd, polymul, outer, inner, vdot, kron, cross, apply_along_axis, vectorize
from _np_extra import finfo, iinfo, modf, heaviside, isreal, unwrap, pad, tril_indices, triu_indices, diag_indices, indices, take_along_axis
from _np_extra import put_along_axis, putmask, copyto, lexsort, trim_zeros, roots, poly, polydiv, blackman, bartlett, kaiser, i0, histogram2d, poly1d
from _np_extra import atleast_3d, dsplit, unstack, rollaxis, block, diagflat, resize, put_values as put, place_values as place, choose, piecewise, diag_indices_from, tril_indices_from
from _np_extra import triu_indices_from, float_power, nextafter, spacing, ldexp, frexp, bitwise_count, packbits, unpackbits, binary_repr, base_repr
from _np_extra import sort_complex, real_if_close, array_equiv, iscomplexobj, isrealobj, iterable, issubdtype, result_type, promote_types, can_cast
from _np_extra import errstate, seterr, geterr
from _np_einsum import einsum, tensordot, vecdot, matvec, vecmat
from _np_io import save, load, savez, savez_compressed, loadtxt, savetxt, genfromtxt, fromfile, frombuffer, fromstring, fromiter

pi = 3.141592653589793
e = 2.718281828459045
euler_gamma = 0.5772156649015329
inf = 1e999
nan = _k.NAN
True_ = True
False_ = False
little_endian = True

# np.r_[1:4, 0], np.c_[x, y], np.mgrid[0:3, 0:4], np.ogrid and np.s_[1:, ::2]
r_ = _x.RowJoiner()
c_ = _x.ColumnJoiner()
mgrid = _x.Mgrid()
ogrid = _x.Ogrid()
s_ = _x.IndexMaker()
index_exp = _x.IndexMaker()

# Element types: np.zeros(3, dtype=np.int64); float, int and bool work as well. np.float32([1, 2]) makes an array.
def _element(z, x):
    if isinstance(x, (ndarray, list, tuple)): return asarray(x).astype(_c.DType(z))
    elif isinstance(z, (float, f32)): return _k.cast(z, x)
    else: return _k.fit(z, x)
def bool_(x=False): return _element(False, x)
def bool(x=False): return _element(False, x)
def float64(x=0.0): return _element(0.0, x)
def int64(x=0): return _element(0, x)
def float32(x=0.0): return _element(f32(0), x)
def uint8(x=0): return _element(u8(0), x)
def int8(x=0): return _element(i8(0), x)
def int16(x=0): return _element(i16(0), x)
def int32(x=0): return _element(i32(0), x)
def uint16(x=0): return _element(u16(0), x)
def uint32(x=0): return _element(u32(0), x)
def uint64(x=0): return _element(u64(0), x)
def int_(x=0): return _element(0, x)
def intp(x=0): return _element(0, x)
def longlong(x=0): return _element(0, x)
def uint(x=0): return _element(u64(0), x)
def uintp(x=0): return _element(u64(0), x)
def intc(x=0): return _element(i32(0), x)
def uintc(x=0): return _element(u32(0), x)
def short(x=0): return _element(i16(0), x)
def ushort(x=0): return _element(u16(0), x)
def byte(x=0): return _element(i8(0), x)
def ubyte(x=0): return _element(u8(0), x)
def single(x=0.0): return _element(f32(0), x)
def double(x=0.0): return _element(0.0, x)
# Groups of them, for issubdtype()
generic = _x.Abstract("generic", "fiubc")
number = _x.Abstract("number", "fiuc")
integer = _x.Abstract("integer", "iu")
signedinteger = _x.Abstract("signedinteger", "i")
unsignedinteger = _x.Abstract("unsignedinteger", "u")
inexact = _x.Abstract("inexact", "fc")
floating = _x.Abstract("floating", "f")
complexfloating = _x.Abstract("complexfloating", "c")

def empty(shape: Items, dtype: Literal = float, order: str = "C"): return zeros(shape, dtype)
def empty_like(a, dtype: Literal = None): return zeros_like(a, dtype)
def concat(arrays: Items, axis=0): return concatenate(arrays, axis)
def permute_dims(a, axes): return transpose(a, axes)
def matrix_transpose(a): return swapaxes(a, -1, -2)
def broadcast_shapes(a, b): return _c.broadcast(_c.dims(a), _c.dims(b))
def broadcast_arrays(a, b):
    s = _c.broadcast(asarray(a).shape, asarray(b).shape)
    return (broadcast_to(a, s), broadcast_to(b, s))
def isscalar(x): return not isinstance(x, (ndarray, list, tuple))
def identity(n: int, dtype: Literal = float): return eye(n, None, 0, dtype)
def shape(a): return asarray(a).shape
def ndim(a) -> int: return asarray(a).ndim
def size(a, axis=None) -> int: return _c.group_size(asarray(a), axis)
def copy(a, order: str = "K"): return array(a)
def astype(x, dtype: Literal): return asarray(x).astype(dtype)
def asanyarray(a, dtype: Literal = None): return asarray(a, dtype)
def ascontiguousarray(a, dtype: Literal = None): return _c.packed(asarray(a, dtype))
def asfortranarray(a, dtype: Literal = None): return asarray(a, dtype)
def asarray_chkfinite(a):
    x = asarray(a)
    if not _c.reduce(_k.LogicalAnd(), isfinite(x)): raise ValueError("array must not contain infs or NaNs")
    return x
def fliplr(m): return flip(m, 1)
def flipud(m): return flip(m, 0)
# The elements one after another
def nditer(a):
    for v in _c.flat_copy(asarray(a)): yield v

# Functions of two values. Each one is an object that can be called and has the methods reduce, accumulate, at, outer and reduceat.
add = _u.Binary(_k.Add())
subtract = _u.Binary(_k.Sub())
multiply = _u.Binary(_k.Mul())
divide = _u.Binary(_k.Div())
true_divide = _u.Binary(_k.Div())
floor_divide = _u.Binary(_k.FloorDiv())
mod = _u.Binary(_k.Mod())
remainder = _u.Binary(_k.Mod())
fmod = _u.Binary(_k.Fmod())
maximum = _u.Binary(_k.Max())
minimum = _u.Binary(_k.Min())
fmax = _u.Binary(_k.Fmax())
fmin = _u.Binary(_k.Fmin())
arctan2 = _u.Binary(_k.Atan2())
atan2 = _u.Binary(_k.Atan2())
hypot = _u.Binary(_k.Hypot())
copysign = _u.Binary(_k.Copysign())
logaddexp = _u.Binary(_k.Logaddexp())
gcd = _u.Binary(_k.Gcd())
lcm = _u.Binary(_k.Lcm())
equal = _u.Binary(_k.Eq())
not_equal = _u.Binary(_k.Ne())
less = _u.Binary(_k.Lt())
less_equal = _u.Binary(_k.Le())
greater = _u.Binary(_k.Gt())
greater_equal = _u.Binary(_k.Ge())
logical_and = _u.Binary(_k.LogicalAnd())
logical_or = _u.Binary(_k.LogicalOr())
logical_xor = _u.Binary(_k.LogicalXor())
bitwise_and = _u.Binary(_k.And())
bitwise_or = _u.Binary(_k.Or())
bitwise_xor = _u.Binary(_k.Xor())
left_shift = _u.Binary(_k.Shl())
right_shift = _u.Binary(_k.Shr())
bitwise_left_shift = _u.Binary(_k.Shl())
bitwise_right_shift = _u.Binary(_k.Shr())
power = _u.Binary(_k.Pow())
def divmod(a, b): return (floor_divide(a, b), mod(a, b))

# Functions of one value, objects that can be called
negative = _u.Unary(_k.Neg())
absolute = _u.Unary(_k.Abs())
fabs = _u.Unary(_k.Abs())
sqrt = _u.Unary(_k.Sqrt())
cbrt = _u.Unary(_k.Cbrt())
square = _u.Unary(_k.Square())
exp = _u.Unary(_k.Exp())
exp2 = _u.Unary(_k.Exp2())
expm1 = _u.Unary(_k.Expm1())
log = _u.Unary(_k.Log())
log2 = _u.Unary(_k.Log2())
log10 = _u.Unary(_k.Log10())
log1p = _u.Unary(_k.Log1p())
sin = _u.Unary(_k.Sin())
cos = _u.Unary(_k.Cos())
tan = _u.Unary(_k.Tan())
arcsin = _u.Unary(_k.Asin())
asin = _u.Unary(_k.Asin())
arccos = _u.Unary(_k.Acos())
acos = _u.Unary(_k.Acos())
arctan = _u.Unary(_k.Atan())
atan = _u.Unary(_k.Atan())
sinh = _u.Unary(_k.Sinh())
cosh = _u.Unary(_k.Cosh())
tanh = _u.Unary(_k.Tanh())
arcsinh = _u.Unary(_k.Asinh())
asinh = _u.Unary(_k.Asinh())
arccosh = _u.Unary(_k.Acosh())
acosh = _u.Unary(_k.Acosh())
arctanh = _u.Unary(_k.Atanh())
atanh = _u.Unary(_k.Atanh())
floor = _u.Unary(_k.Floor())
ceil = _u.Unary(_k.Ceil())
trunc = _u.Unary(_k.Trunc())
rint = _u.Unary(_k.Rint())
sign = _u.Unary(_k.Sign())
signbit = _u.Unary(_k.Signbit())
reciprocal = _u.Unary(_k.Reciprocal())
invert = _u.Unary(_k.Invert())
bitwise_not = _u.Unary(_k.Invert())
bitwise_invert = _u.Unary(_k.Invert())
logical_not = _u.Unary(_k.LogicalNot())
isnan = _u.Unary(_k.IsNan())
isinf = _u.Unary(_k.IsInf())
isfinite = _u.Unary(_k.IsFinite())
def fix(a): return trunc(a)
def positive(a): return array(a)
def isposinf(a): return equal(a, inf)
def isneginf(a): return equal(a, -inf)
def iscomplex(a): return logical_not(isreal(a))
def logaddexp2(a, b): return logaddexp(_c.binary(_k.Mul(), a, 0.6931471805599453), _c.binary(_k.Mul(), b, 0.6931471805599453)) * 1.4426950408889634
def deg2rad(a): return _c.binary(_k.Mul(), _m.real_only(a), pi / 180.0)
def rad2deg(a): return _c.binary(_k.Mul(), _m.real_only(a), 180.0 / pi)
def radians(a): return deg2rad(a)
def degrees(a): return rad2deg(a)
def conj(a): return _m.plain_result(array(_c.conj(a)))
def conjugate(a): return conj(a)
def real(a): return _m.plain_result(_c.real(a))
def imag(a): return _m.plain_result(_c.imag(a))
def angle(z, deg=False):
    r = arctan2(imag(z), real(z))
    return r * (180.0 / pi if deg else 1.0)

def cumsum(a, axis=None, dtype: Literal = None, out=None): return _c.into(_c.cumsum(a, axis, dtype), out)
def cumprod(a, axis=None, dtype: Literal = None, out=None): return _c.into(_c.cumprod(a, axis, dtype), out)
def cumulative_sum(x, axis=None): return cumsum(x, axis)
def cumulative_prod(x, axis=None): return cumprod(x, axis)
def nancumsum(a, axis=None): return cumsum(_m.nan_to(a, 0.0), axis)
def nancumprod(a, axis=None): return cumprod(_m.nan_to(a, 1.0), axis)
def polyfit(x, y, deg: int, rcond: float? = None, w=None):
    # the coefficients of the polynomial closest to the points, highest power first
    v = _c.as_type(0.0, asarray(x))
    a = vander(v, deg + 1)
    b = _c.as_type(0.0, asarray(y))
    if w is None: return _fitted(a, b, rcond ?? v.size * 2.220446049250313e-16)
    else:
        k = _c.as_type(0.0, asarray(w))
        return _fitted(a * k.reshape((k.size, 1)), (b.T * k).T, rcond ?? v.size * 2.220446049250313e-16)
def _fitted(a, b, rcond: float):
    size = sqrt(_c.reduce(_c.Sum(), a * a, 0))
    c = linalg.lstsq(a / size, b, rcond)[0]
    return (c.T / size).T
def sinc(x):
    y = pi * where(equal(x, 0), 1e-20, x)
    return sin(y) / y
def hanning(M: int) -> ndarray[float, (int,)]: return ones(1) if M == 1 else 0.5 + 0.5 * cos(pi * arange(1 - M, M, 2) / (M - 1))
def hamming(M: int) -> ndarray[float, (int,)]: return ones(1) if M == 1 else 0.54 + 0.46 * cos(pi * arange(1 - M, M, 2) / (M - 1))
# sorted completely
def partition(a, kth, axis: int = -1): return sort(a, axis)
def argpartition(a, kth, axis: int = -1): return argsort(a, axis)
def dot(a, b, out=None): return _c.into(_c.dot(a, b), out)
def matmul(a, b, out=None): return _c.into(_c.matmul(a, b), out)
def trace(a, offset: int = 0): return _c.trace(a, offset)
def take(a, indices, axis=None, out=None, mode: str = "raise"): return _c.into(_c.take(a, indices, axis, mode), out)
def clip(a, a_min=None, a_max=None, out=None, min=None, max=None): return _c.into(_c.clip(a, a_min, a_max, min, max), out)
def around(a, decimals: int = 0, out=None): return _c.into(_c.around(a, decimals), out)

def mean(a, axis=None, dtype: Literal = None, out=None, keepdims: Literal = False, where=None): return _c.into(_c.mean(a, axis, dtype, keepdims, where), out)
def var(a, axis=None, dtype: Literal = None, out=None, ddof: float = 0, keepdims: Literal = False, where=None, correction: float? = None):
    return _c.into(_c.var(_c.converted(a, dtype), axis, correction ?? ddof, keepdims, where), out)
def std(a, axis=None, dtype: Literal = None, out=None, ddof: float = 0, keepdims: Literal = False, where=None, correction: float? = None):
    return _c.into(_c.std(_c.converted(a, dtype), axis, correction ?? ddof, keepdims, where), out)
def argmax(a, axis=None, out=None, keepdims: Literal = False): return _c.into(_c.argmax(a, axis, keepdims), out)
def argmin(a, axis=None, out=None, keepdims: Literal = False): return _c.into(_c.argmin(a, axis, keepdims), out)
def prod(a, axis=None, dtype: Literal = None, out=None, keepdims: Literal = False, initial=None, where=None): return _c.total(_c.Prod(), a, axis, dtype, out, keepdims, initial, where)
def amax(a, axis=None, out=None, keepdims: Literal = False, initial=None, where=None): return _c.total(_k.Max(), a, axis, None, out, keepdims, initial, where)
def amin(a, axis=None, out=None, keepdims: Literal = False, initial=None, where=None): return _c.total(_k.Min(), a, axis, None, out, keepdims, initial, where)

def get_printoptions() -> dict[str, int]: return {"precision": _f.precision, "threshold": _f.threshold, "edgeitems": _f.edgeitems, "linewidth": _f.linewidth, "suppress": 1 if _f.suppress else 0}
def set_printoptions(precision=None, threshold=None, edgeitems=None, linewidth=None, suppress=None):
    _f.set_options(precision ?? _f.precision, threshold ?? _f.threshold, edgeitems ?? _f.edgeitems, linewidth ?? _f.linewidth, suppress ?? _f.suppress)
def array2string(a, max_line_width: int? = None, precision: int? = None, suppress_small=None, separator: str = " ") -> str:
    with printoptions(precision, None, None, max_line_width, suppress_small): return _f.text(a._d, a._o, _c.ints(a.shape), _c.ints(a._s), separator, "", "")
def array_repr(a) -> str: return repr(a)
def array_str(a) -> str: return str(a)

# These names hide the built-in functions, so this part comes last and the module does not use them.
def sum(a, axis=None, dtype: Literal = None, out=None, keepdims: Literal = False, initial=None, where=None): return _c.total(_c.Sum(), a, axis, dtype, out, keepdims, initial, where)
def max(a, axis=None, out=None, keepdims: Literal = False, initial=None, where=None): return _c.total(_k.Max(), a, axis, None, out, keepdims, initial, where)
def min(a, axis=None, out=None, keepdims: Literal = False, initial=None, where=None): return _c.total(_k.Min(), a, axis, None, out, keepdims, initial, where)
def any(a, axis=None, out=None, keepdims: Literal = False, where=None): return _c.total(_k.LogicalOr(), a, axis, None, out, keepdims, None, where)
def all(a, axis=None, out=None, keepdims: Literal = False, where=None): return _c.total(_k.LogicalAnd(), a, axis, None, out, keepdims, None, where)
abs = _u.Unary(_k.Abs())
def round(a, decimals: int = 0, out=None): return _c.into(_c.around(a, decimals), out)
pow = _u.Binary(_k.Pow())
