# The array type of numpy.cyp and everything its methods need. The names that would hide built-in functions (sum, min, max, abs,
# round, any, all) have other names here; numpy.cyp gives them their own.
#
# ndarray[T, S]: T is the element type, S the type of the shape, a tuple with one int per dimension. The number of dimensions is
# therefore known at compile time, and functions on shapes are recursive templates over tuples: `isinstance(s, ((),))` asks for the
# empty tuple, `isinstance(s, tuple[int])` for one dimension. Such tests need a plain variable on the left, not a field.

from _np_kernel import *
from _np_matrix import matrix_vector, matrix_product, product_list
import _np_format as fmt
import _files

extern "string.h" def memcpy(to: ptr, from_: ptr, n: int) -> ptr threadsafe changes to
extern "math.h" def __builtin_ceil(x: float) -> float
extern "math.h" def __builtin_rint(x: float) -> float
extern "math.h" def __builtin_pow(x: float, y: float) -> float

struct ndarray[T, S]:
    _d: list[T]     # shared by all views
    _o: int         # place of the first element
    shape: S
    _s: S           # distance of neighbours along each dimension, in elements

    @property
    def ndim(self) -> int: return len(self.shape)
    @property
    def size(self) -> int: return count(self.shape)
    @property
    def dtype(self) -> DType[T]: return DType(zero_of(self._d))
    @property
    def itemsize(self) -> int: return item_size(zero_of(self._d))
    @property
    def nbytes(self) -> int: return self.size * self.itemsize
    @property
    def strides(self) -> S: return _times(self._s, self.itemsize)
    @property
    def T(self) -> ndarray[T, S]: return ndarray(self._d, self._o, turn(self.shape), turn(self._s))
    @property
    def flat(self) -> flatiter[T, S]: return flatiter(self)
    @property
    def real(self): return real(self)
    @property
    def imag(self): return imag(self)

    def __len__(self) -> int:
        s = self.shape
        if isinstance(s, ((),)): raise TypeError("len() of unsized object")
        else: return s[0]
    def __bool__(self) -> bool:
        if self.size == 1: return self._d[self._o] != zero_of(self._d)
        if self.size == 0: raise ValueError("The truth value of an empty array is ambiguous. Use `array.size > 0` to check that an array is not empty.")
        raise ValueError("The truth value of an array with more than one element is ambiguous. Use a.any() or a.all()")
    def __iter__(self):
        for i in range(self.shape[0]): yield _first(self, i)
    def __contains__(self, v) -> bool: return any_(binary(Eq(), self, v))
    def __int__(self) -> int: return int(_only_number(self))
    def __float__(self) -> float: return float(_only_number(self))
    def __str__(self) -> str: return fmt.text(self._d, self._o, ints(self.shape), ints(self._s), " ", "", "") if self.ndim > 0 else str(self._d[self._o])
    def __repr__(self) -> str: return _repr(self)

    def __getitem__(self, k):
        s = self.shape
        if isinstance(k, int): return _first(self, k)
        elif isinstance(k, tuple): return _get(self, _with_colons(k, s))
        else: return _get(self, _with_colons((k,), s))
    def __setitem__(self, k, v):
        s = self.shape
        if isinstance(k, int) and isinstance(s, tuple[int]):
            i = place(k, s[0], 0)
            self._d[self._o +% i *% self._s[0]] = _element(zero_of(self._d), v)
        elif isinstance(k, tuple): _set(self, _with_colons(k, s), v)
        else: _set(self, _with_colons((k,), s), v)

    def __add__(self, o): return binary(Add(), self, o)
    def __radd__(self, o): return binary(Add(), o, self)
    def __sub__(self, o): return binary(Sub(), self, o)
    def __rsub__(self, o): return binary(Sub(), o, self)
    def __mul__(self, o): return binary(Mul(), self, o)
    def __rmul__(self, o): return binary(Mul(), o, self)
    def __truediv__(self, o): return binary(Div(), self, o)
    def __rtruediv__(self, o): return binary(Div(), o, self)
    def __floordiv__(self, o): return binary(FloorDiv(), self, o)
    def __rfloordiv__(self, o): return binary(FloorDiv(), o, self)
    def __mod__(self, o): return binary(Mod(), self, o)
    def __rmod__(self, o): return binary(Mod(), o, self)
    def __pow__(self, o): return to_power(self, o)
    def __rpow__(self, o): return to_power(o, self)
    def __matmul__(self, o): return matmul(self, o)
    def __rmatmul__(self, o): return matmul(o, self)
    def __and__(self, o): return binary(And(), self, o)
    def __rand__(self, o): return binary(And(), o, self)
    def __or__(self, o): return binary(Or(), self, o)
    def __ror__(self, o): return binary(Or(), o, self)
    def __xor__(self, o): return binary(Xor(), self, o)
    def __rxor__(self, o): return binary(Xor(), o, self)
    def __lshift__(self, o): return binary(Shl(), self, o)
    def __rlshift__(self, o): return binary(Shl(), o, self)
    def __rshift__(self, o): return binary(Shr(), self, o)
    def __rrshift__(self, o): return binary(Shr(), o, self)
    def __neg__(self): return unary(Neg(), self)
    def __pos__(self): return self.copy()
    def __abs__(self): return unary(Abs(), self)
    def __invert__(self): return unary(Invert(), self)
    def __lt__(self, o): return binary(Lt(), self, o)
    def __le__(self, o): return binary(Le(), self, o)
    def __gt__(self, o): return binary(Gt(), self, o)
    def __ge__(self, o): return binary(Ge(), self, o)
    def __eq__(self, o): return binary(Eq(), self, o)
    def __ne__(self, o): return binary(Ne(), self, o)
    def __iadd__(self, o): return inplace(Add(), self, o)
    def __isub__(self, o): return inplace(Sub(), self, o)
    def __imul__(self, o): return inplace(Mul(), self, o)
    def __itruediv__(self, o): return inplace(Div(), self, o)
    def __ifloordiv__(self, o): return inplace(FloorDiv(), self, o)
    def __imod__(self, o): return inplace(Mod(), self, o)
    def __ipow__(self, o): return inplace(Pow(), self, o)
    def __iand__(self, o): return inplace(And(), self, o)
    def __ior__(self, o): return inplace(Or(), self, o)
    def __ixor__(self, o): return inplace(Xor(), self, o)
    def __ilshift__(self, o): return inplace(Shl(), self, o)
    def __irshift__(self, o): return inplace(Shr(), self, o)

    def __copy__(self): return self.copy()
    def __deepcopy__(self, memo): return self.copy()
    def copy(self) -> ndarray[T, S]: return ndarray(flat_copy(self), 0, self.shape, steps(self.shape))
    def astype(self, dtype: Literal, copy: bool = True):
        z = zero_by(dtype)
        return _converted(z, self)
    def tolist(self): return _nested(self._d, self._o, self.shape, self._s)
    def item(self, *index: int) -> T:
        if len(index) == self.ndim and index:
            p = self._o
            for i, n, s in zip(index, ints(self.shape), ints(self._s)): p += place(i, n, 0) * s
            return self._d[p]
        if len(index) == 1:
            if index[0] < -self.size or index[0] >= self.size: raise IndexError(f"index {index[0]} is out of bounds for size {self.size}")
            return ravel(self)[index[0]]
        if self.size != 1: raise ValueError("can only convert an array of size 1 to a Python scalar")
        return self._d[self._o]
    def fill(self, v): fill_all(self._d, self._o, self._s, fit(zero_of(self._d), v), self.shape)
    # a.reshape(2, 3) or a.reshape((2, 3)); up to six dimensions
    def reshape(self, shape: Items, n2=None, n3=None, n4=None, n5=None, n6=None):
        if n2 is None: return reshape(self, shape)
        elif n3 is None: return reshape(self, (shape, n2))
        elif n4 is None: return reshape(self, (shape, n2, n3))
        elif n5 is None: return reshape(self, (shape, n2, n3, n4))
        elif n6 is None: return reshape(self, (shape, n2, n3, n4, n5))
        else: return reshape(self, (shape, n2, n3, n4, n5, n6))
    def ravel(self) -> ndarray[T, (int,)]: return ravel(self)
    def flatten(self) -> ndarray[T, (int,)]: return ndarray(flat_copy(self), 0, (self.size,), (1,))
    def transpose(self, axes=None, *more: int): return transpose(self, axes, *more)
    def swapaxes(self, axis1: int, axis2: int) -> ndarray[T, S]: return swapaxes(self, axis1, axis2)
    def squeeze(self, axis=None): return squeeze(self, axis)
    def view(self) -> ndarray[T, S]: return self
    def sum(self, axis=None, dtype: Literal = None, out=None, keepdims: Literal = False, initial=None, where=None): return total(Sum(), self, axis, dtype, out, keepdims, initial, where)
    def prod(self, axis=None, dtype: Literal = None, out=None, keepdims: Literal = False, initial=None, where=None): return total(Prod(), self, axis, dtype, out, keepdims, initial, where)
    def max(self, axis=None, out=None, keepdims: Literal = False, initial=None, where=None): return total(Max(), self, axis, None, out, keepdims, initial, where)
    def min(self, axis=None, out=None, keepdims: Literal = False, initial=None, where=None): return total(Min(), self, axis, None, out, keepdims, initial, where)
    def any(self, axis=None, out=None, keepdims: Literal = False, where=None): return total(LogicalOr(), self, axis, None, out, keepdims, None, where)
    def all(self, axis=None, out=None, keepdims: Literal = False, where=None): return total(LogicalAnd(), self, axis, None, out, keepdims, None, where)
    def mean(self, axis=None, dtype: Literal = None, out=None, keepdims: Literal = False, where=None): return into(mean(self, axis, dtype, keepdims, where), out)
    def var(self, axis=None, dtype: Literal = None, out=None, ddof: float = 0, keepdims: Literal = False, where=None): return into(var(converted(self, dtype), axis, ddof, keepdims, where), out)
    def std(self, axis=None, dtype: Literal = None, out=None, ddof: float = 0, keepdims: Literal = False, where=None): return into(std(converted(self, dtype), axis, ddof, keepdims, where), out)
    def argmax(self, axis=None, out=None, keepdims: Literal = False): return into(argmax(self, axis, keepdims), out)
    def argmin(self, axis=None, out=None, keepdims: Literal = False): return into(argmin(self, axis, keepdims), out)
    def cumsum(self, axis=None, dtype: Literal = None, out=None): return into(cumsum(self, axis, dtype), out)
    def cumprod(self, axis=None, dtype: Literal = None, out=None): return into(cumprod(self, axis, dtype), out)
    def sort(self, axis: int = -1, kind: str = "stable"): _sort_in_place(self, axis)
    def argsort(self, axis: int = -1, kind: str = "stable"): return argsort(self, axis)
    def searchsorted(self, v, side: str = "left"): return searchsorted(self, v, side)
    def nonzero(self): return nonzero(self)
    def dot(self, b, out=None): return into(dot(self, b), out)
    def round(self, decimals: int = 0, out=None): return into(around(self, decimals), out)
    def clip(self, min=None, max=None, out=None): return into(_clip(self, min, max), out)
    def take(self, indices, axis=None, out=None, mode: str = "raise"): return into(take(self, indices, axis, mode), out)
    def repeat(self, repeats, axis=None): return repeat(self, repeats, axis)
    def diagonal(self, offset: int = 0): return diagonal(self, offset)
    def trace(self, offset: int = 0): return trace(self, offset)
    def tobytes(self, order: str = "C") -> list[u8]: return to_bytes(turned(self) if order == "F" else self)
    # The bytes of the elements, or with `sep` their texts, in a file
    def tofile(self, fid, sep: str = "", format: str = "%s"): _files.write_all(fid, sep.join([str(v) for v in flat_copy(self)]).encode() if sep else to_bytes(self))
    def compress(self, condition, axis: int): return take(self, nonzero(asarray(condition))[0], axis)
    # sorted completely
    def partition(self, kth, axis: int = -1): _sort_in_place(self, axis)
    def argpartition(self, kth, axis: int = -1): return argsort(self, axis)
    @property
    def mT(self) -> ndarray[T, S]: return swapaxes(self, -1, -2)
    @property
    def flags(self) -> Flags: return Flags(plain(self), plain(self.T))
    def conj(self) -> ndarray[T, S]: return conj(self)
    def conjugate(self) -> ndarray[T, S]: return conj(self)

# a.flags: does the array lie in memory without gaps, by rows (C) or by columns (Fortran)?
struct Flags:
    c_contiguous: bool
    f_contiguous: bool
    writeable: bool = True
    def __getitem__(self, name: str) -> bool:
        if name == "C_CONTIGUOUS" or name == "C": return self.c_contiguous
        if name == "F_CONTIGUOUS" or name == "F": return self.f_contiguous
        if name == "WRITEABLE" or name == "W": return self.writeable
        raise KeyError("Unknown flag")
def turned(a): return a.T

# a.flat: the elements one after another, also for writing
struct flatiter[T, S]:
    base: ndarray[T, S]
    def __len__(self) -> int: return self.base.size
    def __iter__(self):
        for v in flat_copy(self.base): yield v
    def __getitem__(self, k): return ndarray(flat_copy(self.base), 0, (self.base.size,), (1,))[k]
    def __setitem__(self, k, v):
        a = self.base
        x = a if plain(a) else a.copy()
        y = ravel(x)
        y[k] = v
        if x._d is not a._d: assign(a._d, a._o, a.shape, a._s, x)

# a.dtype: it can be compared, printed and given to functions as their dtype
struct DType[T]:
    _z: T
    @property
    def name(self) -> str: return dtype_name(self._z)
    @property
    def itemsize(self) -> int: return item_size(self._z)
    # "f" float, "i" int, "u" unsigned int, "b" bool, "c" complex
    @property
    def kind(self) -> str: return self.name[0]
    @property
    def str(self) -> str: return type_code(self._z)
    @property
    def char(self) -> str:
        codes = {"float64": "d", "int64": "q", "bool": "?", "float32": "f", "complex128": "D", "uint8": "B", "int8": "b", "uint16": "H", "int16": "h", "uint32": "I", "int32": "i", "uint64": "Q"}
        return codes[self.name]
    # A number as an element of this type
    def __call__(self, x) -> T: return cast(self._z, x)
    def __str__(self) -> str: return self.name
    def __repr__(self) -> str: return f"dtype('{self.name}')"
    def __eq__(self, o) -> bool:
        if isinstance(o, DType): return self.name == o.name
        elif isinstance(o, str): return self.name == o or self.str == o or self.char == o
        else: return self.name == dtype_name(o(0))
    def __ne__(self, o) -> bool: return not (self == o)
    def __hash__(self) -> int: return hash(self.name)
# The type of the elements as in the header of a .npy file, for example <f8
def type_code(z) -> str:
    n = item_size(z)
    kind = "f" if isinstance(z, (float, f32)) else "b" if isinstance(z, bool) else "c" if isinstance(z, complex128) else "u" if isinstance(z, (u8, u16, u32, u64)) else "i"
    return f"{'|' if n == 1 else '<'}{kind}{n}"
def dtype(x: Literal): return DType(zero_by(x))

def _only_number(a):
    if a.ndim > 0: raise TypeError("only 0-dimensional arrays can be converted to Python scalars")
    return a._d[a._o]

# ---------------------------------------------------------------- shapes

def count(s) -> int:
    if isinstance(s, ((),)): return 1
    elif isinstance(s, tuple[int]): return s[0]
    else: return s[0] * count(s[1:])
# Distances of an array whose elements lie one after another
def steps(s):
    if isinstance(s, ((),)): return ()
    elif isinstance(s, tuple[int]): return (1,)
    else:
        r = steps(s[1:])
        return (r[0] *% s[1],) + r
# The number of elements when they lie one after another, else -1
def _tail(s, t) -> int:
    if isinstance(s, ((),)): return 1
    else:
        r = _tail(s[1:], t[1:])
        if r < 0 or (t[0] != r and s[0] != 1): return -1
        return r *% s[0]
def plain(a) -> bool: return lies(a.shape, a._s)
# Do the elements of an array with this shape and these distances lie one after another?
def lies(s, t) -> bool: return _tail(s, t) >= 0
def ints(s) -> list[int]:
    if isinstance(s, ((),)): return []
    else: return [x for x in s]
def _times(s, k: int):
    if isinstance(s, ((),)): return ()
    else: return (s[0] * k,) + _times(s[1:], k)
def turn(s):
    if isinstance(s, ((),)): return ()
    else: return turn(s[1:]) + (s[0],)
def _fill(r, v: int):
    if isinstance(r, ((),)): return ()
    else: return (v,) + _fill(r[1:], v)
# The first dimensions of t, as many as it has more than s
def _more(s, t):
    if isinstance(s, ((),)): return t
    elif isinstance(t, ((),)): return ()
    else: return _more(s[1:], t[1:])
def pick(s, k: int) -> int:
    if isinstance(s, ((),)): raise IndexError("no such axis")
    else: return s[0] if k == 0 else pick(s[1:], k - 1)
# Without number k
def drop(s, k: int):
    if isinstance(s, tuple[int]): return ()
    else: return s[1:] if k == 0 else (s[0],) + drop(s[1:], k - 1)
# With v in front of number k
def insert_dim(s, k: int, v: int):
    if isinstance(s, ((),)): return (v,)
    else: return (v,) + s if k == 0 else (s[0],) + insert_dim(s[1:], k - 1, v)
def put(s, k: int, v: int):
    if isinstance(s, ((),)): return ()
    else: return (v,) + s[1:] if k == 0 else (s[0],) + put(s[1:], k - 1, v)
def shape_text(s) -> str: return str(s).replace(" ", "")
def same[T](x: T, y):
    if isinstance(y, T): return Yes()
    else: return No()

def axis_of(axis: int, n: int, name: str = "") -> int:
    if axis < -n or axis >= n: raise ValueError(f"{name}axis {axis} is out of bounds for array of dimension {n}")
    return axis + n if axis < 0 else axis
def place(i: int, n: int, axis: int) -> int:
    j = i + n if i < 0 else i
    if j < 0 or j >= n: raise IndexError(f"index {i} is out of bounds for axis {axis} with size {n}")
    return j
def dims(shape):
    if isinstance(shape, int): return dims((shape,))
    elif isinstance(shape, vartuple): __error("the number of dimensions has to be known while compiling: write the sizes as (2, n), or reshape the array with (n, -1)")
    elif isinstance(shape, tuple):
        for n in shape:
            if n < 0: raise ValueError("negative dimensions are not allowed")
        return shape
    else:
        shape_has_to_be_a_tuple: (int,) = shape         # an error at compile time: the length of a list is not part of its type
        return shape_has_to_be_a_tuple

def _join(s, t, s0, t0):
    if isinstance(s, ((),)): return ()
    else:
        if s[0] != t[0] and s[0] != 1 and t[0] != 1: raise ValueError(f"operands could not be broadcast together with shapes {shape_text(s0)} {shape_text(t0)} ")
        return (t[0] if s[0] == 1 else s[0],) + _join(s[1:], t[1:], s0, t0)
def broadcast(s, t):
    if isinstance(s, tuple[int]) and isinstance(t, tuple[int]):
        if s[0] == t[0]: return s
    return _join(_fill(_more(s, t), 1) + s, _fill(_more(t, s), 1) + t, s, t)
# Distances of an array of shape s when it is repeated to the shape of `full`
def _stretch(s, t, full):
    if isinstance(s, ((),)): return ()
    else: return (0 if s[0] == 1 else t[0],) + _stretch(s[1:], t[1:], full[1:])
# The distances of a new array of shape `full` that is calculated from others, given by their distances for this shape (0 where they are repeated): as in
# NumPy the axes keep the order in memory that the operands have. An axis stands before another one when no operand says that it lies further inside;
# when they do not agree, the order of the rows wins. This is the insertion sort of NumPy's iterator, from the innermost axis on.
def layout(full, parts: list[list[int]]):
    s = ints(full)
    d = [1] * len(s)
    k = 1
    for a in memory_order(len(s), parts):
        d[a] = k
        k *= s[a]
    return _as_tuple(full, d, 0)
# The axes from the innermost to the outermost one
def memory_order(n: int, parts: list[list[int]]) -> list[int]:
    order = [n - 1 - k for k in range(n)]
    for i in range(1, n):
        a = order[i]
        to = i
        for j in range(i - 1, -1, -1):
            b = order[j]
            known = swap = False
            for t in parts:
                if t[a] != 0 and t[b] != 0:
                    if abs(t[b]) <= abs(t[a]): swap = False
                    elif not known: swap = True
                    known = True
            if known:
                if not swap: break
                to = j
        if to != i: order.insert(to, order.pop(i))
    return order
# The same for the result of an operation on one array, or on two
def like_one(a):
    s = steps(a.shape)
    if a._s == s: return s
    return layout(a.shape, [ints(spread(a, a.shape))])
def like_two(a, b, full):
    if plain(a) and plain(b): return steps(full)
    return layout(full, [ints(spread(a, full)), ints(spread(b, full))])
def spread(a, full):
    r = _more(a.shape, full)
    return _stretch(_fill(r, 1) + a.shape, _fill(r, 0) + a._s, full)

# ---------------------------------------------------------------- copying

def copy_all(z, out, o: int, so, x, p: int, sx, shape):
    if isinstance(shape, ((),)): out[o] = cast(z, x[p])
    elif isinstance(shape, tuple[int]):
        zx = zero_of(x)
        m = same(z, zx)
        if isinstance(m, Yes): copy_row(out, o, so[0], x, p, sx[0], shape[0])
        elif so[0] == 1: cast_row(z, out, o, x, p, sx[0], shape[0])
        else:
            for i in range(shape[0]): out[o +% i *% so[0]] = cast(z, x[p +% i *% sx[0]])
    else:
        for i in range(shape[0]): copy_all(z, out, o + i * so[0], so[1:], x, p + i * sx[0], sx[1:], shape[1:])
def fill_all(out, o: int, so, v, shape):
    if isinstance(shape, ((),)): out[o] = v
    elif isinstance(shape, tuple[int]): fill_row(out, o, so[0], v, shape[0])
    else:
        for i in range(shape[0]): fill_all(out, o + i * so[0], so[1:], v, shape[1:])
# The elements one after another in a new list
def flat_copy(a):
    n = _tail(a.shape, a._s)
    if n >= 0: return a._d[a._o:a._o + n]
    return flat_cast(zero_of(a._d), a)
def flat_cast(z, a):
    n = _tail(a.shape, a._s)
    out = new(count(a.shape), z)
    if n >= 0:
        zx = zero_of(a._d)
        m = same(z, zx)
        if isinstance(m, Yes): copy_row(out, 0, 1, a._d, a._o, 1, n)
        else: cast_row(z, out, 0, a._d, a._o, 1, n)
    else: copy_all(z, out, 0, steps(a.shape), a._d, a._o, a._s, a.shape)
    return out
# a itself, or a converted copy
def as_type(z, a):
    zx = zero_of(a._d)
    m = same(z, zx)
    if isinstance(m, Yes): return a
    elif isinstance(zx, complex128) and not isinstance(z, bool): return float(zx)      # an error: only astype() drops the imaginary parts
    else: return _converted(z, a)
# A new array with elements of the type of z, in the same order in memory
def _converted(z, a):
    if plain(a): return ndarray(flat_cast(z, a), 0, a.shape, steps(a.shape))
    so = like_one(a)
    out = new(count(a.shape), z)
    if so == a._s: cast_row(z, out, 0, a._d, a._o, 1, len(out))
    else: copy_all(z, out, 0, so, a._d, a._o, a._s, a.shape)
    return ndarray(out, 0, a.shape, so)
# a itself, or a copy whose elements lie one after another
def packed(a): return a if plain(a) else a.copy()
def fresh(out, shape): return ndarray(out, 0, shape, steps(shape))

def _nested(x, p: int, shape, strides):
    # the numbers as int, float, bool or complex128
    if isinstance(shape, ((),)): return plain_number(x[p])
    elif isinstance(shape, tuple[int]): return [plain_number(x[p +% i *% strides[0]]) for i in range(shape[0])]
    else: return [_nested(x, p + i * strides[0], shape[1:], strides[1:]) for i in range(shape[0])]

# The elements in the order of the rows as bytes, little-endian
def to_bytes(a) -> list[u8]:
    # in the order of the rows, little-endian
    z = zero_of(a._d)
    v = flat_copy(a)
    if isinstance(z, complex128): return _raw([part for x in v for part in (x.real, x.imag)], 8)
    else: return _raw(v, item_size(z))
def _raw(v, size: int) -> list[u8]:
    out = bytes(len(v) * size)
    if v: memcpy(out, v, len(out))
    return out
def plain_number(v):
    if isinstance(v, f32): return float(v)
    elif isinstance(v, (u8, i8, u16, i16, u32, i32)): return int(v)
    else: return v
def _repr(a) -> str:
    s = fmt.text(a._d, a._o, ints(a.shape), ints(a._s), ", ", "array(", ")")
    extra: list[str] = []
    n = a.size
    if (n == 0 and (a.ndim != 1)) or n > fmt.threshold: extra.append(f"shape={a.shape}")
    name = dtype_name(zero_of(a._d))
    if n == 0 or name not in ["float64", "int64", "bool", "complex128"]: extra.append(f"dtype={name}")
    if not extra: return f"array({s})"
    s = f"array({s},"
    end = ", ".join(extra) + ")"
    return s + ("\n      " if len(s) - (s.rfind("\n") + 1) + len(end) + 1 > fmt.linewidth else " ") + end

# ---------------------------------------------------------------- creation

struct _NewAxis: pass
newaxis = _NewAxis()

# Is it a list of numbers, not of lists?
def _is_flat(x):
    if isinstance(x, (list[float], list[int], list[bool], list[f32], list[u8], list[complex128], list[i32], list[u32], list[i8], list[u16], list[i16], list[u64])): return Yes()
    else: return No()
def _shape_of(x):
    if isinstance(x, ndarray): return x.shape
    elif isinstance(x, list):
        flat = _is_flat(x)
        if isinstance(flat, Yes): return (len(x),)
        else:
            if not x: raise ValueError("the shape of an empty list of lists is unknown: use np.zeros((0, 0))")
            r = _shape_of(x[0])
            for y in x:
                if _shape_of(y) != r: raise ValueError(f"setting an array element with a sequence. The requested array has an inhomogeneous shape after 1 dimensions. The detected shape was ({len(x)},) + inhomogeneous part.")
            return (len(x),) + r
    elif isinstance(x, tuple):
        r = _shape_of(x[0])
        for y in x:
            if _shape_of(y) != r: raise ValueError(f"setting an array element with a sequence. The requested array has an inhomogeneous shape after 1 dimensions. The detected shape was ({len(x)},) + inhomogeneous part.")
        return (len(x),) + r
    else: return ()
# An empty list for the numbers inside x
def _bucket(x):
    if isinstance(x, ndarray): return x._d[:0]
    elif isinstance(x, list):
        flat = _is_flat(x)
        if isinstance(flat, Yes): return x[:0]
        else: return _bucket(x[0])
    elif isinstance(x, tuple): return _bucket([y for y in x])
    else: return [x][:0]
def _pour(x, out):
    if isinstance(x, ndarray): out.extend(flat_copy(x))
    elif isinstance(x, list):
        flat = _is_flat(x)
        if isinstance(flat, Yes): out.extend(x)
        else:
            for y in x: _pour(y, out)
    elif isinstance(x, tuple): _pour([y for y in x], out)
    else: out.append(x)

def array(x, dtype: Literal = None, copy: bool = True, order: str = "K", ndmin: Literal = 0):
    if ndmin == 1:
        a = array(x, dtype)
        if isinstance(a.shape, ((),)): return a.reshape((1,))
        else: return a
    elif ndmin == 2:
        a = array(x, dtype)
        if isinstance(a.shape, ((),)): return a.reshape((1, 1))
        elif isinstance(a.shape, tuple[int]): return a.reshape((1, a.size))
        else: return a
    elif ndmin != 0: __error("ndmin may be 0, 1 or 2")
    elif dtype is None:
        if isinstance(x, ndarray): return _converted(zero_of(x._d), x)      # the order in memory stays; x.copy() has the order of the rows
        elif isinstance(x, list):
            flat = _is_flat(x)
            if isinstance(flat, Yes): return ndarray(x[:], 0, (len(x),), (1,))
            else: return _collect(x)
        else: return _collect(x)
    else: return array(x).astype(dtype)
def _collect(x):
    shape = _shape_of(x)
    out = _bucket(x)
    _pour(x, out)
    return fresh(out, shape)
def asarray(x, dtype: Literal = None):
    if x is None: _none_given()
    elif dtype is None:
        if isinstance(x, ndarray): return x
        else: return array(x)
    else: return as_type(zero_by(dtype), asarray(x))
def zeros(shape: Items, dtype: Literal = float, order: str = "C"):
    s = dims(shape)
    return ndarray(new(count(s), zero_by(dtype)), 0, s, steps(s))
def full(shape: Items, fill_value, dtype: Literal = None, order: str = "C"):
    s = dims(shape)
    if dtype is None: return ndarray([fill_value] * count(s), 0, s, steps(s))
    else: return ndarray([cast(zero_by(dtype), fill_value)] * count(s), 0, s, steps(s))
def ones(shape: Items, dtype: Literal = float, order: str = "C"): return full(shape, one_like(zero_by(dtype)))
def zeros_like(a, dtype: Literal = None):
    if not isinstance(a, ndarray): return zeros_like(array(a), dtype)
    elif dtype is None: return ndarray(new(a.size, zero_of(a._d)), 0, a.shape, like_one(a))
    else: return ndarray(zeros(a.shape, dtype)._d, 0, a.shape, like_one(a))
def full_like(a, fill_value, dtype: Literal = None):
    if not isinstance(a, ndarray): return full_like(array(a), fill_value, dtype)
    elif dtype is None: return ndarray(full(a.shape, cast(zero_of(a._d), fill_value))._d, 0, a.shape, like_one(a))
    else: return ndarray(full(a.shape, fill_value, dtype)._d, 0, a.shape, like_one(a))
def ones_like(a, dtype: Literal = None):
    if not isinstance(a, ndarray): return ones_like(array(a), dtype)
    elif dtype is None: return ndarray(full(a.shape, one_like(zero_of(a._d)))._d, 0, a.shape, like_one(a))
    else: return ndarray(ones(a.shape, dtype)._d, 0, a.shape, like_one(a))
def arange(start, stop=None, step=None, dtype: Literal = None):
    if stop is None: return arange(cast(start, 0), start, step, dtype)
    elif step is None: return arange(start, stop, 1, dtype)
    elif dtype is not None: return arange(start, stop, step).astype(dtype)
    elif isinstance(start, int) and isinstance(stop, int) and isinstance(step, int):
        if step == 0: raise ZeroDivisionError("division by zero")
        n = max((stop - start + step - (1 if step > 0 else -1)) // step, 0)
        out = [0] * n
        for i in range(n): out[i] = start +% i *% step
        return ndarray(out, 0, (n,), (1,))
    else:
        a, b, c = float(start), float(stop), float(step)
        if c == 0.0: raise ZeroDivisionError("float division by zero")
        n = max(int(__builtin_ceil((b - a) / c)), 0)
        d = a + c - a
        out = [0.0] * n
        for i in range(n): out[i] = a + i * d
        return ndarray(out, 0, (n,), (1,))
def linspace(start, stop, num: int = 50, endpoint: bool = True, retstep: Literal = False, dtype: Literal = None):
    r = _linspace(float(start), float(stop), num, endpoint)
    parts = num - 1 if endpoint else num
    if retstep: return (converted(r, dtype), (float(stop) - float(start)) / parts if parts > 0 else NAN)
    else: return converted(r, dtype)
def _linspace(a: float, b: float, num: int, endpoint: bool) -> ndarray[float, (int,)]:
    if num < 0: raise ValueError(f"Number of samples, {num}, must be non-negative.")
    parts = num - 1 if endpoint else num
    d = b - a
    step = d / parts if parts > 0 else 0.0
    out = [0.0] * num
    if parts > 0 and step == 0.0:
        for i in range(num): out[i] = i / parts * d + a
    elif parts > 0:
        for i in range(num): out[i] = i * step + a
    else:
        for i in range(num): out[i] = i * d + a
    if endpoint and num > 1: out[num - 1] = b
    return ndarray(out, 0, (num,), (1,))
def eye(N: int, M: int? = None, k: int = 0, dtype: Literal = float):
    n = N
    w = M ?? N
    a = zeros((n, w), dtype)
    for i in range(max(0, -k), min(n, w - k)): a._d[i * w + i + k] = one_like(zero_by(dtype))
    return a

# ---------------------------------------------------------------- operations

struct Sum: pass
struct Prod: pass

def _none_given() -> Never: raise TypeError("unsupported operand type(s) for an operation of numpy: 'NoneType'")
def binary(op, a, b):
    if a is None or b is None: _none_given()            # a variable or field that may be None
    elif isinstance(a, str) or isinstance(b, str): raise TypeError("arrays do not work with texts")
    elif isinstance(a, ndarray):
        if isinstance(b, ndarray): return _two(op, a, b)
        elif isinstance(b, (list, tuple)): return _two(op, a, array(b))
        else: return _with_number(op, a, b)
    elif isinstance(a, (list, tuple)): return binary(op, array(a), b)
    elif isinstance(b, ndarray): return _number_with(op, a, b)
    elif isinstance(b, (list, tuple)): return binary(op, a, array(b))
    else:
        c = operand(op, common(a, b))
        return apply(op, c, cast(c, a), cast(c, b))

def _two(op, a, b):
    c = operand(op, common(zero_of(a._d), zero_of(b._d)))
    x = as_type(c, a)
    y = as_type(c, b)
    s = x.shape
    t = y.shape
    m = same(s, t)
    if isinstance(s, ((),)) and isinstance(t, ((),)): return apply(op, c, x._d[x._o], y._d[y._o])
    elif isinstance(m, Yes):
        if s == t:
            n = _tail(s, x._s)
            if n >= 0 and _tail(t, y._s) >= 0:
                out = unset(n, result(op, c))
                if n < 3000 or not pair_parallel(op, c, out, x._d, x._o, 1, y._d, y._o, 1, n): pair_row(op, c, out, 0, x._d, x._o, y._d, y._o, n)
                return ndarray(out, 0, s, steps(s))
            if x._s == y._s and _dense(ints(s), ints(x._s)):
                out = unset(count(s), result(op, c))
                pair_row(op, c, out, 0, x._d, x._o, y._d, y._o, len(out))
                return ndarray(out, 0, s, like_one(x))
    full = broadcast(s, t)
    so = like_two(x, y, full)
    out = unset(count(full), result(op, c))
    sx, sy = spread(x, full), spread(y, full)
    # (columns that lie one after another are gone through as rows)
    if so[len(so) - 1] != 1 and lies(turn(full), turn(so)): pair_all(op, c, out, 0, turn(so), x._d, x._o, turn(sx), y._d, y._o, turn(sy), turn(full))
    else: pair_all(op, c, out, 0, so, x._d, x._o, sx, y._d, y._o, sy, full)
    return ndarray(out, 0, full, so)
def _with_number(op, a, b):
    z = zero_of(a._d)
    if isinstance(b, int) and isinstance(op, (Lt, Le, Gt, Ge, Eq, Ne)) and isinstance(z, (u8, i8, u16, i16, u32, i32, u64)):
        # no element can be b: every one gives the same answer as 0
        if not fits(z, b): return _with_number(op, ndarray(new(a.size, 0), 0, a.shape, steps(a.shape)), b)
    c = operand(op, common_weak(z, b))
    x = as_type(c, a)
    y = fit(c, b)
    s = x.shape
    if isinstance(s, ((),)): return apply(op, c, x._d[x._o], y)
    n = _tail(x.shape, x._s)
    if n >= 0 and n <= 16:
        out = unset(n, result(op, c))
        for i in range(n): out[i] = apply(op, c, x._d[x._o +% i], y)
        return ndarray(out, 0, x.shape, steps(x.shape))
    if n < 0 and like_one(x) != x._s: x = _compact(x)
    m = count(x.shape)
    out = unset(m, result(op, c))
    if m < 3000 or not pair_parallel(op, c, out, x._d, x._o, 1, [y], 0, 0, m): pair_strided(op, c, out, 0, 1, x._d, x._o, 1, [y], 0, 0, m)
    return ndarray(out, 0, x.shape, like_one(x))
def _number_with(op, a, b):
    if isinstance(op, (Add, Mul, And, Or, Xor, Eq, Ne)): return _with_number(op, b, a)
    elif isinstance(op, Lt): return _with_number(Gt(), b, a)
    elif isinstance(op, Le): return _with_number(Ge(), b, a)
    elif isinstance(op, Gt): return _with_number(Lt(), b, a)
    elif isinstance(op, Ge): return _with_number(Le(), b, a)
    else:
        c = operand(op, common_weak(zero_of(b._d), a))
        x = fit(c, a)
        y = _compact(as_type(c, b))
        s = y.shape
        if isinstance(s, ((),)): return apply(op, c, x, y._d[y._o])
        n = count(y.shape)
        out = unset(n, result(op, c))
        if n < 3000 or not pair_parallel(op, c, out, [x], 0, 0, y._d, y._o, 1, n): pair_strided(op, c, out, 0, 1, [x], 0, 0, y._d, y._o, 1, n)
        return ndarray(out, 0, y.shape, like_one(y))
# The array itself when its elements lie without gaps, or a copy without gaps in the same order in memory
def _compact(a):
    to = like_one(a)
    if plain(a) or to == a._s: return a
    z = zero_of(a._d)
    out = new(count(a.shape), z)
    copy_all(z, out, 0, to, a._d, a._o, a._s, a.shape)
    return ndarray(out, 0, a.shape, to)
# The numbers of the list as a tuple of the same type as `s`
def as_shape(s, xs: list[int]): return _as_tuple(s, xs, 0)
def _as_tuple(s, xs: list[int], k: int):
    if isinstance(s, ((),)): return ()
    else: return (xs[k],) + _as_tuple(s[1:], xs, k + 1)
# Do the elements fill one piece of memory, in some order of the dimensions?
def _dense(s: list[int], t: list[int]) -> bool:
    need = 1
    left = [i for i in range(len(s)) if s[i] != 1]
    while left:
        k = -1
        for i in left:
            if t[i] == need: k = i
        if k < 0: return False
        need *= s[k]
        left.remove(k)
    return True

def _broadcast_into(s, t):
    try: return broadcast(s, t)
    except ValueError as e: raise ValueError(f"{e.message}{shape_text(s)} ")
def _no_cast(op, c, z):
    if isinstance(op, (And, Or, Xor, Shl, Shr)) and isinstance(c, (float, f32, complex128)): raise TypeError(f"ufunc '{_ufunc_name(op)}' not supported for the input types, and the inputs could not be safely coerced to any supported types according to the casting rule ''safe''")
    raise UFuncTypeError(f"Cannot cast ufunc '{_ufunc_name(op)}' output from dtype('{dtype_name(c)}') to dtype('{dtype_name(z)}') with casting rule 'same_kind'")
def _ufunc_name(op) -> str:
    names = {"Fmod": "fmod", "Add": "add", "Sub": "subtract", "Mul": "multiply", "Div": "divide", "FloorDiv": "floor_divide", "Mod": "remainder", "Pow": "power", "And": "bitwise_and", "Or": "bitwise_or", "Xor": "bitwise_xor", "Shl": "left_shift", "Shr": "right_shift"}
    return names[type(op)]
# a op= b
def inplace(op, a, b):
    if isinstance(b, (list, tuple)): return inplace(op, a, array(b))
    else:
        z = zero_of(a._d)
        if isinstance(b, ndarray):
            c = operand(op, common(z, zero_of(b._d)))
            m = same(z, c)
            if isinstance(m, Yes):
                full = _broadcast_into(a.shape, b.shape)
                w = same(a.shape, full)
                if isinstance(w, Yes):
                    if full != a.shape: raise ValueError(f"non-broadcastable output operand with shape {shape_text(a.shape)} doesn't match the broadcast shape {shape_text(full)}")
                    y = as_type(c, b)
                    t = spread(y, full)
                    if y._d is a._d and (a._o != y._o or a._s != t):
                        # the operand would be changed while it is read
                        y = y.copy()
                        t = spread(y, full)
                    n = _tail(a.shape, a._s)
                    if n >= 0 and t == a._s:
                        if n < 3000 or not inplace_parallel(op, z, a._d, a._o, y._d, y._o, 1, n): pair_row(op, z, a._d, a._o, a._d, a._o, y._d, y._o, n)
                    else: pair_all(op, z, a._d, a._o, a._s, a._d, a._o, a._s, y._d, y._o, t, a.shape)
                else: raise ValueError(f"non-broadcastable output operand with shape {shape_text(a.shape)} doesn't match the broadcast shape {shape_text(full)}")
            elif _kind_rank(c) <= _kind_rank(z) and not isinstance(z, bool): _inplace_as(op, c, a, b)
            else: _no_cast(op, c, z)
        else:
            c = operand(op, common_weak(z, b))
            m = same(z, c)
            if isinstance(m, Yes):
                n = _tail(a.shape, a._s)
                if n >= 0:
                    v = [fit(z, b)]
                    if n < 3000 or not inplace_parallel(op, z, a._d, a._o, v, 0, 0, n): pair_strided(op, z, a._d, a._o, 1, a._d, a._o, 1, v, 0, 0, n)
                else: pair_all(op, z, a._d, a._o, a._s, a._d, a._o, a._s, [fit(z, b)], 0, _fill(a.shape, 0), a.shape)
            else: _no_cast(op, c, z)
        return a
def _inplace_as(op, c, a, b):
    full = _broadcast_into(a.shape, b.shape)
    w = same(a.shape, full)
    if isinstance(w, Yes):
        if full != a.shape: raise ValueError(f"non-broadcastable output operand with shape {shape_text(a.shape)} doesn't match the broadcast shape {shape_text(full)}")
        assign(a._d, a._o, a.shape, a._s, as_type(zero_of(a._d), binary(op, as_type(c, a), as_type(c, b))))
    else: raise ValueError(f"non-broadcastable output operand with shape {shape_text(a.shape)} doesn't match the broadcast shape {shape_text(full)}")

def unary(op, a):
    if a is None: _none_given()
    elif isinstance(a, ndarray):
        c = operand1(op, zero_of(a._d))
        x = as_type(c, a)
        s = x.shape
        if isinstance(s, ((),)): return apply1(op, c, x._d[x._o])
        x = _compact(x)
        n = count(x.shape)
        out = unset(n, result1(op, c))
        if n < 3000 or not one_parallel(op, c, out, x._d, x._o, n): one_row(op, c, out, 0, x._d, x._o, n)
        return ndarray(out, 0, x.shape, like_one(x))
    elif isinstance(a, (list, tuple)): return unary(op, array(a))
    else:
        c = operand1(op, a)
        return apply1(op, c, cast(c, a))

def to_power(a, b):
    if isinstance(a, ndarray) and isinstance(b, (int, float)):
        z = zero_of(a._d)
        if isinstance(z, complex128): return binary(Mul(), a, a) if b == 2 else binary(Pow(), a, b)
        elif isinstance(z, bool): return to_power(as_type(0, a), b)
        else:
            if b == 2: return binary(Mul(), a, a) if isinstance(b, int) else unary(Square(), as_type(common_weak(z, b), a))
            c = common_weak(z, b)
            if isinstance(c, float):
                x = as_type(c, a)
                if b == 0.5: return unary(Sqrt(), x)
                if b == 1: return x.copy()
                if b == -1: return unary(Reciprocal(), x)
            return binary(Pow(), a, b)
    else: return binary(Pow(), a, b)

# ---------------------------------------------------------------- indexing

def _first(a, i: int):
    s = a.shape
    t = a._s
    p = a._o +% place(i, s[0], 0) *% t[0]
    if isinstance(s, tuple[int]): return a._d[p]
    else: return ndarray(a._d, p, s[1:], t[1:])

# An index with `...`: it stands for one `:` per dimension that the others leave
def _with_colons(k, s):
    if isinstance(k, ((),)): return k
    else:
        k0 = k[0]
        if isinstance(k0, EllipsisType): return _colons(_unused(k[1:], s)) + k[1:]
        elif isinstance(k0, (int, slice, list, ndarray, tuple)):
            if isinstance(s, ((),)): return k
            else: return (k0,) + _with_colons(k[1:], s[1:])
        else: return (k0,) + _with_colons(k[1:], s)
def _colons(s):
    if isinstance(s, ((),)): return ()
    else: return (slice(None, None, None),) + _colons(s[1:])
def _unused(k, s):
    if isinstance(k, ((),)): return s
    elif isinstance(s, ((),)): return s
    else:
        k0 = k[0]
        if isinstance(k0, (int, slice, list, ndarray, tuple)): return _unused(k[1:], s[1:])
        else: return _unused(k[1:], s)

# Does the index contain an array, a list or a mask?
def _fancy(k):
    if isinstance(k, ((),)): return No()
    else:
        k0 = k[0]
        if isinstance(k0, (list, ndarray)): return Yes()
        elif isinstance(k0, tuple): return Yes()
        else: return _fancy(k[1:])
# Place, shape and distances of a[k] for ints, slices and None
def _view(k, s, t, p: int, axis: int):
    if isinstance(k, ((),)): return (p, s, t)
    else:
        k0 = k[0]
        if isinstance(k0, int): return _view(k[1:], s[1:], t[1:], p +% place(k0, s[0], axis) *% t[0], axis + 1)
        elif isinstance(k0, slice):
            a, step, n = k0._places(s[0])
            q, u, v = _view(k[1:], s[1:], t[1:], p +% (a *% t[0] if n > 0 else 0), axis + 1)
            return (q, (n,) + u, (step *% t[0] if n > 0 else t[0],) + v)
        elif isinstance(k0, (float, str, bool)): raise IndexError("only integers, slices (`:`), ellipsis (`...`), numpy.newaxis (`None`) and integer or boolean arrays are valid indices")
        else:
            q, u, v = _view(k[1:], s, t, p, axis)
            return (q, (1,) + u, (0,) + v)
# More indices than dimensions, or an index of a type that is none? Functions that always raise are errors at compile time.
def _too_many(k, s):
    if isinstance(k, ((),)): return No()
    else:
        k0 = k[0]
        if isinstance(k0, (str, float)): return Yes()
        elif isinstance(k0, (int, bool, slice, list, ndarray, tuple)):
            if isinstance(s, ((),)): return Yes()
            else: return _too_many(k[1:], s[1:])
        else: return _too_many(k[1:], s)
def _get(a, k):
    f = _fancy(k)
    bad = _too_many(k, a.shape)
    if isinstance(bad, Yes): raise IndexError(f"too many indices for array, or an index that is not an int, slice or array: array is {a.ndim}-dimensional")
    elif isinstance(f, Yes):
        rest = k[1:]
        if isinstance(rest, ((),)): return _get_one(a, k[0])
        else: return _get_many(a, k)
    else:
        p, s, t = _view(k, a.shape, a._s, a._o, 0)
        if isinstance(s, ((),)): return a._d[p]
        else: return ndarray(a._d, p, s, t)
def _element(z, v):
    if isinstance(v, ndarray):
        if v.ndim > 0: raise ValueError("setting an array element with a sequence.")
        return cast(z, v.item())
    else: return fit(z, v)
def _set(a, k, v):
    f = _fancy(k)
    if isinstance(f, Yes): _set_many(a, k, v)
    else:
        p, s, t = _view(k, a.shape, a._s, a._o, 0)
        assign(a._d, p, s, t, v)
# d[p...] = v for a view given by its shape and distances
def assign(d, p: int, s, t, v):
    z = zero_of(d)
    if isinstance(v, (list, tuple)): assign(d, p, s, t, array(v))
    elif isinstance(v, ndarray):
        if isinstance(s, ((),)): d[p] = _element(z, v)
        else:
            alike = same(v.shape, s)
            if isinstance(alike, Yes):
                # a[k] += b changes the part in place and then stores it where it is
                if _same_list(v._d, d) and v._o == p and v.shape == s and v._s == t: return
            x = v.copy() if _same_list(v._d, d) else v
            r = _trim(x, s)
            u = r.shape
            full = _join_to(s, _fill(_more(u, s), 1) + u, s, u)
            copy_all(z, d, p, t, r._d, r._o, spread(r, s), s)
    else: fill_all(d, p, t, fit(z, v), s)
def _same_list[T](x: list[T], y) -> bool:
    if isinstance(y, list[T]): return x is y
    else: return False
# Without leading dimensions of size 1 that s does not have
def _trim(x, s):
    e = _more(s, x.shape)
    if isinstance(e, ((),)): return x
    else:
        if x.shape[0] != 1: raise ValueError(f"could not broadcast input array from shape {shape_text(x.shape)} into shape {shape_text(s)}")
        return _trim(ndarray(x._d, x._o, x.shape[1:], x._s[1:]), s)
def _join_to(s, u, s0, u0) -> bool:
    if isinstance(s, ((),)): return True
    else:
        if u[0] != s[0] and u[0] != 1: raise ValueError(f"could not broadcast input array from shape {shape_text(u0)} into shape {shape_text(s0)}")
        return _join_to(s[1:], u[1:], s0, u0)

# a[mask] and a[array of numbers]
def _get_one(a, k):
    if isinstance(k, (list, tuple)): return _get_one(a, array(k))
    else:
        z = zero_of(k._d)
        if isinstance(z, bool):
            m = same(a.shape, k.shape)
            if isinstance(m, Yes):
                _check_mask(a, k)
                x = packed(a)
                b = packed(k)
                n = sum_row(False, b._d, b._o, 1, b.size)
                return ndarray(_compress(x._d, x._o, b._d, b._o, b.size, n), 0, (n,), (1,))
            else:
                _check_mask(a, k)
                return _get_many(a, nonzero(k))
        elif isinstance(z, int): return _take_first(a, k)
        elif isinstance(z, (u8, u16, u32, u64, i8, i16, i32)): return _take_first(a, as_type(0, k))
        else: raise IndexError("arrays used as indices must be of integer (or boolean) type")
def _check_mask(a, k):
    s, t = ints(a.shape), ints(k.shape)
    for i in range(len(t)):
        if s[i] != t[i]: raise IndexError(f"boolean index did not match indexed array along axis {i}; size of axis is {s[i]} but size of corresponding boolean axis is {t[i]}")
def _compress(x, p: int, m: list[bool], q: int, size: int, n: int):
    out = new(n + 1, zero_of(x))    # one more, so that every step can write
    k = 0
    for i in range(size):
        out[k] = x[p +% i]
        k = k +% (1 if m[q +% i] else 0)
    return out
def _take_first(a, k):
    s = a.shape
    n = count(k.shape)
    j = packed(k)
    size = s[0]
    if isinstance(s, tuple[int]):
        out = new(n, zero_of(a._d))
        d, p, t = a._d, a._o, a._s[0]
        for i in range(n):
            v = j._d[j._o +% i]
            w = v +% size if v < 0 else v
            if w < 0 or w >= size: raise IndexError(f"index {v} is out of bounds for axis 0 with size {size}")
            out[i] = d[p +% w *% t]
        return fresh(out, k.shape)
    else:
        r = s[1:]
        one = count(r)
        out = new(n * one, zero_of(a._d))
        for i in range(n): copy_all(zero_of(a._d), out, i * one, steps(r), a._d, a._o + place(j._d[j._o + i], size, 0) * a._s[0], a._s[1:], r)
        return fresh(out, k.shape + r)

# Several index arrays, or arrays mixed with ints and slices. The arrays are broadcast together; their dimensions stand where
# the arrays stood, or first when a slice separates them.
struct _Before: pass
struct _Inside: pass
struct _After: pass
struct _Apart: pass
struct _Parts[M, P, X, R, Q]:
    mode: M
    at: int
    pre: P          # shape and distances of the dimensions in front of the arrays
    pre_s: P
    index: X        # the arrays, with size and distance of the dimension of each
    size: R
    dist: R
    axes: R
    post: Q
    post_s: Q
def _index_array(k):
    if isinstance(k, (list, tuple)): return _index_array(array(k))
    else:
        z = zero_of(k._d)
        if isinstance(z, bool): return nonzero(k)[0]
        elif isinstance(z, int): return k
        elif isinstance(z, (u8, u16, u32, u64, i8, i16, i32)): return as_type(0, k)
        else: raise IndexError("arrays used as indices must be of integer (or boolean) type")
def _enter(mode):
    if isinstance(mode, _Before): return _Inside()
    elif isinstance(mode, _After): return _Apart()
    else: return mode
def _leave(mode):
    if isinstance(mode, _Inside): return _After()
    else: return mode
def _parts(k, s, t, axis: int, mode, at: int, pre, pre_s, index, size, dist, axes, post, post_s):
    if isinstance(k, ((),)): return _Parts(mode, at, pre, pre_s, index, size, dist, axes, post + s, post_s + t)
    else:
        k0 = k[0]
        if isinstance(k0, int): return _parts(k[1:], s[1:], t[1:], axis + 1, _enter(mode), at + place(k0, s[0], axis) * t[0], pre, pre_s, index, size, dist, axes, post, post_s)
        elif isinstance(k0, slice):
            a, step, n = k0._places(s[0])
            if n > 0: at += a * t[0]
            if isinstance(mode, _Before): return _parts(k[1:], s[1:], t[1:], axis + 1, mode, at, pre + (n,), pre_s + (step * t[0],), index, size, dist, axes, post, post_s)
            else: return _parts(k[1:], s[1:], t[1:], axis + 1, _leave(mode), at, pre, pre_s, index, size, dist, axes, post + (n,), post_s + (step * t[0],))
        elif isinstance(k0, (list, ndarray, tuple)): return _parts(k[1:], s[1:], t[1:], axis + 1, _enter(mode), at, pre, pre_s, index + (_index_array(k0),), size + (s[0],), dist + (t[0],), axes + (axis,), post, post_s)
        else:
            if isinstance(mode, _Before): return _parts(k[1:], s, t, axis, mode, at, pre + (1,), pre_s + (0,), index, size, dist, axes, post, post_s)
            else: return _parts(k[1:], s, t, axis, _leave(mode), at, pre, pre_s, index, size, dist, axes, post + (1,), post_s + (0,))
def _common_shape(index):
    if isinstance(index, ((),)): return ()
    else:
        a = index[0]
        return _index_join(a.shape, _common_shape(index[1:]))
def _index_join(s, t):
    try: return broadcast(s, t)
    except ValueError: raise IndexError(f"shape mismatch: indexing arrays could not be broadcast together with shapes {shape_text(s)} {shape_text(t)} ")
def _offsets(index, size, dist, axes, full, out: list[int]):
    if isinstance(index, ((),)): return
    else:
        a = index[0]
        v = flat_copy(ndarray(a._d, a._o, full, spread(a, full)))
        n = size[0]
        for i in range(len(out)):
            j = v[i]
            if j < 0: j += n
            if j < 0 or j >= n: raise IndexError(f"index {v[i]} is out of bounds for axis {axes[0]} with size {n}")
            out[i] = out[i] +% j *% dist[0]
        _offsets(index[1:], size[1:], dist[1:], axes[1:], full, out)
def _split_index(a, k):
    r = _parts(k, a.shape, a._s, 0, _Before(), a._o, (), (), (), (), (), (), (), ())
    mode = r.mode
    if isinstance(mode, _Apart): return _Parts(mode, r.at, (), (), r.index, r.size, r.dist, r.axes, r.pre + r.post, r.pre_s + r.post_s)
    else: return r
def _get_many(a, k):
    r = _split_index(a, k)
    full = _common_shape(r.index)
    at = [0] * count(full)
    _offsets(r.index, r.size, r.dist, r.axes, full, at)
    shape = r.pre + full + r.post
    out = new(count(shape), zero_of(a._d))
    _gather(out, 0, a._d, r.at, r.pre, r.pre_s, at, r.post, r.post_s)
    return fresh(out, shape)
def _gather(out, o: int, x, p: int, pre, pre_s, at: list[int], post, post_s) -> int:
    if isinstance(pre, ((),)):
        if isinstance(post, ((),)):
            for i in range(len(at)): out[o +% i] = x[p +% at[i]]
            return o + len(at)
        else:
            n = count(post)
            for q in at:
                copy_all(zero_of(x), out, o, steps(post), x, p + q, post_s, post)
                o += n
            return o
    else:
        for i in range(pre[0]): o = _gather(out, o, x, p + i * pre_s[0], pre[1:], pre_s[1:], at, post, post_s)
        return o
def _scatter(x, p: int, pre, pre_s, at: list[int], post, post_s, v, o: int) -> int:
    if isinstance(pre, ((),)):
        n = count(post)
        for q in at:
            copy_all(zero_of(x), x, p + q, post_s, v, o, steps(post), post)
            o += n
        return o
    else:
        for i in range(pre[0]): o = _scatter(x, p + i * pre_s[0], pre[1:], pre_s[1:], at, post, post_s, v, o)
        return o
def _set_many(a, k, v):
    k0 = k[0]
    rest = k[1:]
    if isinstance(k0, ndarray) and isinstance(rest, ((),)):
        z = zero_of(k0._d)
        m = same(a.shape, k0.shape)
        if isinstance(z, bool):
            _check_mask(a, k0)
            if isinstance(m, Yes): _set_mask(a, k0, v)
            else: _set_places(a, nonzero(k0), v)
        else: _set_places(a, k, v)
    else: _set_places(a, k, v)
def _set_places(a, k, v):
    r = _split_index(a, k)
    full = _common_shape(r.index)
    at = [0] * count(full)
    shape = r.pre + full + r.post
    out = new(count(shape), zero_of(a._d))
    try: assign(out, 0, shape, steps(shape), v)
    except ValueError as e:
        if not e.message.startswith("could not"): raise
        raise ValueError(f"shape mismatch: value array of shape {shape_text(asarray(v).shape)} could not be broadcast to indexing result of shape {shape_text(shape)}")
    _offsets(r.index, r.size, r.dist, r.axes, full, at)
    _scatter(a._d, r.at, r.pre, r.pre_s, at, r.post, r.post_s, out, 0)
# a[mask] = v for a mask of the same shape
def _set_mask(a, k, v):
    zero = zero_of(a._d)
    b = packed(k)
    n = b.size
    if isinstance(v, (list, tuple)): _set_mask(a, k, array(v))
    elif isinstance(v, ndarray):
        u = as_type(zero, ravel(v))
        hits = sum_row(False, b._d, b._o, 1, n)
        if u.size != 1 and u.size != hits: raise ValueError(f"NumPy boolean array indexing assignment cannot assign {u.size} input values to the {hits} output values where the mask is true")
        at = _places(a)
        q = u._o
        for i in range(n):
            if b._d[b._o + i]:
                a._d[at[i] if at else a._o + i] = u._d[q]
                if u.size != 1: q += u._s[0]
    else:
        c = fit(zero, v)
        if plain(a): _mask_fill(a._d, a._o, b._d, b._o, n, c)
        else:
            at = _places(a)
            for i in range(n):
                if b._d[b._o + i]: a._d[at[i]] = c
def _mask_fill(x, p: int, m: list[bool], q: int, n: int, v):
    for i in range(n): x[p + i] = v if m[q + i] else x[p + i]
# Where the elements are, or an empty list when they lie one after another
def _places(a) -> list[int]:
    if plain(a): return []
    return places(a.shape, a._s, a._o)
def places(s, t, p: int) -> list[int]:
    out: list[int] = []
    _add_places(s, t, p, out)
    return out
def _add_places(s, t, p: int, out: list[int]):
    if isinstance(s, ((),)): out.append(p)
    elif isinstance(s, tuple[int]):
        for i in range(s[0]): out.append(p + i * t[0])
    else:
        for i in range(s[0]): _add_places(s[1:], t[1:], p + i * t[0], out)

# The places of the elements of a[k], and the shape of a[k]
def targets(a, k):
    alike = _fancy(k)
    if isinstance(alike, Yes):
        k0 = k[0]
        rest = k[1:]
        if isinstance(k0, ndarray) and isinstance(rest, ((),)):
            z = zero_of(k0._d)
            if isinstance(z, bool):
                _check_mask(a, k0)
                return _fancy_targets(a, nonzero(k0))
            else: return _fancy_targets(a, k)
        else: return _fancy_targets(a, k)
    else:
        p, s, t = _view(k, a.shape, a._s, a._o, 0)
        return (places(s, t, p), s)
def _fancy_targets(a, k):
    r = _split_index(a, k)
    full = _common_shape(r.index)
    at = [0] * count(full)
    _offsets(r.index, r.size, r.dist, r.axes, full, at)
    before = places(r.pre, r.pre_s, r.at)
    after = places(r.post, r.post_s, 0)
    return ([p + q + e for p in before for q in at for e in after], r.pre + full + r.post)

def nonzero(a):
    b = packed(asarray(a))
    s = ints(b.shape)
    at = [i for i in range(b.size) if b._d[b._o + i] != 0]
    return _coordinates(b.shape, steps(b.shape), at)
def _coordinates(s, t, at: list[int]):
    if isinstance(s, tuple[int]): return (fresh([i % s[0] for i in at], (len(at),)),)
    else: return (fresh([i // t[0] % s[0] for i in at], (len(at),)),) + _coordinates(s[1:], t[1:], at)

# ---------------------------------------------------------------- choosing

def where(cond, x=None, y=None):
    if x is None or y is None: return nonzero(asarray(cond))
    else:
        c = as_type(False, asarray(cond))
        a = asarray(x)
        b = asarray(y)
        if isinstance(x, (int, float, bool)):
            if isinstance(y, (int, float, bool)): return _where(c, a, b, common(x, y))
            else: return _where(c, a, b, common_weak(zero_of(b._d), x))
        elif isinstance(y, (int, float, bool)): return _where(c, a, b, common_weak(zero_of(a._d), y))
        else: return _where(c, a, b, common(zero_of(a._d), zero_of(b._d)))
def _where(c, a0, b0, t):
    z = cast(t, 0)
    a = as_type(z, a0)
    b = as_type(z, b0)
    s = _broadcast_three(c.shape, a.shape, b.shape)
    out = new(count(s), z)
    so = steps(s) if plain(a) and plain(b) and plain(c) else layout(s, [ints(spread(c, s)), ints(spread(a, s)), ints(spread(b, s))])
    _choose(out, 0, so, c._d, c._o, spread(c, s), a._d, a._o, spread(a, s), b._d, b._o, spread(b, s), s)
    return ndarray(out, 0, s, so)
def _broadcast_three(s, t, u):
    try: return broadcast(broadcast(s, t), u)
    except ValueError: raise ValueError(f"operands could not be broadcast together with shapes {shape_text(s)} {shape_text(t)} {shape_text(u)} ")
def _choose(out, o: int, so, c, i: int, si, a, p: int, sa, b, q: int, sb, shape):
    if isinstance(shape, ((),)): out[o] = a[p] if c[i] else b[q]
    elif isinstance(shape, tuple[int]):
        n = shape[0]
        # both values are read first: without a branch per element
        if si[0] == 1 and sa[0] == 1 and sb[0] == 1:
            if n >= PARALLEL_CHEAP and o == 0:
                parallel for k in range(n):
                    u = a[p + k]
                    v = b[q + k]
                    out[k] = u if c[i + k] else v
            else:
                for k in range(n):
                    u = a[p + k]
                    v = b[q + k]
                    out[o + k] = u if c[i + k] else v
        elif si[0] == 1 and sa[0] == 1 and sb[0] == 0:
            v = b[q]
            for k in range(n):
                u = a[p + k]
                out[o + k] = u if c[i + k] else v
        elif si[0] == 1 and sa[0] == 0 and sb[0] == 1:
            u = a[p]
            for k in range(n):
                v = b[q + k]
                out[o + k] = u if c[i + k] else v
        elif si[0] == 1 and sa[0] == 0 and sb[0] == 0 and so[0] == 1:
            u = a[p]
            v = b[q]
            for k in range(n): out[o + k] = u if c[i + k] else v
        else:
            for k in range(n): out[o +% k *% so[0]] = a[p +% k *% sa[0]] if c[i +% k *% si[0]] else b[q +% k *% sb[0]]
    else:
        for k in range(shape[0]): _choose(out, o + k * so[0], so[1:], c, i + k * si[0], si[1:], a, p + k * sa[0], sa[1:], b, q + k * sb[0], sb[1:], shape[1:])

# ---------------------------------------------------------------- shape changes

def ravel(x):
    a = asarray(x)
    s = a.shape
    if isinstance(s, tuple[int]): return a if a._s[0] == 1 or s[0] <= 1 else a.copy()
    else:
        n = _tail(s, a._s)
        if n >= 0: return ndarray(a._d, a._o, (n,), (1,))
        return ndarray(flat_copy(a), 0, (count(s),), (1,))
def _solve_shape(s, size: int, whole):
    if isinstance(s, ((),)): return ()
    else:
        n = s[0]
        if n == -1:
            rest = 1
            for m in whole:
                if m != -1: rest *= m
            if rest == 0 or size % rest != 0: raise ValueError(f"cannot reshape array of size {size} into shape {_unknown_text(ints(whole))}")
            n = size // rest
        return (n,) + _solve_shape(s[1:], size, whole)
def _unknown_text(s: list[int]) -> str:
    # numpy writes (-1, 4) as (4) and (4, -1) as (4,newaxis)
    k = 1 if s[0] == -1 else 0
    parts = ["newaxis" if n == -1 else str(n) for n in s[k:]]
    return "(" + ",".join(parts) + (",)" if len(parts) == 1 and k == 0 else ")")
def reshape(a, shape: Items):
    if isinstance(a, (list, tuple)): return reshape(array(a), shape)
    elif isinstance(shape, tuple): return _reshape(a, shape)
    elif isinstance(shape, ndarray) or isinstance(shape, list): return _reshape(a, dims(shape))
    else: return _reshape(a, (shape,))
def _reshape(a, shape):
    if sum([1 for n in shape if n == -1]) > 1: raise ValueError("can only specify one unknown dimension")
    size = a.size
    s = _solve_shape(shape, size, shape)
    if count(s) != size: raise ValueError(f"cannot reshape array of size {size} into shape {shape_text(shape)}")
    if plain(a): return ndarray(a._d, a._o, s, steps(s))
    return ndarray(flat_copy(a), 0, s, steps(s))
def _by_order(s, all_s, order: list[int], k: int):
    if isinstance(s, ((),)): return ()
    else: return (pick(all_s, order[k]),) + _by_order(s[1:], all_s, order, k + 1)
def transpose(x, axes=None, *more: int):
    a = asarray(x)
    if axes is None: return a.T
    elif isinstance(axes, int): return _permute(a, [axes] + list(more))
    else: return _permute(a, [x for x in axes])
def _permute(a, order: list[int]):
    n = a.ndim
    if len(order) != n: raise ValueError("axes don't match array")
    at = [axis_of(x, n) for x in order]
    if sorted(at) != list(range(n)): raise ValueError("repeated axis in transpose")
    return ndarray(a._d, a._o, _by_order(a.shape, a.shape, at, 0), _by_order(a._s, a._s, at, 0))
def swapaxes(x, axis1: int, axis2: int):
    a = asarray(x)
    order = list(range(a.ndim))
    i, j = axis_of(axis1, a.ndim, "axis1: "), axis_of(axis2, a.ndim, "axis2: ")
    order[i], order[j] = j, i
    return _permute(a, order)
def squeeze(x, axis=None):
    if axis is None: raise TypeError("squeeze() needs axis=...: the number of dimensions has to be known at compile time")
    else:
        a = asarray(x)
        k = axis_of(axis, a.ndim)
        if pick(a.shape, k) != 1: raise ValueError("cannot select an axis to squeeze out which has size not equal to one")
        return ndarray(a._d, a._o, drop(a.shape, k), drop(a._s, k))
def expand_dims(x, axis: int):
    a = asarray(x)
    k = axis_of(axis, a.ndim + 1)
    return ndarray(a._d, a._o, insert_dim(a.shape, k, 1), insert_dim(a._s, k, 0))
def broadcast_to(x, shape: Items):
    a = asarray(x)
    s = dims(shape)
    u = _fill(_more(a.shape, s), 1) + a.shape
    m = same(u, s)
    if isinstance(m, Yes):
        if not _fits(u, s): raise ValueError(f"operands could not be broadcast together with remapped shapes [original->remapped]: {shape_text(a.shape)}  and requested shape {shape_text(s)}")
        return ndarray(a._d, a._o, s, spread(a, s))
    else: raise ValueError("input operand has more dimensions than allowed by the axis remapping")
def _fits(u, s) -> bool:
    if isinstance(s, ((),)): return True
    else: return (u[0] == s[0] or u[0] == 1) and _fits(u[1:], s[1:])

# ---------------------------------------------------------------- reductions

# The type of the values that are combined
# The same for arrays of results: numbers without a sign give uint64. (The sum of a whole array is an int of the program.)
def _reduced_many(op, z):
    if isinstance(op, (Sum, Prod)) and isinstance(z, (u8, u16, u32, u64)): return u64(0)
    else: return _reduced(op, z)
def _as_result(z, v):
    if isinstance(z, u64): return cast(z, v)
    else: return v
def _reduced(op, z):
    if isinstance(op, (Sum, Prod)):
        if isinstance(z, (float, f32, complex128)): return z
        else: return 0
    elif isinstance(op, (LogicalOr, LogicalAnd)): return False
    else: return z
def _no_identity[T](op, z: T) -> T: raise ValueError(f"zero-size array to reduction operation {'maximum' if isinstance(op, Max) else 'minimum'} which has no identity")
def _identity(op, z):
    if isinstance(op, Prod): return one_like(z)
    elif isinstance(op, LogicalAnd): return True
    elif isinstance(op, (Max, Min)): return _no_identity(op, z)
    else: return z
def _step(op):
    if isinstance(op, Sum): return Add()
    elif isinstance(op, Prod): return Mul()
    else: return op
def _row(op, z, x, p: int, s: int, n: int):
    if isinstance(op, Sum): return sum_row(z, x, p, s, n)
    elif isinstance(op, Prod): return prod_row(z, x, p, s, n)
    elif isinstance(op, LogicalOr): return any_row(x, p, s, n)
    elif isinstance(op, LogicalAnd): return all_row(x, p, s, n)
    else: return extreme_row(op, z, x, p, s, n)

# The array as rows for a reduction over everything: neighbouring dimensions are joined, the closest elements come last
struct _Rows:
    at: list[int]
    step: int
    n: int
    outer: list[int]        # sizes of the joined dimensions around the rows
def _rows(s: list[int], t: list[int], p: int) -> _Rows:
    order = [i for i in range(len(s)) if s[i] != 1]
    order.sort(key=lambda i: -abs(t[i]))
    size: list[int] = []
    dist: list[int] = []
    for i in order:
        n, d = s[i], t[i]
        if size and dist[-1] == d * n:
            size[-1] *= n
            dist[-1] = d
        else:
            size.append(n)
            dist.append(d)
    if not size: return _Rows([p], 1, 1, [])
    n, d = size.pop(), dist.pop()
    at = [p]
    for k in range(len(size)): at = [q + i * dist[k] for q in at for i in range(size[k])]
    return _Rows(at, d, n, size)
def reduce_all(op, a):
    z = zero_of(a._d)
    n = _tail(a.shape, a._s)
    if n >= 0:
        if n == 0: return _identity(op, _reduced(op, z))
        return _row(op, z, a._d, a._o, 1, n)
    if a.size == 0: return _identity(op, _reduced(op, z))
    r = _rows(ints(a.shape), ints(a._s), a._o)
    if isinstance(op, Sum) and isinstance(z, (float, f32)):
        if r.n < 8192 and r.outer: return _sum_blocks(a._d, r)
    c = _reduced(op, z)
    v = _row(op, z, a._d, r.at[0], r.step, r.n)
    for i in range(1, len(r.at)): v = apply(_step(op), c, v, _row(op, z, a._d, r.at[i], r.step, r.n))
    return v

# numpy copies short rows into a buffer of 8192 numbers, as many whole rows as fit, and adds up the buffer
def _sum_blocks[T](x: list[T], r: _Rows) -> T:
    inner = 1               # rows that belong together
    k = len(r.outer)
    while k > 0 and inner * r.outer[k - 1] * r.n <= 8192:
        k -= 1
        inner *= r.outer[k]
    rows = 8192 // (inner * r.n) * inner if k > 0 else inner
    block = inner * r.outer[k - 1] if k > 0 else inner
    buffer = [T(0)] * (min(rows, len(r.at)) * r.n)
    total = T(0)
    for b in range(0, len(r.at), block):
        for i in range(b, b + block, rows):
            m = min(rows, b + block - i)
            for j in range(m): copy_row(buffer, j * r.n, 1, x, r.at[i + j], r.step, r.n)
            total += sum_float(buffer, 0, 1, m * r.n)
    return total

def _each_row(op, z, out, o: int, so, x, p: int, sx, shape, s: int, n: int):
    if isinstance(shape, tuple[int]):
        if o == 0 and so[0] == 1 and shape[0] > 3 and shape[0] * n >= PARALLEL_CHEAP:
            d = sx[0]
            c = zero_of(out)
            parallel for i in range(shape[0]): out[i] = _as_result(c, _row(op, z, x, p + i * d, s, n))
        else:
            for i in range(shape[0]): out[o + i * so[0]] = _as_result(zero_of(out), _row(op, z, x, p + i * sx[0], s, n))
    else:
        for i in range(shape[0]): _each_row(op, z, out, o + i * so[0], so[1:], x, p + i * sx[0], sx[1:], shape[1:], s, n)
def _nearest(s: int, t: list[int], shape: list[int]) -> bool:
    for i in range(len(t)):
        if shape[i] > 1 and abs(t[i]) < abs(s): return False
    return True
def reduce_axis(op, a, axis: int):
    k = axis_of(axis, a.ndim)
    s = a.shape
    if isinstance(s, tuple[int]): return reduce_all(op, a)
    else:
        z = zero_of(a._d)
        c = _reduced_many(op, z)
        shape = drop(s, k)
        n = pick(s, k)
        size = count(shape)
        so = drop(_kept_layout(a, k), k)
        if n == 0: return full(shape, _identity(op, c))
        out = new(size, c)
        if _nearest(pick(a._s, k), ints(drop(a._s, k)), ints(shape)):
            _each_row(op, z, out, 0, so, a._d, a._o, drop(a._s, k), shape, pick(a._s, k), n)
            return ndarray(out, 0, shape, so)
        x = as_type(c, a)
        d = pick(x._s, k)
        t = drop(x._s, k)
        copy_all(c, out, 0, so, x._d, x._o, t, shape)
        i = 1
        if isinstance(op, Sum) and isinstance(c, float):
            if t == so:
                while i + 4 <= n:
                    _add_four(out, x._d, x._o + i * d, d, size)
                    i += 4
        if isinstance(op, (Max, Min)) and isinstance(c, (float, int)):
            if n >= 64 and n * size >= PARALLEL_CHEAP:
                # every core takes some of the rows
                w = 16
                e = x._o
                parts = parallel [_part_of_reduction(op, c, x._d, e + n * i // w * d, d, t, shape, so, n * (i + 1) // w - n * i // w) for i in range(w)]
                for part in parts: pair_row(op, c, out, 0, out, 0, part, 0, size)
                return ndarray(out, 0, shape, so)
        for j in range(i, n): pair_all(_step(op), c, out, 0, so, out, 0, so, x._d, x._o + j * d, t, shape)
        return ndarray(out, 0, shape, so)
# The distances of a reduction along axis k that keeps the axis: the other axes stay in the order in memory that they have
def _kept_layout(a, k: int):
    s = put(a.shape, k, 1)
    if plain(a): return steps(s)
    return layout(s, [ints(a._s)])
def _part_of_reduction(op, c, x, p: int, d: int, t, shape, so, n: int):
    out = new(count(shape), c)
    copy_all(c, out, 0, so, x, p, t, shape)
    for j in range(1, n): pair_all(op, c, out, 0, so, out, 0, so, x, p + j * d, t, shape)
    return out
def _add_four(out: list[float], x: list[float], p: int, d: int, n: int):
    p1 = p + d
    p2 = p1 + d
    p3 = p2 + d
    for i in range(n): out[i] = out[i] + x[p + i] + x[p1 + i] + x[p2 + i] + x[p3 + i]
def _kept(a, shape, axis=None):
    if axis is None: return _fill(shape, 1)
    else: return put(shape, axis_of(axis, len(shape)), 1)
def reduce(op, a, axis=None, keepdims: Literal = False):
    if not isinstance(a, ndarray): return reduce(op, array(a), axis, keepdims)
    elif isinstance(axis, vartuple): __error("the number of axes has to be known while compiling: write axis=(1, 2) instead of tuple(...)")
    elif isinstance(axis, tuple):
        order = sorted([axis_of(k, a.ndim) for k in axis])
        for i in range(1, len(order)):
            if order[i] == order[i - 1]: raise ValueError("duplicate value in 'axis'")
        if not keepdims: return _reduce_tuple(op, a, axis, order)
        else:
            r = _reduce_kept(op, a, axis, order)
            return r
    elif not __known(keepdims): __error("write keepdims=True or keepdims=False: it decides the number of dimensions, which has to be known at compile time")
    elif not keepdims:
        if axis is None: return reduce_all(op, a)
        else: return reduce_axis(op, a, axis)
    else:
        shape = _kept(a, a.shape, axis)
        if axis is None: return full(shape, reduce_all(op, a))
        else:
            s = a.shape
            if isinstance(s, tuple[int]): return full(shape, reduce_all(op, a))
            else: return ndarray(reduce_axis(op, a, axis)._d, 0, shape, _kept_layout(a, axis_of(axis, a.ndim)))
def _reduce_tuple(op, a, axis, order: list[int]):
    if isinstance(axis, tuple[int]): return reduce_axis(op, a, order[0])
    else:
        z = zero_of(a._d)
        if isinstance(op, (Sum, Prod)) and isinstance(z, (float, f32)):
            so = _kept_layouts(a, order)
            out = _together(op, z, a, order, ints(so))
            shape = _without(a.shape, axis, order, len(order) - 1)
            if isinstance(shape, ((),)): return out[0]
            else: return ndarray(out, 0, shape, _without(so, axis, order, len(order) - 1))
        else: return _reduce_tuple(op, reduce_axis(op, a, order.pop()), axis[1:], order)
def _reduce_kept(op, a, axis, order: list[int]):
    if isinstance(axis, ((),)): return a
    else:
        z = zero_of(a._d)
        if isinstance(op, (Sum, Prod)) and isinstance(z, (float, f32)):
            so = _kept_layouts(a, order)
            return ndarray(_together(op, z, a, order, ints(so)), 0, _ones(a.shape, order), so)
        else: return _reduce_kept(op, reduce(op, a, order.pop(), True), axis[1:], order)
def _ones(s, order: list[int]):
    for k in order: s = put(s, k, 1)
    return s
def _kept_layouts(a, order: list[int]):
    s = _ones(a.shape, order)
    return steps(s) if plain(a) else layout(s, [ints(a._s)])
# The tuple s without the elements order[0], ... order[k]; `axis` has as many elements
def _without(s, axis, order: list[int], k: int):
    if isinstance(axis, ((),)): return s
    else: return _without(drop(s, order[k]), axis[1:], order, k - 1)

# Sums and products along several axes at once. Floats depend on the order in which they are added, so this is the order of NumPy's iterator: the axes are gone
# through as they lie in memory; the ones that are added up and lie further inside than all others are one row, which is copied together when it has gaps.
def _together[T](op, z: T, a, axes: list[int], so: list[int]) -> list[T]:
    s, t = ints(a.shape), ints(a._s)
    size = 1
    for k in range(len(s)):
        if k not in axes: size *= s[k]
    out = [T(0) if isinstance(op, Sum) else T(1)] * size
    if 0 in s: return out
    order = [k for k in memory_order(len(s), [t]) if s[k] != 1]
    g = 0
    while g < len(order) and order[g] in axes: g += 1
    row = _rows([s[k] for k in order[:g]], [t[k] for k in order[:g]], a._o)
    # the other axes, from the inside: how many, the distance in a and the one in the result; neighbours are joined
    many: list[int] = []
    dist: list[int] = []
    to: list[int] = []
    for k in order[g:]:
        d = 0 if k in axes else so[k]
        if many and t[k] == dist[-1] * many[-1] and d == to[-1] * many[-1] and (d == 0) == (to[-1] == 0): many[-1] *= s[k]
        else:
            many.append(s[k])
            dist.append(t[k])
            to.append(d)
    _go_through(op, out, 0, a._d, 0 if g else a._o, many, dist, to, len(many) - 1, row, g > 0)
    return out
def _go_through[T](op, out: list[T], o: int, x: list[T], p: int, many: list[int], dist: list[int], to: list[int], k: int, row: _Rows, first: bool):
    if k < 0:
        if first: out[o] = _with_row(op, out[o], x, p, row)
        elif isinstance(op, Sum): out[o] += x[p]
        else: out[o] *= x[p]
        return
    n, d, e = many[k], dist[k], to[k]
    if k == 0 and not first:
        if isinstance(op, Sum):
            for i in range(n): out[o +% i *% e] += x[p +% i *% d]
        else:
            for i in range(n): out[o +% i *% e] *= x[p +% i *% d]
        return
    for i in range(n): _go_through(op, out, o + i * e, x, p + i * d, many, dist, to, k - 1, row, first)
# v with one row more: the row lies at the places row.at, moved by p
def _with_row[T](op, v: T, x: list[T], p: int, row: _Rows) -> T:
    if isinstance(op, Sum):
        if not row.outer: return v + sum_row(v, x, p + row.at[0], row.step, row.n)
        if row.n < 8192: return v + _sum_blocks(x, _Rows([p + q for q in row.at], row.step, row.n, row.outer))
        for q in row.at: v += sum_row(v, x, p + q, row.step, row.n)
        return v
    else:
        for q in row.at:
            for i in range(row.n): v *= x[p +% q +% i *% row.step]
        return v

# How many elements go into each result
def group_size(a, axis=None) -> int:
    if axis is None: return a.size
    elif isinstance(axis, tuple):
        n = 1
        for k in axis: n *= pick(a.shape, axis_of(k, a.ndim))
        return n
    else: return pick(a.shape, axis_of(axis, a.ndim))
def averaged(x, n: int): return _divided(x, float(n))
def _divided(x, n: float):
    if isinstance(x, ndarray):
        r = x / n
        if isinstance(r, ndarray): return ndarray(r._d, r._o, x.shape, x._s)     # (x is the new array of a sum, and NumPy divides it in place)
        else: return r
    elif isinstance(x, complex128): return x / n
    elif isinstance(x, f32): return cast(x, fdiv(x, n))
    else: return fdiv(x, n)
def floats(a):
    z = zero_of(a._d)
    if isinstance(z, (float, f32, complex128)): return a
    else: return as_type(0.0, a)
def mean(a, axis=None, dtype: Literal = None, keepdims: Literal = False, mask=None):
    if not isinstance(a, ndarray): return mean(array(a), axis, dtype, keepdims, mask)
    elif dtype is not None: return mean(converted(a, dtype), axis, None, keepdims, mask)
    elif mask is not None: return binary(Div(), reduce(Sum(), _masked(Sum(), floats(a), mask), axis, keepdims), reduce(Sum(), _mask_for(a, mask), axis, keepdims))
    else:
        z = zero_of(a._d)
        if axis is None and isinstance(z, (int, bool, u8)) and not keepdims:
            # numpy converts and adds blocks of 8192 numbers
            if plain(a):
                n = a.size
                total = 0.0
                for k in range(0, n, 8192):
                    w = min(8192, n - k)
                    part = [0.0] * w
                    cast_row(0.0, part, 0, a._d, a._o + k, 1, w)
                    total += sum_float(part, 0, 1, w)
                return fdiv(total, float(n))
            return _divided(reduce(Sum(), floats(a), axis, keepdims), float(group_size(a, axis)))
        else: return _divided(reduce(Sum(), floats(a), axis, keepdims), float(group_size(a, axis)))
def var(a, axis=None, ddof: float = 0, keepdims: Literal = False, mask=None):
    if not isinstance(a, ndarray): return var(array(a), axis, ddof, keepdims, mask)
    elif mask is not None:
        x = floats(a)
        d = x - mean(x, axis, None, True, mask)
        n = binary(Sub(), reduce(Sum(), _mask_for(a, mask), axis, keepdims), ddof)
        return binary(Div(), reduce(Sum(), _masked(Sum(), d * d, mask), axis, keepdims), binary(Max(), n, 0))
    else:
        x = floats(a)
        z = zero_of(x._d)
        n = group_size(a, axis)
        s = x.shape
        if isinstance(z, complex128):
            d = asarray(x - mean(x, axis, None, True))
            return _divided(reduce(Sum(), fresh([v.real * v.real + v.imag * v.imag for v in flat_copy(d)], d.shape), axis, keepdims), max(n - ddof, 0.0))
        elif axis is None:
            d = x - mean(x)
            d *= d
            return _divided(reduce(Sum(), d, axis, keepdims), max(n - ddof, 0.0))
        else:
            d = x - mean(x, axis, None, True)
            d *= d
            return _divided(reduce(Sum(), d, axis, keepdims), max(n - ddof, 0.0))
def std(a, axis=None, ddof: float = 0, keepdims: Literal = False, mask=None):
    v = var(a, axis, ddof, keepdims, mask)
    r = unary(Sqrt(), v)
    if isinstance(v, ndarray) and isinstance(r, ndarray): return ndarray(r._d, r._o, v.shape, v._s)       # (the array of var(), as in NumPy)
    else: return r
def any_(a) -> bool: return reduce_all(LogicalOr(), a)

def _arg_row(op, z, x, p: int, s: int, n: int) -> int:
    if n == 0: raise ValueError(f"attempt to get {'argmax' if isinstance(op, Max) else 'argmin'} of an empty sequence")
    if isinstance(z, bool):
        for i in range(n):
            if x[p +% i *% s] == isinstance(op, Max): return i
        return 0
    else: return arg_row(op, z, x, p, s, n)
def _arg(op, a, axis=None):
    if not isinstance(a, ndarray): return _arg(op, array(a), axis)
    elif axis is None:
        x = packed(a)
        return _arg_row(op, zero_of(x._d), x._d, x._o, 1, x.size)
    else:
        s = a.shape
        k = axis_of(axis, a.ndim)
        if isinstance(s, tuple[int]): return _arg_row(op, zero_of(a._d), a._d, a._o, a._s[0], s[0])
        else:
            shape = drop(s, k)
            if pick(s, k) == 0: raise ValueError(f"attempt to get {'argmax' if isinstance(op, Max) else 'argmin'} of an empty sequence")
            out = [_arg_row(op, zero_of(a._d), a._d, p, pick(a._s, k), pick(s, k)) for p in places(shape, drop(a._s, k), a._o)]
            return fresh(out, shape)
def argmax(a, axis=None, keepdims: Literal = False): return hold(_arg(Max(), a, axis), a, axis, keepdims)
def argmin(a, axis=None, keepdims: Literal = False): return hold(_arg(Min(), a, axis), a, axis, keepdims)
# A result r of a reduction of a, with the reduced dimensions of size 1 when they are to be kept
def hold(r, a, axis=None, keepdims: Literal = False):
    if not __known(keepdims): __error("write keepdims=True or keepdims=False: it decides the number of dimensions, which has to be known at compile time")
    elif not keepdims: return r
    else:
        s = asarray(a).shape
        if isinstance(axis, tuple): return _hold_many(r, s, axis)
        elif axis is None: return full(_fill(s, 1), r)
        else:
            k = put(s, axis_of(axis, len(s)), 1)
            if isinstance(s, tuple[int]): return full(k, r)
            else: return ndarray(r._d, 0, k, steps(k))
def _hold_many(r, s, axis):
    k = _ones_at(s, axis, len(s))
    if isinstance(r, ndarray): return fresh(flat_copy(r), k)
    else: return full(k, r)
def _ones_at(s, axis, n: int):
    if isinstance(axis, ((),)): return s
    else: return _ones_at(put(s, axis_of(axis[0], n), 1), axis[1:], n)

# ---------------------------------------------------------------- the options out=, initial= and where=

# The order of the kinds of numbers: a value may be stored in an array of its own or of a later kind
def _kind_rank(z) -> int:
    if isinstance(z, bool): return 0
    elif isinstance(z, (u8, u16, u32, u64)): return 1
    elif isinstance(z, (int, i8, i16, i32)): return 2
    elif isinstance(z, (float, f32)): return 3
    else: return 4
# r, or the array `out` after r was stored in it
def into(r, out=None, name: str = "", mask=None):
    if out is None: return r
    elif isinstance(out, tuple): return into(r, out[0], name, mask)
    else:
        x = asarray(r)
        zx, z = zero_of(x._d), zero_of(out._d)
        if _kind_rank(zx) > _kind_rank(z): raise UFuncTypeError(f"Cannot cast {f'ufunc {name!r} ' if name else ''}output from dtype('{dtype_name(zx)}') to dtype('{dtype_name(z)}') with casting rule 'same_kind'")
        full = broadcast(x.shape, out.shape)
        alike = same(out.shape, full)
        if isinstance(alike, Yes):
            if full != out.shape: raise ValueError(f"non-broadcastable output operand with shape {shape_text(out.shape)} doesn't match the broadcast shape {shape_text(full)}")
        else: __error("the array given as out= has fewer dimensions than the result")
        if mask is None: assign(out._d, out._o, out.shape, out._s, x)
        else: assign(out._d, out._o, out.shape, out._s, where(mask, x, out))
        return out
# The mask of a reduction in the shape of a
def _mask_for(a, mask): return broadcast_to(as_type(False, asarray(mask)), a.shape)
def _masked(op, a, mask, initial=None):
    # elements that do not count become the value that changes nothing
    m = _mask_for(a, mask)
    z = zero_of(a._d)
    if isinstance(op, (Max, Min)):
        if initial is None: raise ValueError(f"reduction operation '{'maximum' if isinstance(op, Max) else 'minimum'}' does not have an identity, so to use a where mask one has to specify 'initial'")
        else: return where(m, a, initial)
    elif isinstance(op, (Prod, LogicalAnd)): return where(m, a, one_like(z))
    else: return where(m, a, z)
def _started(op, a, axis, keepdims: Literal, initial):
    if group_size(a, axis) == 0 or a.size == 0: return binary(Add(), reduce(Sum(), a, axis, keepdims), initial)
    return binary(_step(op), reduce(op, a, axis, keepdims), initial)
# A reduction with all of numpy's options
def total(op, a, axis=None, dtype: Literal = None, out=None, keepdims: Literal = False, initial=None, mask=None):
    if not isinstance(a, ndarray): return total(op, array(a), axis, dtype, out, keepdims, initial, mask)
    elif mask is not None: return total(op, _masked(op, converted(a, dtype), mask, initial), axis, None, out, keepdims, initial, None)
    elif initial is not None: return into(_started(op, converted(a, dtype), axis, keepdims, initial), out)
    else: return into(reduce(op, converted(a, dtype), axis, keepdims), out)

def _accumulate(op, z, out, o: int, so: int, x, p: int, sx: int, n: int):
    if n == 0: return
    v = cast(z, x[p])
    out[o] = v
    for i in range(1, n):
        v = apply(op, z, v, cast(z, x[p +% i *% sx]))
        out[o +% i *% so] = v
def accumulate(op, a, axis=None):
    if not isinstance(a, ndarray): return accumulate(op, array(a), axis)
    elif axis is None: return accumulate(op, ravel(a), 0)
    else:
        z = _reduced_many(Sum(), zero_of(a._d)) if isinstance(op, (Add, Mul)) else zero_of(a._d)
        k = axis_of(axis, a.ndim)
        s = a.shape
        t = like_one(a)
        out = new(count(s), z)
        shape = drop(s, k)
        to = places(shape, drop(t, k), 0)
        start = places(shape, drop(a._s, k), a._o)
        for i in range(len(to)): _accumulate(op, z, out, to[i], pick(t, k), a._d, start[i], pick(a._s, k), pick(s, k))
        return ndarray(out, 0, s, t)
def cumsum(a, axis=None, dtype: Literal = None): return accumulate(Add(), converted(a, dtype), axis)
def cumprod(a, axis=None, dtype: Literal = None): return accumulate(Mul(), converted(a, dtype), axis)
# a, or its elements as `dtype` when one is given
def converted(a, dtype: Literal = None):
    if dtype is None: return a
    else: return asarray(a).astype(dtype)

# ---------------------------------------------------------------- sorting

def _sort_in_place(a, axis: int):
    k = axis_of(axis, a.ndim)
    n = pick(a.shape, k)
    d = pick(a._s, k)
    z = zero_of(a._d)
    start = places(drop(a.shape, k), drop(a._s, k), a._o)
    if len(start) > 3 and a.size >= 30000:
        rows = parallel [sorted_row(z, a._d, p, d, n) for p in start]
        for i in range(len(start)): copy_row(a._d, start[i], d, rows[i], 0, 1, n)
        return
    for p in start:
        if d == 1 and p == 0 and n == len(a._d): sort_list(z, a._d)
        else: copy_row(a._d, p, d, sorted_row(z, a._d, p, d, n), 0, 1, n)
# always stable, whatever `kind` says
def sort(a, axis=-1, kind: str = "stable"):
    if not isinstance(a, ndarray): return sort(array(a), axis)
    elif axis is None: return sort(ravel(a), 0)
    else:
        r = array(a)
        _sort_in_place(r, axis)
        return r
def argsort(a, axis=-1, kind: str = "stable"):
    if not isinstance(a, ndarray): return argsort(array(a), axis)
    elif axis is None: return argsort(ravel(a), 0)
    else:
        k = axis_of(axis, a.ndim)
        n = pick(a.shape, k)
        r = ndarray([0] * a.size, 0, a.shape, steps(a.shape))
        to = places(drop(a.shape, k), drop(r._s, k), 0)
        start = places(drop(a.shape, k), drop(a._s, k), a._o)
        z = zero_of(a._d)
        d = pick(a._s, k)
        if len(to) > 3 and a.size >= 30000:
            rows = parallel [argsort_row(z, a._d, p, d, n) for p in start]
            for i in range(len(to)): copy_row(r._d, to[i], pick(r._s, k), rows[i], 0, 1, n)
        else:
            for i in range(len(to)): copy_row(r._d, to[i], pick(r._s, k), argsort_row(z, a._d, start[i], d, n), 0, 1, n)
        return r
# x, which must have one dimension
def line_only(x):
    s = x.shape
    if isinstance(s, tuple[int]): return x
    else:
        only_one_dimension: (int,) = s      # an error at compile time
        return x
def _bisect(x, p: int, s: int, n: int, v, right: bool) -> int:
    lo, hi = 0, n
    while lo < hi:
        m = (lo + hi) // 2
        y = x[p + m * s]
        if y < v or (right and y == v) or (y == y and v != v): lo = m + 1
        else: hi = m
    return lo
def searchsorted(a, v, side: str = "left"):
    if side != "left" and side != "right": raise ValueError(f"side must be 'left' or 'right' (got '{side}')")
    x = line_only(asarray(a))
    if isinstance(v, ndarray): return fresh([_bisect(x._d, x._o, x._s[0], x.shape[0], y, side == "right") for y in flat_copy(v)], v.shape)
    elif isinstance(v, (list, tuple)): return searchsorted(x, array(v), side)
    else: return _bisect(x._d, x._o, x._s[0], x.shape[0], v, side == "right")

# ---------------------------------------------------------------- used by methods

def around(a, decimals: int = 0):
    if isinstance(a, (list, tuple)): return around(array(a), decimals)
    elif isinstance(a, ndarray):
        z = zero_of(a._d)
        s = a.shape
        if isinstance(s, ((),)): return around(a._d[a._o], decimals)
        elif isinstance(z, complex128):
            r = [complex128(_rounded(v.real, decimals), _rounded(v.imag, decimals)) for v in flat_copy(a)]
            return fresh(r, a.shape)
        elif isinstance(z, (float, f32)):
            if decimals == 0: return unary(Rint(), a)
            unit = __builtin_pow(10.0, float(abs(decimals)))
            if decimals > 0: return unary(Rint(), a * unit) / unit
            return unary(Rint(), a / unit) * unit
        elif isinstance(z, bool): return as_type(0.0, a)       # (float16 in NumPy)
        else: return array(a) if decimals >= 0 else as_type(z, around(as_type(0.0, a), decimals))
    elif isinstance(a, bool): return float(a)
    elif isinstance(a, int): return a if decimals >= 0 else int(around(float(a), decimals))
    elif isinstance(a, complex128): return complex128(_rounded(a.real, decimals), _rounded(a.imag, decimals))
    elif isinstance(a, f32):
        unit = f32(__builtin_pow(10.0, float(abs(decimals))))
        return cast(a, __builtin_rint(a * unit)) / unit if decimals > 0 else cast(a, __builtin_rint(__quotient(a, unit))) * unit
    elif isinstance(a, float): return _rounded(a, decimals)
    else: return cast(a, _rounded(float(a), decimals)) if decimals < 0 else a
def _rounded(a: float, decimals: int) -> float:
    if decimals == 0: return __builtin_rint(a)
    unit = __builtin_pow(10.0, float(abs(decimals)))
    return __builtin_rint(a * unit) / unit if decimals > 0 else __builtin_rint(a / unit) * unit
def clip(a, a_min=None, a_max=None, min=None, max=None):
    if min is None and max is None: return _clip(a, a_min, a_max)
    elif min is None: return _clip(a, a_min, max)
    elif max is None: return _clip(a, min, a_max)
    else: return _clip(a, min, max)
def _clip(a, low=None, high=None):
    if low is None:
        if high is None: return array(a)
        else: return binary(Min(), a, high)
    elif high is None: return binary(Max(), a, low)
    # (of two equal values the second one is taken: -0.0 stays when the limits are numbers, but not when they are arrays, as in NumPy)
    elif isinstance(low, (int, float, bool)) and isinstance(high, (int, float, bool)): return binary(Min(), high, binary(Max(), low, a))
    else: return binary(Min(), binary(Max(), a, low), high)
def take(a, indices, axis=None, mode: str = "raise"):
    if not isinstance(a, ndarray): return take(array(a), indices, axis, mode)
    elif mode != "raise":
        n = a.size if axis is None else pick(a.shape, axis_of(axis, a.ndim))
        if mode == "wrap": return take(a, binary(Mod(), indices, n), axis)
        if mode != "clip": raise ValueError(f"clipmode must be one of 'clip', 'raise', or 'wrap' (got '{mode}')")
        return take(a, binary(Min(), binary(Max(), indices, 0), n - 1), axis)
    elif axis is None:
        if isinstance(indices, int):
            if a.size == 0: raise IndexError("cannot do a non-empty take from an empty axes.")
            return ravel(a)[indices]
        else: return _take_some(ravel(a), asarray(indices))
    else:
        k = axis_of(axis, a.ndim)
        order = [k] + [i for i in range(a.ndim) if i != k]
        b = _permute(a, order)
        if isinstance(indices, int): return take(a, asarray(indices), axis)
        else:
            j = asarray(indices)
            n = pick(a.shape, k)
            around = count(drop(a.shape, k))
            if n == 0 and around * j.size > 0: raise IndexError("cannot do a non-empty take from an empty axes.")
            before = 1
            for i in range(k): before *= pick(a.shape, i)
            if before > 0:
                for i in flat_copy(j): place(int(i), n, k)
            if around == 0: r = fresh(new(0, zero_of(a._d)), j.shape + b.shape[1:])
            else: r = _take_first(b, j)
            m = asarray(indices).ndim
            back = list(range(m, m + k)) + list(range(m)) + list(range(m + k, r.ndim))
            return packed(_permute(r, back))
def _take_some(a, k):
    if a.shape[0] == 0 and k.size > 0: raise IndexError("cannot do a non-empty take from an empty axes.")
    return _take_first(a, k)
def repeat(a, repeats, axis=None):
    if not isinstance(a, ndarray): return repeat(array(a), repeats, axis)
    elif not isinstance(repeats, int):
        # a number for every element or row
        if axis is None: return repeat(ravel(a), repeats, 0)
        else:
            r = flat_copy(asarray(repeats))
            n = pick(a.shape, axis_of(axis, a.ndim))
            if len(r) != n and len(r) != 1: raise ValueError(f"operands could not be broadcast together with shape ({n},) ({len(r)},)")
            if any(k < 0 for k in r): raise ValueError("repeats may not contain negative values.")
            return take(a, fresh([i for i in range(n) for _ in range(r[i if len(r) > 1 else 0])], (sum(r) if len(r) != 1 else r[0] * n,)), axis)
    elif repeats < 0: raise ValueError("repeats may not contain negative values.")
    elif axis is None:
        x = flat_copy(a)
        return fresh([v for v in x for _ in range(repeats)], (len(x) * repeats,))
    else: return take(a, fresh([i for i in range(pick(a.shape, axis_of(axis, a.ndim))) for _ in range(repeats)], (pick(a.shape, axis_of(axis, a.ndim)) * repeats,)), axis)
def diagonal(x, offset: int = 0, axis1: int = 0, axis2: int = 1):
    a = asarray(x)
    k, l = axis_of(axis1, a.ndim), axis_of(axis2, a.ndim)
    if k == l: raise ValueError("axis1 and axis2 cannot be the same")
    n, m = pick(a.shape, k), pick(a.shape, l)
    s, t = pick(a._s, k), pick(a._s, l)
    i, j = max(-offset, 0), max(offset, 0)
    return ndarray(a._d, a._o + i * s + j * t, drop(drop(a.shape, max(k, l)), min(k, l)) + (max(min(n - i, m - j), 0),), drop(drop(a._s, max(k, l)), min(k, l)) + (s + t,))
def trace(a, offset: int = 0, axis1: int = 0, axis2: int = 1):
    d = diagonal(a, offset, axis1, axis2)
    s = d.shape
    if isinstance(s, tuple[int]): return reduce_all(Sum(), d)
    else: return reduce_axis(Sum(), d, len(s) - 1)
def real(x):
    a = asarray(x)
    z = zero_of(a._d)
    if isinstance(z, complex128): return fresh([v.real for v in flat_copy(a)], a.shape)
    else: return a
def imag(x):
    a = asarray(x)
    z = zero_of(a._d)
    if isinstance(z, complex128): return fresh([v.imag for v in flat_copy(a)], a.shape)
    else: return ndarray(new(a.size, z), 0, a.shape, steps(a.shape))
def conj(x):
    a = asarray(x)
    z = zero_of(a._d)
    if isinstance(z, complex128): return fresh([v.conjugate() for v in flat_copy(a)], a.shape)
    else: return a

def dot(a, b):
    if a is None or b is None: _none_given()
    elif isinstance(a, (list, tuple)): return dot(array(a), b)
    elif isinstance(b, (list, tuple)): return dot(a, array(b))
    elif isinstance(a, ndarray) and isinstance(b, ndarray):
        s = a.shape
        t = b.shape
        if isinstance(s, ((),)) or isinstance(t, ((),)): return binary(Mul(), a, b)
        elif isinstance(t, tuple[int]):
            _aligned(s, t, 0)
            return matmul(a, b)
        else:
            _aligned(s, t, b.ndim - 2)
            if isinstance(s, (tuple[int], tuple[int, int])) and isinstance(t, tuple[int, int]): return matmul(a, b)
            # the last dimension of a meets the last but one of b
            else: return contract(a, moved_last(b, b.ndim - 2))
    else: return binary(Mul(), a, b)
def _aligned(s, t, k: int):
    n, m = pick(s, len(s) - 1), pick(t, k)
    if n != m: raise ValueError(f"shapes {shape_text(s)} and {shape_text(t)} not aligned: {n} (dim {len(s) - 1}) != {m} (dim {k})")
def moved_last(a, k: int): return _permute(a, [i for i in range(a.ndim) if i != k] + [k])
# Sums of products over the last dimensions of both
def contract(a, b):
    n = pick(a.shape, a.ndim - 1)
    s, t = _without_last(a.shape), _without_last(b.shape)
    x = matmul(reshape(a, (count(s), n)), reshape(b, (count(t), n)).T)
    return ndarray(x._d, 0, s + t, steps(s + t))
def _without_last(s):
    if isinstance(s, tuple[int]): return ()
    else: return (s[0],) + _without_last(s[1:])
def matmul(a, b):
    if a is None or b is None: _none_given()
    elif isinstance(a, (list, tuple)): return matmul(array(a), b)
    elif isinstance(b, (list, tuple)): return matmul(a, array(b))
    else:
        c = common(zero_of(a._d), zero_of(b._d))
        x = as_type(c, a)
        y = as_type(c, b)
        s = x.shape
        t = y.shape
        if isinstance(s, tuple[int]) and isinstance(t, tuple[int]):
            if s[0] != t[0]: raise ValueError(f"matmul: Input operand 1 has a mismatch in its core dimension 0, with gufunc signature (n?,k),(k,m?)->(n?,m?) (size {t[0]} is different from {s[0]})")
            return dot_row(c, x._d, x._o, x._s[0], y._d, y._o, y._s[0], s[0])
        elif isinstance(t, tuple[int]) and isinstance(s, tuple[int, int]):
            if s[1] != t[0]: raise ValueError(f"matmul: Input operand 1 has a mismatch in its core dimension 0, with gufunc signature (n?,k),(k,m?)->(n?,m?) (size {t[0]} is different from {s[1]})")
            out = new(s[0], c)
            matrix_vector(c, out, x._d, x._o, x._s[0], x._s[1], y._d, y._o, y._s[0], s[0], s[1])
            return fresh(out, (s[0],))
        elif isinstance(s, tuple[int]) and isinstance(t, tuple[int, int]):
            if s[0] != t[0]: raise ValueError(f"matmul: Input operand 1 has a mismatch in its core dimension 0, with gufunc signature (n?,k),(k,m?)->(n?,m?) (size {t[0]} is different from {s[0]})")
            out = new(t[1], c)
            matrix_vector(c, out, y._d, y._o, y._s[1], y._s[0], x._d, x._o, x._s[0], t[1], t[0])
            return fresh(out, (t[1],))
        elif isinstance(s, tuple[int, int]) and isinstance(t, tuple[int, int]):
            if s[1] != t[0]: raise ValueError(f"matmul: Input operand 1 has a mismatch in its core dimension 0, with gufunc signature (n?,k),(k,m?)->(n?,m?) (size {t[0]} is different from {s[1]})")
            out = product_list(c, s[0], s[1], t[1])
            matrix_product(c, out, 0, t[1], x._d, x._o, x._s[0], x._s[1], y._d, y._o, y._s[0], y._s[1], s[0], s[1], t[1])
            return fresh(out, (s[0], t[1]))
        else: return _stacked(x, y)
# Products of the matrices in the last two dimensions
def _stacked(a, b):
    s = a.shape
    t = b.shape
    if isinstance(s, tuple[int, int]): return _collect([matmul(a, b[i]) for i in range(t[0])])
    elif isinstance(t, tuple[int, int]) or isinstance(t, tuple[int]): return _collect([matmul(a[i], b) for i in range(s[0])])
    else:
        if s[0] != t[0] and s[0] != 1 and t[0] != 1: raise ValueError(f"operands could not be broadcast together with remapped shapes [original->remapped]: {shape_text(s)} {shape_text(t)} ")
        return _collect([matmul(a[0 if s[0] == 1 else i], b[0 if t[0] == 1 else i]) for i in range(max(s[0], t[0]))])
