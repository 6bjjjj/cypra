# Loops of numpy.cyp over plain lists: element types, element-wise operations, reductions, sorting, matrix product.
# Nothing here knows about arrays: a row is a list, the position of its first element, the distance of two elements and a length.
#
# An operation is an empty struct (Add(), Sqrt()). Un-annotated functions are templates, so `isinstance(op, Add)` is decided at
# compile time and every operation gets a loop of its own. The loops over contiguous data contain no calls: only then does the
# compiler check the bounds once before the loop, which lets the C compiler vectorise it. Other layouts go through small buffers.
# `z` is a zero that stands for an element type.

from bits import f64_from, f64_bits
extern "math.h" def __builtin_sqrt(x: float) -> float
extern "math.h" def __builtin_cbrt(x: float) -> float
extern "math.h" def __builtin_exp(x: float) -> float
extern "math.h" def __builtin_exp2(x: float) -> float
extern "math.h" def __builtin_expm1(x: float) -> float
extern "math.h" def __builtin_log(x: float) -> float
extern "math.h" def __builtin_log2(x: float) -> float
extern "math.h" def __builtin_log10(x: float) -> float
extern "math.h" def __builtin_log1p(x: float) -> float
extern "math.h" def __builtin_sin(x: float) -> float
extern "math.h" def __builtin_cos(x: float) -> float
extern "math.h" def __builtin_tan(x: float) -> float
extern "math.h" def __builtin_asin(x: float) -> float
extern "math.h" def __builtin_acos(x: float) -> float
extern "math.h" def __builtin_atan(x: float) -> float
extern "math.h" def __builtin_sinh(x: float) -> float
extern "math.h" def __builtin_cosh(x: float) -> float
extern "math.h" def __builtin_tanh(x: float) -> float
extern "math.h" def __builtin_asinh(x: float) -> float
extern "math.h" def __builtin_acosh(x: float) -> float
extern "math.h" def __builtin_atanh(x: float) -> float
extern "math.h" def __builtin_floor(x: float) -> float
extern "math.h" def __builtin_ceil(x: float) -> float
extern "math.h" def __builtin_trunc(x: float) -> float
extern "math.h" def __builtin_rint(x: float) -> float
extern "math.h" def __builtin_fabs(x: float) -> float
extern "math.h" def __builtin_llrint(x: float) -> int
extern "math.h" def __builtin_copysign(x: float, y: float) -> float
extern "math.h" def __builtin_nextafter(x: float, y: float) -> float
extern "math.h" def __builtin_nextafterf(x: f32, y: f32) -> f32
extern "math.h" def __builtin_copysignf(x: float, y: float) -> f32
extern "math.h" def __builtin_pow(x: float, y: float) -> float
extern "math.h" def __builtin_atan2(x: float, y: float) -> float
extern "math.h" def __builtin_hypot(x: float, y: float) -> float
extern "math.h" def __builtin_fmod(x: float, y: float) -> float

# ---------------------------------------------------------------- element types

# A result that does not fit into the array it is stored in
class UFuncTypeError(TypeError): pass

# Answers of functions that decide something at compile time
struct Yes: pass
struct No: pass

struct complex128:
    real: float
    imag: float = 0.0
    # with anything but a number: the operator of the other operand
    def __add__(self, o):
        if isinstance(o, (complex128, float, int, bool, f32, u8, i8, u16, i16, u32, i32, u64)): return _plus(self, to_complex(o))
        else: return o.__radd__(self)
    def __sub__(self, o):
        if isinstance(o, (complex128, float, int, bool, f32, u8, i8, u16, i16, u32, i32, u64)): return _minus(self, to_complex(o))
        else: return o.__rsub__(self)
    def __mul__(self, o):
        if isinstance(o, (complex128, float, int, bool, f32, u8, i8, u16, i16, u32, i32, u64)): return _times(self, to_complex(o))
        else: return o.__rmul__(self)
    def __truediv__(self, o):
        if isinstance(o, (complex128, float, int, bool, f32, u8, i8, u16, i16, u32, i32, u64)): return self.divided(to_complex(o))
        else: return o.__rtruediv__(self)
    def divided(self, b: complex128) -> complex128:
        # Smith's method, as in numpy: no overflow on the way
        if __builtin_fabs(b.real) >= __builtin_fabs(b.imag):
            if b.real == 0.0 and b.imag == 0.0: return complex128(fdiv(self.real, __builtin_fabs(b.real)), fdiv(self.imag, __builtin_fabs(b.real)))
            r = b.imag / b.real
            s = fdiv(1.0, b.real + b.imag * r)
            return complex128((self.real + self.imag * r) * s, (self.imag - self.real * r) * s)
        r = fdiv(b.real, b.imag)
        s = fdiv(1.0, b.imag + b.real * r)
        return complex128((self.real * r + self.imag) * s, (self.imag * r - self.real) * s)
    def __radd__(self, o) -> complex128: return to_complex(o) + self
    def __rsub__(self, o) -> complex128: return to_complex(o) - self
    def __rmul__(self, o) -> complex128: return to_complex(o) * self
    def __rtruediv__(self, o) -> complex128: return to_complex(o) / self
    def __neg__(self) -> complex128: return complex128(-self.real, -self.imag)
    def __abs__(self) -> float: return __builtin_hypot(self.real, self.imag)
    def __eq__(self, o):
        if isinstance(o, (complex128, float, int, bool, f32, u8, i8, u16, i16, u32, i32, u64)): return _equal(self, to_complex(o))
        else: return o.__eq__(self)
    def __ne__(self, o):
        if isinstance(o, (complex128, float, int, bool, f32, u8, i8, u16, i16, u32, i32, u64)): return not _equal(self, to_complex(o))
        else: return o.__ne__(self)
    # numpy orders complex numbers by the real part, then by the imaginary part
    def __lt__(self, o):
        if isinstance(o, (complex128, float, int, bool, f32, u8, i8, u16, i16, u32, i32, u64)): return _before(self, to_complex(o))
        else: return o.__gt__(self)
    def __le__(self, o):
        if isinstance(o, (complex128, float, int, bool, f32, u8, i8, u16, i16, u32, i32, u64)): return _before(self, to_complex(o)) or _equal(self, to_complex(o))
        else: return o.__ge__(self)
    def __gt__(self, o):
        if isinstance(o, (complex128, float, int, bool, f32, u8, i8, u16, i16, u32, i32, u64)): return _before(to_complex(o), self)
        else: return o.__lt__(self)
    def __ge__(self, o):
        if isinstance(o, (complex128, float, int, bool, f32, u8, i8, u16, i16, u32, i32, u64)): return _before(to_complex(o), self) or _equal(self, to_complex(o))
        else: return o.__le__(self)
    def __hash__(self) -> int: return hash((self.real, self.imag))
    def conjugate(self) -> complex128: return complex128(self.real, -self.imag)
    def conj(self) -> complex128: return complex128(self.real, -self.imag)
    def __repr__(self) -> str: return str(self)
    def __str__(self) -> str:
        im = number_text(self.imag)
        if self.real == 0.0 and __builtin_copysign(1.0, self.real) > 0.0: return f"{im}j"
        sign = "" if im[0] == "-" else "+"
        return f"({number_text(self.real)}{sign}{im}j)"

def _plus(a: complex128, b: complex128) -> complex128: return complex128(a.real + b.real, a.imag + b.imag)
def _minus(a: complex128, b: complex128) -> complex128: return complex128(a.real - b.real, a.imag - b.imag)
def _times(a: complex128, b: complex128) -> complex128: return complex128(a.real * b.real - a.imag * b.imag, a.real * b.imag + a.imag * b.real)
def _equal(a: complex128, b: complex128) -> bool: return a.real == b.real and a.imag == b.imag
def _before(a: complex128, b: complex128) -> bool: return a.real < b.real and a.imag == a.imag and b.imag == b.imag or a.real == b.real and a.imag < b.imag
def number_text(x: float) -> str:
    s = str(x)
    return s[:-2] if s.endswith(".0") else s
def to_complex(x) -> complex128:
    if isinstance(x, complex128): return x
    else: return complex128(float(x), 0.0)
# x / y that gives inf or nan for y == 0 instead of raising
# x / y with inf or nan for a division by zero
def fdiv(x: float, y: float) -> float: return __quotient(x, y)

# Of two different types of whole numbers: the larger one; with a sign and without, a signed one that holds both, or float next to uint64
def _wider[T](x: T, y):
    if isinstance(y, T): return x
    elif isinstance(x, (u8, u16, u32, u64)):
        if isinstance(y, (u8, u16, u32, u64)): return _larger(x, y)
        elif isinstance(x, u64): return 0.0
        elif isinstance(x, u32) or isinstance(y, int): return cast(0, x)
        elif isinstance(y, i32): return y
        elif isinstance(x, u16): return i32(0)
        else: return i16(0)
    elif isinstance(y, (u8, u16, u32, u64)): return _wider(y, x)
    else: return _larger(x, y)
def _larger(x, y):
    if isinstance(x, (int, u64)): return x
    elif isinstance(y, (int, u64)): return y
    elif isinstance(x, (i32, u32)): return x
    elif isinstance(y, (i32, u32)): return y
    elif isinstance(x, (i16, u16)): return x
    else: return y
NAN = float("nan")          # with a positive sign, unlike 0 * inf
# The type both operands are converted to, as in numpy
def common(x, y):
    if isinstance(x, bool): return y
    elif isinstance(y, bool): return x
    elif isinstance(x, complex128): return x
    elif isinstance(y, complex128): return y
    elif isinstance(x, float): return x
    elif isinstance(y, float): return y
    elif isinstance(x, f32):
        if isinstance(y, (int, i32, u32, u64)): return 0.0
        else: return x
    elif isinstance(y, f32): return common(y, x)
    else: return _wider(x, y)
# The same when y is a plain number of the program: an int or float does not widen f32 or u8
def common_weak(x, y):
    if isinstance(x, bool): return y
    elif isinstance(y, bool): return x
    elif isinstance(y, int):
        return x
    elif isinstance(y, float):
        if isinstance(x, (f32, complex128)): return x
        else: return y
    else: return common(x, y)

def dtype_name(z) -> str:
    if isinstance(z, float): return "float64"
    elif isinstance(z, int): return "int64"
    elif isinstance(z, bool): return "bool"
    elif isinstance(z, f32): return "float32"
    elif isinstance(z, complex128): return "complex128"
    elif isinstance(z, u8): return "uint8"
    elif isinstance(z, i8): return "int8"
    elif isinstance(z, u16): return "uint16"
    elif isinstance(z, i16): return "int16"
    elif isinstance(z, u32): return "uint32"
    elif isinstance(z, i32): return "int32"
    elif isinstance(z, u64): return "uint64"
    else: return type(z)
# A zero of the element type that `dtype` names: a function like float or np.uint8, the dtype of an array, or a literal text
def zero_by(dtype: Literal):
    if isinstance(dtype, str):
        if dtype in ("float", "float64", "f8", "<f8", "d", "double"): return 0.0
        elif dtype in ("int", "int64", "i8", "<i8", "q", "l", "longlong", "intp"): return 0
        elif dtype in ("bool", "?", "b1", "|b1"): return False
        elif dtype in ("float32", "f4", "<f4", "f", "single"): return f32(0)
        elif dtype in ("complex", "complex128", "c16", "<c16", "D"): return complex128(0.0, 0.0)
        elif dtype in ("uint8", "u1", "|u1", "B", "ubyte"): return u8(0)
        elif dtype in ("int8", "i1", "|i1", "b", "byte"): return i8(0)
        elif dtype in ("uint16", "u2", "<u2", "H", "ushort"): return u16(0)
        elif dtype in ("int16", "i2", "<i2", "h", "short"): return i16(0)
        elif dtype in ("uint32", "u4", "<u4", "I", "uintc"): return u32(0)
        elif dtype in ("int32", "i4", "<i4", "i", "intc"): return i32(0)
        elif dtype in ("uint64", "u8", "<u8", "Q", "uint", "uintp"): return u64(0)
        else: __error("there are no arrays with this dtype: use bool, int8 to int64, uint8 to uint64, float32, float64 or complex128")
    else: return dtype(0)
def item_size(z) -> int:
    if isinstance(z, (bool, u8, i8)): return 1
    elif isinstance(z, (u16, i16)): return 2
    elif isinstance(z, (f32, u32, i32)): return 4
    elif isinstance(z, complex128): return 16
    else: return 8

TOP = u64(9223372036854775807) + u64(1)
LEAST = -9223372036854775807 - 1
# x as an element of the type of z; floats outside of the range of int become its smallest value, as in numpy
def cast(z, x):
    if isinstance(x, complex128) and not isinstance(z, complex128):
        if isinstance(z, bool): return x.real != 0.0 or x.imag != 0.0
        else: return cast(z, x.real)
    elif isinstance(z, float): return float(x)
    elif isinstance(z, complex128): return to_complex(x)
    elif isinstance(z, bool): return x != 0
    elif isinstance(z, int):
        if isinstance(x, (float, f32)):
            y = __builtin_trunc(float(x))
            return __builtin_llrint(y) if y >= -9223372036854775808.0 and y < 9223372036854775808.0 else LEAST
        elif isinstance(x, u64): return int(x) if x < TOP else int(x - TOP) +% LEAST
        else: return int(x)
    elif isinstance(z, f32):
        # C converts the arguments of this function; too large numbers become inf, while f32(x) would raise
        return __builtin_copysignf(float(x), float(x))
    elif isinstance(x, (float, f32)):
        # as the processor converts them: on the way they are int32 for the smallest types, and int64 for uint32
        y = __builtin_trunc(float(x))
        if isinstance(z, u64): return cast(z, cast(0, y)) if not y >= 9223372036854775808.0 else u64(cast(0, y - 9223372036854775808.0) & 9223372036854775807) + TOP
        elif isinstance(z, u32): return cast(z, cast(0, y))
        else: return cast(z, __builtin_llrint(y) if y >= -2147483648.0 and y <= 2147483647.0 else -2147483648)
    elif isinstance(z, u64):
        if isinstance(x, (int, i8, i16, i32)): return u64(x) if x >= 0 else u64(int(x) +% LEAST) + TOP
        else: return u64(x)
    elif isinstance(z, u8): return u8(cast(0, x) & 255)
    elif isinstance(z, i8): return i8((cast(0, x) & 255 ^ 128) - 128)
    elif isinstance(z, u16): return u16(cast(0, x) & 65535)
    elif isinstance(z, i16): return i16((cast(0, x) & 65535 ^ 32768) - 32768)
    elif isinstance(z, u32): return u32(cast(0, x) & 0xFFFFFFFF)
    else: return i32((cast(0, x) & 0xFFFFFFFF ^ 0x80000000) - 0x80000000)
# A number of the program that is stored in an array or takes part in arithmetic with it: numpy refuses what does not fit
def fit(z, x):
    if isinstance(z, (float, f32, complex128, bool)): return cast(z, x)
    elif isinstance(x, (float, f32)):
        if x != x: raise ValueError("cannot convert float NaN to integer")
        if x - x != 0.0: raise OverflowError("cannot convert float infinity to integer")
        if x >= 9223372036854775808.0 or x < -9223372036854775808.0: raise OverflowError("Python int too large to convert to C long")
        return fit(z, cast(0, x))
    elif isinstance(x, int) and not isinstance(z, int):
        if not fits(z, x): raise OverflowError(f"Python integer {x} out of bounds for {dtype_name(z)}")
        return cast(z, x)
    else: return cast(z, x)
def fits(z, x: int) -> bool:
    if isinstance(z, u64): return x >= 0
    elif isinstance(z, (float, f32, complex128, bool)): return True
    else: return int(cast(z, x)) == x
def bool_(x=False) -> bool: return x != 0
def zero_of[T](xs: list[T]) -> T:
    if isinstance(xs, list[complex128]): return complex128(0.0, 0.0)
    else: return T(0)
def one_like(z):
    if isinstance(z, complex128): return complex128(1.0, 0.0)
    else: return cast(z, 1)
# n zeros of the type of z
def new[T](n: int, z: T) -> list[T]: return [zero_of([z])] * n if isinstance(z, complex128) else [T(0)] * n
# The same for a loop that writes every element next: large lists are not filled with zeros first
def unset[T](n: int, z: T) -> list[T]:
    if isinstance(z, (float, f32, int)): return __unset_list(n, z)
    else: return new(n, z)

# ---------------------------------------------------------------- moving elements

# out[o], out[o + so], ... = x[p], x[p + sx], ...
def copy_row(out, o: int, so: int, x, p: int, sx: int, n: int):
    if so == 1 and sx == 1:
        for i in range(n): out[o + i] = x[p + i]
    else:
        for i in range(n): out[o +% i *% so] = x[p +% i *% sx]
def fill_row(out, o: int, so: int, v, n: int):
    if so == 1:
        for i in range(n): out[o + i] = v
    else:
        for i in range(n): out[o +% i *% so] = v
# The same with a conversion
def cast_row(z, out, o: int, x, p: int, sx: int, n: int):
    zx = zero_of(x)
    if sx != 1:
        for i in range(n): out[o +% i] = cast(z, x[p +% i *% sx])
    elif isinstance(zx, bool) and isinstance(z, (int, float)):
        for i in range(n): out[o + i] = 1 if x[p + i] else 0
    elif isinstance(zx, int) and isinstance(z, float):
        for i in range(n): out[o + i] = x[p + i]
    elif isinstance(zx, float) and isinstance(z, int):
        for i in range(n):
            y = __builtin_trunc(x[p + i])
            out[o + i] = __builtin_llrint(y) if y >= -9223372036854775808.0 and y < 9223372036854775808.0 else LEAST
    elif isinstance(z, f32) and isinstance(zx, (int, float)):
        for i in range(n): out[o + i] = __builtin_copysignf(x[p + i], x[p + i])
    elif isinstance(zx, (f32, u8)) and isinstance(z, float):
        for i in range(n): out[o + i] = x[p + i]
    else:
        for i in range(n): out[o + i] = cast(z, x[p + i])

# ---------------------------------------------------------------- operations on two values

struct Add: pass
struct Sub: pass
struct Mul: pass
struct Div: pass
struct FloorDiv: pass
struct Mod: pass
struct Fmod: pass
struct Pow: pass
struct Max: pass
struct Min: pass
struct Fmax: pass
struct Fmin: pass
struct Atan2: pass
struct Hypot: pass
struct Copysign: pass
struct Logaddexp: pass
struct Nextafter: pass
struct Heaviside: pass
struct Gcd: pass
struct Lcm: pass
struct And: pass
struct Or: pass
struct Xor: pass
struct Shl: pass
struct Shr: pass
struct Lt: pass
struct Le: pass
struct Gt: pass
struct Ge: pass
struct Eq: pass
struct Ne: pass
struct LogicalAnd: pass
struct LogicalOr: pass
struct LogicalXor: pass

def _no_minus() -> bool: raise TypeError("numpy boolean subtract, the `-` operator, is not supported, use the bitwise_xor, the `^` operator, or the logical_xor function instead.")
def _unsupported[T](z: T, name: str) -> T: raise TypeError(f"ufunc '{name}' not supported for the input types, and the inputs could not be safely coerced to any supported types according to the casting rule ''safe''")
def _no_sign() -> bool: raise TypeError("ufunc 'sign' did not contain a loop with signature matching types <class 'numpy.dtypes.BoolDType'> -> None")
def _no_negative() -> bool: raise TypeError("The numpy boolean negative, the `-` operator, is not supported, use the `~` operator or the logical_not function instead.")
# The type the operands of an operation are converted to, from their common type
def operand(op, z):
    if isinstance(op, (Div, Atan2, Hypot, Copysign, Logaddexp, Nextafter, Heaviside)):
        if isinstance(z, (float, f32, complex128)): return z
        # (NumPy would take float16 for the types of one byte, which does not exist here)
        elif isinstance(z, (i16, u16)) and not isinstance(op, Div): return f32(0)
        else: return 0.0
    elif isinstance(op, (LogicalAnd, LogicalOr, LogicalXor)): return False
    elif isinstance(op, (Gcd, Lcm)) and isinstance(z, (float, f32, bool)): return _unsupported(z, "gcd" if isinstance(op, Gcd) else "lcm")
    elif isinstance(z, bool):
        if isinstance(op, Sub): return _no_minus()
        elif isinstance(op, (FloorDiv, Mod, Fmod, Pow, Gcd, Lcm, Shl, Shr)): return i8(0)
        else: return z
    else: return z
# The type of the result, from the type of the operands
def result(op, z):
    if isinstance(op, (Lt, Le, Gt, Ge, Eq, Ne, LogicalAnd, LogicalOr, LogicalXor)): return False
    else: return z

# One pair of values of the type of z
def apply(op, z, x, y):
    if isinstance(op, Add):
        if isinstance(z, bool): return x or y
        elif isinstance(z, (float, f32, complex128)): return x + y
        else: return x +% y
    elif isinstance(op, Sub):
        if isinstance(z, bool): return x != y
        elif isinstance(z, (float, f32, complex128)): return x - y
        else: return x -% y
    elif isinstance(op, Mul):
        if isinstance(z, bool): return x and y
        elif isinstance(z, (float, f32, complex128)): return x * y
        else: return x *% y
    elif isinstance(op, Div):
        if isinstance(z, complex128): return x / y
        else: return cast(z, fdiv(x, y))
    elif isinstance(op, FloorDiv):
        if isinstance(z, (float, f32)): return cast(z, _divmod(x, y)[0])
        elif isinstance(z, (u8, u16, u32, u64)): return x // y if y != 0 else y
        else: return x // y if y != 0 and not (y == -1) else cast(z, 0) -% x if y != 0 else cast(z, 0)
    elif isinstance(op, Mod):
        if isinstance(z, (float, f32)): return cast(z, _divmod(x, y)[1])
        else: return x % y if y != 0 else cast(z, 0)
    elif isinstance(op, Fmod):
        if isinstance(z, (float, f32)): return cast(z, __builtin_fmod(x, y))
        else:
            # the sign of x, not that of y as with %
            r = x % y if y != 0 else y
            return r if r == 0 or (x < 0) == (y < 0) else r -% y
    elif isinstance(op, Pow):
        if isinstance(z, (float, f32)): return cast(z, __builtin_pow(x, y))
        elif isinstance(z, complex128): return complex_power(x, y)
        else: return ipow(z, x, y)
    # (of two equal values the second one, as NumPy with vectors: it shows for 0.0 and -0.0)
    elif isinstance(op, Max): return x if x > y or x != x else y
    elif isinstance(op, Min): return x if x < y or x != x else y
    elif isinstance(op, Fmax): return x if x >= y or y != y else y
    elif isinstance(op, Fmin): return x if x <= y or y != y else y
    elif isinstance(op, Atan2): return cast(z, __builtin_atan2(x, y))
    elif isinstance(op, Hypot): return cast(z, __builtin_hypot(x, y))
    elif isinstance(op, Copysign): return cast(z, __builtin_copysign(x, y))
    elif isinstance(op, Logaddexp):
        if x == y: return x + 0.6931471805599453
        d = x - y
        return x + __builtin_log1p(__builtin_exp(-d)) if d > 0.0 else y + __builtin_log1p(__builtin_exp(d)) if d <= 0.0 else d
    elif isinstance(op, Nextafter): return __builtin_nextafterf(x, y) if isinstance(z, f32) else __builtin_nextafter(x, y)
    elif isinstance(op, Heaviside): return x if x != x else cast(z, 0) if x < 0.0 else cast(z, 1) if x > 0.0 else y
    elif isinstance(op, Gcd): return _gcd(x, y)
    elif isinstance(op, Lcm):
        g = _gcd(x, y)
        return _positive(x) // g *% _positive(y) if g != 0 else g
    elif isinstance(op, And): return x & y
    elif isinstance(op, Or): return x | y
    elif isinstance(op, Xor): return x ^ y
    elif isinstance(op, Shl):
        if y < 0 or y >= 64: return cast(z, 0)
        if isinstance(z, int) and y < 63: return x *% (1 << y)
        r = x
        for _ in range(int(y)): r = r +% r
        return r
    elif isinstance(op, Shr):
        w = item_size(z) * 8 - 1
        if y >= 0 and int(y) <= w: return x >> y
        return x >> cast(z, w) >> cast(z, 1)
    elif isinstance(op, Lt): return x < y
    elif isinstance(op, Le): return x <= y
    elif isinstance(op, Gt): return x > y
    elif isinstance(op, Ge): return x >= y
    elif isinstance(op, Eq): return x == y
    elif isinstance(op, Ne): return x != y
    elif isinstance(op, LogicalAnd): return x and y
    elif isinstance(op, LogicalOr): return x or y
    else: return x != y

# numpy's rules: the remainder has the sign of the divisor, x // 0 is inf or nan
def _divmod(x: float, y: float) -> (float, float):
    r = __builtin_fmod(x, y)
    if y == 0.0: return (fdiv(x, y), r)
    d = (x - r) / y
    if r != 0.0:
        if (y < 0.0) != (r < 0.0):
            r += y
            d -= 1.0
    else: r = __builtin_copysign(0.0, y)
    if d == 0.0: return (__builtin_copysign(0.0, x / y), r)
    f = __builtin_floor(d)
    return (f + 1.0 if d - f > 0.5 else f, r)
# a ** b as numpy calculates it: small whole exponents by multiplying, the others with exp(b * log(a))
def complex_power(a: complex128, b: complex128) -> complex128:
    if b.real == 0.0 and b.imag == 0.0: return complex128(1.0, 0.0)
    if a.real == 0.0 and a.imag == 0.0:
        if b.real > 0.0 and b.imag == 0.0: return complex128(0.0, 0.0)
        return complex128(NAN, NAN)
    if b.imag == 0.0 and b.real > -100.0 and b.real < 100.0 and __builtin_trunc(b.real) == b.real:
        n = __builtin_llrint(__builtin_fabs(b.real))
        p = a
        r = complex128(1.0, 0.0)
        if n == 1 and b.real > 0.0: return a
        while True:
            if n & 1 == 1: r = r * p
            n = n >> 1
            if n == 0: break
            p = p * p
        return complex128(1.0, 0.0) / r if b.real < 0.0 else r
    u, v = _log_size(a.real, a.imag), __builtin_atan2(a.imag, a.real)
    size = __builtin_exp(b.real * u - b.imag * v)
    angle = b.real * v + b.imag * u
    return complex128(size * __builtin_cos(angle), size * __builtin_sin(angle))
def ipow(z, x, y):
    if y < 0: raise ValueError("Integers to negative integer powers are not allowed.")
    r = cast(z, 1)
    b = x
    e = y
    while e > 0:
        if e & 1 == 1: r = r *% b
        b = b *% b
        e = e >> 1
    return r
def _positive(x):
    if isinstance(x, (float, f32)): return x        # never called: gcd() has refused before
    else: return x if x >= 0 else x -% x -% x
def _gcd(x, y):
    a, b = _positive(x), _positive(y)
    while b != 0: a, b = b, a % b
    return _positive(a)

# out[o:o + n] = x[p:p + n] op y[q:q + n]
def pair_row(op, z, out, o: int, x, p: int, y, q: int, n: int):
    if isinstance(op, Add) and isinstance(z, (float, f32)):
        for i in range(n): out[o + i] = x[p + i] + y[q + i]
    elif isinstance(op, Add) and isinstance(z, (int, u8, i32)):
        for i in range(n): out[o + i] = x[p + i] +% y[q + i]
    elif isinstance(op, Sub) and isinstance(z, (float, f32)):
        for i in range(n): out[o + i] = x[p + i] - y[q + i]
    elif isinstance(op, Sub) and isinstance(z, (int, u8, i32)):
        for i in range(n): out[o + i] = x[p + i] -% y[q + i]
    elif isinstance(op, Mul) and isinstance(z, (float, f32)):
        for i in range(n): out[o + i] = x[p + i] * y[q + i]
    elif isinstance(op, Mul) and isinstance(z, (int, u8, i32)):
        for i in range(n): out[o + i] = x[p + i] *% y[q + i]
    elif isinstance(op, Div) and isinstance(z, (float, f32)):
        for i in range(n): out[o + i] = __quotient(x[p + i], y[q + i])
    elif isinstance(op, Pow) and isinstance(z, float):
        for i in range(n): out[o + i] = __builtin_pow(x[p + i], y[q + i])
    elif isinstance(op, Atan2) and isinstance(z, float):
        for i in range(n): out[o + i] = __builtin_atan2(x[p + i], y[q + i])
    elif isinstance(op, Max) and isinstance(z, (int, float, f32, u8, i32)):
        for i in range(n):
            a = x[p + i]
            b = y[q + i]
            out[o + i] = a if (a > b) | (a != a) else b
    elif isinstance(op, Min) and isinstance(z, (int, float, f32, u8, i32)):
        for i in range(n):
            a = x[p + i]
            b = y[q + i]
            out[o + i] = a if (a < b) | (a != a) else b
    elif isinstance(op, And) or isinstance(op, LogicalAnd):
        for i in range(n): out[o + i] = x[p + i] & y[q + i]
    elif isinstance(op, Or) or isinstance(op, LogicalOr):
        for i in range(n): out[o + i] = x[p + i] | y[q + i]
    elif isinstance(op, Xor) or isinstance(op, LogicalXor):
        for i in range(n): out[o + i] = x[p + i] ^ y[q + i]
    elif isinstance(op, Lt):
        for i in range(n): out[o + i] = x[p + i] < y[q + i]
    elif isinstance(op, Le):
        for i in range(n): out[o + i] = x[p + i] <= y[q + i]
    elif isinstance(op, Gt):
        for i in range(n): out[o + i] = x[p + i] > y[q + i]
    elif isinstance(op, Ge):
        for i in range(n): out[o + i] = x[p + i] >= y[q + i]
    elif isinstance(op, Eq):
        for i in range(n): out[o + i] = x[p + i] == y[q + i]
    elif isinstance(op, Ne):
        for i in range(n): out[o + i] = x[p + i] != y[q + i]
    else:
        for i in range(n): out[o +% i] = apply(op, z, x[p +% i], y[q +% i])

# Long rows into a new list on all cores: these return False when there is nothing to gain. y is a list or, with sy == 0, one value.
PARALLEL_CHEAP = 150000
PARALLEL_ROOT = 30000
PARALLEL_HEAVY = 3000
def pair_parallel(op, z, out, x, p: int, sx: int, y, q: int, sy: int, n: int) -> bool:
    if isinstance(op, (Add, Sub, Mul, Div)) and isinstance(z, float):
        if n < PARALLEL_CHEAP or (sx != 1 and sx != 0) or (sy != 1 and sy != 0) or sx + sy == 0: return False
        a = x[p]
        b = y[q]
        if sx == 1 and sy == 1:
            if isinstance(op, Add):
                parallel for i in range(n): out[i] = x[p + i] + y[q + i]
            elif isinstance(op, Sub):
                parallel for i in range(n): out[i] = x[p + i] - y[q + i]
            elif isinstance(op, Mul):
                parallel for i in range(n): out[i] = x[p + i] * y[q + i]
            else:
                parallel for i in range(n): out[i] = __quotient(x[p + i], y[q + i])
        elif sx == 1:
            if isinstance(op, Add):
                parallel for i in range(n): out[i] = x[p + i] + b
            elif isinstance(op, Sub):
                parallel for i in range(n): out[i] = x[p + i] - b
            elif isinstance(op, Mul):
                parallel for i in range(n): out[i] = x[p + i] * b
            else:
                parallel for i in range(n): out[i] = __quotient(x[p + i], b)
        else:
            if isinstance(op, Add):
                parallel for i in range(n): out[i] = a + y[q + i]
            elif isinstance(op, Sub):
                parallel for i in range(n): out[i] = a - y[q + i]
            elif isinstance(op, Mul):
                parallel for i in range(n): out[i] = a * y[q + i]
            else:
                parallel for i in range(n): out[i] = __quotient(a, y[q + i])
        return True
    elif isinstance(op, (Lt, Le, Gt, Ge, Eq, Ne)) and isinstance(z, (int, float)):
        if n < PARALLEL_CHEAP or sx != 1 or (sy != 1 and sy != 0): return False
        b = y[q]
        if isinstance(op, Lt):
            if sy == 1:
                parallel for i in range(n): out[i] = x[p + i] < y[q + i]
            else:
                parallel for i in range(n): out[i] = x[p + i] < b
        elif isinstance(op, Le):
            if sy == 1:
                parallel for i in range(n): out[i] = x[p + i] <= y[q + i]
            else:
                parallel for i in range(n): out[i] = x[p + i] <= b
        elif isinstance(op, Gt):
            if sy == 1:
                parallel for i in range(n): out[i] = x[p + i] > y[q + i]
            else:
                parallel for i in range(n): out[i] = x[p + i] > b
        elif isinstance(op, Ge):
            if sy == 1:
                parallel for i in range(n): out[i] = x[p + i] >= y[q + i]
            else:
                parallel for i in range(n): out[i] = x[p + i] >= b
        elif isinstance(op, Eq):
            if sy == 1:
                parallel for i in range(n): out[i] = x[p + i] == y[q + i]
            else:
                parallel for i in range(n): out[i] = x[p + i] == b
        else:
            if sy == 1:
                parallel for i in range(n): out[i] = x[p + i] != y[q + i]
            else:
                parallel for i in range(n): out[i] = x[p + i] != b
        return True
    elif isinstance(op, (Pow, Atan2, Hypot, Mod, FloorDiv, Logaddexp)) and isinstance(z, float) or isinstance(op, (Mod, FloorDiv)) and isinstance(z, int):
        if n < (PARALLEL_HEAVY if isinstance(z, float) else PARALLEL_ROOT): return False
        parallel for i in range(n): out[i] = apply(op, z, x[p + i * sx], y[q + i * sy])
        return True
    else: return False

# The same for a[o:o + n] op= y, one value (sy == 0) or a row of another list
def inplace_parallel(op, z, a, o: int, y, q: int, sy: int, n: int) -> bool:
    if isinstance(op, (Add, Sub, Mul, Div)) and isinstance(z, float):
        if n < PARALLEL_CHEAP or y is a: return False
        d = q - o
        b = y[q]
        if sy == 0:
            if isinstance(op, Add):
                parallel for i in range(o, o + n): a[i] = a[i] + b
            elif isinstance(op, Sub):
                parallel for i in range(o, o + n): a[i] = a[i] - b
            elif isinstance(op, Mul):
                parallel for i in range(o, o + n): a[i] = a[i] * b
            else:
                parallel for i in range(o, o + n): a[i] = __quotient(a[i], b)
        else:
            if isinstance(op, Add):
                parallel for i in range(o, o + n): a[i] = a[i] + y[d + i]
            elif isinstance(op, Sub):
                parallel for i in range(o, o + n): a[i] = a[i] - y[d + i]
            elif isinstance(op, Mul):
                parallel for i in range(o, o + n): a[i] = a[i] * y[d + i]
            else: return False
        return True
    else: return False

BLOCK = 512
# out[o], out[o + so], ... = x[p] op y[q], x[p + sx] op y[q + sy], ...
def pair_strided(op, z, out, o: int, so: int, x, p: int, sx: int, y, q: int, sy: int, n: int):
    if n <= 0: return
    m = min(n, BLOCK)
    # buffers for what does not lie side by side
    bx = new(m if sx != 1 else 0, z)
    by = new(m if sy != 1 else 0, z)
    if sx == 0: fill_row(bx, 0, 1, x[p], m)
    if sy == 0: fill_row(by, 0, 1, y[q], m)
    if so == 1:
        for k in range(0, n, BLOCK): _pair_block(op, z, out, o + k, x, p + k * sx, sx, y, q + k * sy, sy, bx, by, min(n - k, BLOCK))
    else:
        bo = new(m, zero_of(out))
        for k in range(0, n, BLOCK):
            w = min(n - k, BLOCK)
            _pair_block(op, z, bo, 0, x, p + k * sx, sx, y, q + k * sy, sy, bx, by, w)
            copy_row(out, o + k * so, so, bo, 0, 1, w)
def _pair_block(op, z, out, o: int, x, p: int, sx: int, y, q: int, sy: int, bx, by, n: int):
    if sx != 0 and sx != 1: copy_row(bx, 0, 1, x, p, sx, n)
    if sy != 0 and sy != 1: copy_row(by, 0, 1, y, q, sy, n)
    pair_row(op, z, out, o, x if sx == 1 else bx, p if sx == 1 else 0, y if sy == 1 else by, q if sy == 1 else 0, n)

# The same for any number of dimensions. The loop over the last one is the innermost.
def pair_all(op, z, out, o: int, so, x, p: int, sx, y, q: int, sy, shape):
    if isinstance(shape, ((),)): out[o] = apply(op, z, x[p], y[q])
    elif isinstance(shape, tuple[int]):
        if so[0] == 1 and sx[0] == 1 and sy[0] == 1: pair_row(op, z, out, o, x, p, y, q, shape[0])
        else: pair_strided(op, z, out, o, so[0], x, p, sx[0], y, q, sy[0], shape[0])
    else:
        for i in range(shape[0]):
            pair_all(op, z, out, o + i * so[0], so[1:], x, p + i * sx[0], sx[1:], y, q + i * sy[0], sy[1:], shape[1:])

# ---------------------------------------------------------------- operations on one value

struct Neg: pass
struct Abs: pass
struct Sqrt: pass
struct Cbrt: pass
struct Square: pass
struct Exp: pass
struct Exp2: pass
struct Expm1: pass
struct Log: pass
struct Log2: pass
struct Log10: pass
struct Log1p: pass
struct Sin: pass
struct Cos: pass
struct Tan: pass
struct Asin: pass
struct Acos: pass
struct Atan: pass
struct Sinh: pass
struct Cosh: pass
struct Tanh: pass
struct Asinh: pass
struct Acosh: pass
struct Atanh: pass
struct Floor: pass
struct Ceil: pass
struct Trunc: pass
struct Rint: pass
struct Sign: pass
struct Reciprocal: pass
struct Invert: pass
struct LogicalNot: pass
struct IsNan: pass
struct IsInf: pass
struct IsFinite: pass
struct Signbit: pass
struct Spacing: pass

# tanh without a branch, so that a loop calculates several at once: with e = exp(-2 |x|) - 1 it is -e / (2 + e).
# exp(y) - 1 for y = k log(2) + r is (2 ** k) * (exp(r) - 1) + (2 ** k - 1), and a polynomial gives exp(r) - 1 for |r| < 0.35
@inline
def tanh_of(x: float) -> float:
    a = -2.0 * __builtin_fabs(x)
    # -80 for everything below: written with a mask, because the C compiler makes a jump of `if`, and no vectors then
    far = 0 -% int(a < -80.0)
    y = f64_from(f64_bits(a) & ~far | f64_bits(-80.0) & far)
    b = y * 1.4426950408889634 + 6755399441055744.0         # 1.5 * 2 ** 52: k stands in the lowest bits now
    k = b - 6755399441055744.0
    r = (y - k * 0.6931471803691238) - k * 1.9082149292705877e-10
    s = r * r
    s2 = s * s
    c = (0.16666666666666666 + r * 0.041666666666666664) + s * (0.008333333333333333 + r * 0.001388888888888889)
    d = (0.0001984126984126984 + r * 2.48015873015873e-05) + s * (2.7557319223985893e-06 + r * 2.755731922398589e-07)
    f = (2.505210838544172e-08 + r * 2.08767569878681e-09) + s * (1.6059043836821613e-10 + r * 1.1470745597729725e-11)
    g = s * (0.5 + r * (c + s2 * (d + s2 * f)))
    unit = f64_from((f64_bits(b) +% 1023) *% 4503599627370496)
    # each sum with what its rounding has lost: h + l is e, m + n is 2 + e
    p = r + g
    v = unit * p
    w = unit - 1.0
    h = w + v
    l = (v - (h - w)) + unit * (g - (p - r))
    m = 2.0 + h
    n = (h - (m - 2.0)) + l
    q = __quotient(h, m)
    return __builtin_copysign(q + __quotient(l - q * n, m), x)
# The type the operand of an operation is converted to, and the type of the result
def operand1(op, z):
    if isinstance(z, bool) and isinstance(op, (Neg, Sign)): return _no_negative() if isinstance(op, Neg) else _no_sign()
    elif isinstance(op, (Reciprocal, Square)) and isinstance(z, bool): return i8(0)
    elif isinstance(op, (Neg, Abs, Square, Sign, Reciprocal)): return z
    elif isinstance(op, (Floor, Ceil, Trunc)) and isinstance(z, complex128): return _unsupported(z, "floor" if isinstance(op, Floor) else "ceil" if isinstance(op, Ceil) else "trunc")
    elif isinstance(op, Rint): return z if isinstance(z, (float, f32, complex128)) else f32(0) if isinstance(z, (i16, u16)) else 0.0
    elif isinstance(op, (Floor, Ceil, Trunc)): return z
    elif isinstance(op, LogicalNot): return False
    elif isinstance(op, Invert): return z
    elif isinstance(z, (float, f32, complex128)): return z
    elif isinstance(z, (i16, u16)): return f32(0)
    else: return 0.0
def result1(op, z):
    if isinstance(op, (IsNan, IsInf, IsFinite, Signbit, LogicalNot)): return False
    elif isinstance(op, Abs) and isinstance(z, complex128): return 0.0
    else: return z

# The same functions for complex numbers, with numpy's branch cuts
def _both_times(z: complex128, f: float) -> complex128: return complex128(z.real * f, z.imag * f)
def _complex_call(op, z: complex128) -> complex128:
    x, y = z.real, z.imag
    if isinstance(op, Exp):
        r = __builtin_exp(x)
        return complex128(r, y) if y == 0.0 else complex128(r * __builtin_cos(y), r * __builtin_sin(y))
    elif isinstance(op, Exp2): return _complex_call(Exp(), _both_times(z, 0.6931471805599453))
    elif isinstance(op, Expm1):
        s = __builtin_sin(y / 2.0)
        return complex128(__builtin_expm1(x) * __builtin_cos(y) - 2.0 * s * s, __builtin_exp(x) * __builtin_sin(y))
    elif isinstance(op, Log): return complex128(_log_size(x, y), __builtin_atan2(y, x))
    elif isinstance(op, Log2): return _both_times(_complex_call(Log(), z), 1.4426950408889634)
    elif isinstance(op, Log10): return _both_times(_complex_call(Log(), z), 0.4342944819032518)
    elif isinstance(op, Log1p): return complex128(_log_size(x + 1.0, y), __builtin_atan2(y, x + 1.0))
    elif isinstance(op, Sin): return complex128(__builtin_sin(x) * __builtin_cosh(y), __builtin_cos(x) * __builtin_sinh(y))
    elif isinstance(op, Cos): return complex128(__builtin_cos(x) * __builtin_cosh(y), -__builtin_sin(x) * __builtin_sinh(y))
    elif isinstance(op, Tan): return _turned_back(_complex_call(Tanh(), _turned(z)))
    elif isinstance(op, Sinh): return complex128(__builtin_sinh(x) * __builtin_cos(y), __builtin_cosh(x) * __builtin_sin(y))
    elif isinstance(op, Cosh): return complex128(__builtin_cosh(x) * __builtin_cos(y), __builtin_sinh(x) * __builtin_sin(y))
    elif isinstance(op, Tanh):
        if __builtin_fabs(x) > 22.0: return complex128(__builtin_copysign(1.0, x), 4.0 * __builtin_sin(y) * __builtin_cos(y) * __builtin_exp(-2.0 * __builtin_fabs(x)))
        t = __builtin_tan(y)
        s = __builtin_sinh(x)
        b = 1.0 + t * t
        d = 1.0 + b * s * s
        return complex128(b * __builtin_sqrt(1.0 + s * s) * s / d, t / d)
    elif isinstance(op, Asin):
        a, b = _csqrt(complex128(1.0 - x, -y)), _csqrt(complex128(1.0 + x, y))
        return complex128(__builtin_atan2(x, a.real * b.real - a.imag * b.imag), __builtin_asinh(a.real * b.imag - a.imag * b.real))
    elif isinstance(op, Acos):
        a, b = _csqrt(complex128(1.0 - x, -y)), _csqrt(complex128(1.0 + x, y))
        return complex128(2.0 * __builtin_atan2(a.real, b.real), __builtin_asinh(b.real * a.imag - b.imag * a.real))
    elif isinstance(op, Atan): return _turned_back(_complex_call(Atanh(), _turned(z)))
    elif isinstance(op, Asinh): return _turned_back(_complex_call(Asin(), _turned(z)))
    elif isinstance(op, Acosh):
        a, b = _csqrt(complex128(x - 1.0, y)), _csqrt(complex128(x + 1.0, y))
        return complex128(__builtin_asinh(a.real * b.real + a.imag * b.imag), 2.0 * __builtin_atan2(a.imag, b.real))
    elif isinstance(op, Atanh):
        d = (1.0 - x) * (1.0 - x) + y * y
        return complex128(0.25 * __builtin_log1p(4.0 * x / d) if d != 0.0 else 1e999, 0.5 * __builtin_atan2(2.0 * y, (1.0 - x) * (1.0 + x) - y * y))
    else: return _unsupported(z, "cbrt")
# i * z and -i * z
def _turned(z: complex128) -> complex128: return complex128(-z.imag, z.real)
def _turned_back(z: complex128) -> complex128: return complex128(z.imag, -z.real)
# The logarithm of the absolute value, also close to 1
def _log_size(x: float, y: float) -> float:
    r = __builtin_hypot(x, y)
    if r > 0.5 and r < 2.0:
        a, b = max(__builtin_fabs(x), __builtin_fabs(y)), min(__builtin_fabs(x), __builtin_fabs(y))
        return __builtin_log1p((a - 1.0) * (a + 1.0) + b * b) / 2.0
    return __builtin_log(r) if r > 0.0 else -1e999 if r == 0.0 else r

# A function of the C library
def _call(op, x: float) -> float:
    if isinstance(op, Cbrt): return __builtin_cbrt(x)
    elif isinstance(op, Exp): return __builtin_exp(x)
    elif isinstance(op, Exp2): return __builtin_exp2(x)
    elif isinstance(op, Expm1): return __builtin_expm1(x)
    elif isinstance(op, Log): return __builtin_log(x)
    elif isinstance(op, Log2): return __builtin_log2(x)
    elif isinstance(op, Log10): return __builtin_log10(x)
    elif isinstance(op, Log1p): return __builtin_log1p(x)
    elif isinstance(op, Sin): return __builtin_sin(x)
    elif isinstance(op, Cos): return __builtin_cos(x)
    elif isinstance(op, Tan): return __builtin_tan(x)
    elif isinstance(op, Asin): return __builtin_asin(x)
    elif isinstance(op, Acos): return __builtin_acos(x)
    elif isinstance(op, Atan): return __builtin_atan(x)
    elif isinstance(op, Sinh): return __builtin_sinh(x)
    elif isinstance(op, Cosh): return __builtin_cosh(x)
    elif isinstance(op, Tanh): return tanh_of(x)
    elif isinstance(op, Asinh): return __builtin_asinh(x)
    elif isinstance(op, Acosh): return __builtin_acosh(x)
    else: return __builtin_atanh(x)

def apply1(op, z, x):
    if isinstance(op, Neg):
        if isinstance(z, (float, f32, complex128)): return -x
        elif isinstance(z, bool): return x
        else: return cast(z, 0) -% x
    elif isinstance(op, Abs):
        if isinstance(z, complex128): return abs(x)
        elif isinstance(z, (float, f32)): return cast(z, __builtin_fabs(x))
        elif isinstance(z, (bool, u8, u16, u32, u64)): return x
        else: return x if x >= 0 else cast(z, 0) -% x
    elif isinstance(op, Square): return apply(Mul(), z, x, x)
    elif isinstance(op, Sqrt):
        if isinstance(z, complex128): return _csqrt(x)
        else: return cast(z, __builtin_sqrt(x))
    elif isinstance(op, Floor):
        if isinstance(z, (float, f32)): return cast(z, __builtin_floor(x))
        else: return x
    elif isinstance(op, Ceil):
        if isinstance(z, (float, f32)): return cast(z, __builtin_ceil(x))
        else: return x
    elif isinstance(op, Trunc):
        if isinstance(z, (float, f32)): return cast(z, __builtin_trunc(x))
        else: return x
    elif isinstance(op, Rint):
        if isinstance(z, (float, f32)): return cast(z, __builtin_rint(x))
        elif isinstance(z, complex128): return complex128(__builtin_rint(x.real), __builtin_rint(x.imag))
        else: return x
    elif isinstance(op, Sign):
        if isinstance(z, (float, f32)): return cast(z, 1 if x > 0.0 else -1 if x < 0.0 else 0) if x == x else x
        elif isinstance(z, bool): return x
        elif isinstance(z, complex128): return x / abs(x) if x != 0.0 else x
        else: return cast(z, 1 if x > 0 else -1 if x < 0 else 0)
    elif isinstance(op, Reciprocal):
        if isinstance(z, (float, f32, complex128)): return apply(Div(), z, one_like(z), x)
        else: return x if x == 1 or int(x) == -1 else cast(z, 1e999) if x == 0 else x -% x
    elif isinstance(op, Invert):
        if isinstance(z, bool): return not x
        else: return ~x
    elif isinstance(op, LogicalNot): return not x
    elif isinstance(op, IsNan):
        if isinstance(z, complex128): return x.real != x.real or x.imag != x.imag
        else: return x != x
    elif isinstance(op, IsInf):
        if isinstance(z, complex128): return x.real - x.real != 0.0 and x.real == x.real or x.imag - x.imag != 0.0 and x.imag == x.imag
        else: return x - x != 0.0 and x == x
    elif isinstance(op, IsFinite):
        if isinstance(z, complex128): return x.real - x.real == 0.0 and x.imag - x.imag == 0.0
        else: return x - x == 0.0
    elif isinstance(op, Signbit): return __builtin_copysign(1.0, x) < 0.0
    # (the distance to the next number away from zero)
    elif isinstance(op, Spacing):
        if x - x != 0.0: return x - x
        elif isinstance(z, f32): return __builtin_nextafterf(x, cast(z, -1e999 if x < 0.0 else 1e999)) - x
        else: return __builtin_nextafter(x, -1e999 if x < 0.0 else 1e999) - x
    elif isinstance(z, complex128): return _complex_call(op, x)
    else: return cast(z, _call(op, x))
def _csqrt(x: complex128) -> complex128:
    r = __builtin_hypot(x.real, x.imag)
    if r == 0.0: return complex128(0.0, x.imag)
    a = __builtin_sqrt((r + __builtin_fabs(x.real)) / 2.0)
    b = __builtin_fabs(x.imag) / (2.0 * a)
    if x.real >= 0.0: return complex128(a, __builtin_copysign(b, x.imag))
    return complex128(b, __builtin_copysign(a, x.imag))

def one_row(op, z, out, o: int, x, p: int, n: int):
    if isinstance(op, Neg) and isinstance(z, (float, f32)):
        for i in range(n): out[o + i] = -x[p + i]
    elif isinstance(op, Abs) and isinstance(z, float):
        for i in range(n): out[o + i] = __builtin_fabs(x[p + i])
    elif isinstance(op, Abs) and isinstance(z, int):
        for i in range(n): out[o + i] = x[p + i] if x[p + i] >= 0 else 0 -% x[p + i]
    elif isinstance(op, Tanh) and isinstance(z, float):
        for i in range(n): out[o + i] = tanh_of(x[p + i])
    elif isinstance(op, Sqrt) and isinstance(z, float):
        for i in range(n): out[o + i] = __builtin_sqrt(x[p + i])
    elif isinstance(op, Square) and isinstance(z, (float, f32)):
        for i in range(n): out[o + i] = x[p + i] * x[p + i]
    elif isinstance(op, Square) and isinstance(z, int):
        for i in range(n): out[o + i] = x[p + i] *% x[p + i]
    elif isinstance(op, Floor) and isinstance(z, float):
        for i in range(n): out[o + i] = __builtin_floor(x[p + i])
    elif isinstance(op, Ceil) and isinstance(z, float):
        for i in range(n): out[o + i] = __builtin_ceil(x[p + i])
    elif isinstance(op, Rint) and isinstance(z, float):
        for i in range(n): out[o + i] = __builtin_rint(x[p + i])
    elif isinstance(op, IsNan) and isinstance(z, float):
        for i in range(n): out[o + i] = x[p + i] != x[p + i]
    elif isinstance(op, LogicalNot) or (isinstance(op, Invert) and isinstance(z, bool)):
        # "not" of a list of bools is not vectorised by gcc 16, but "^" of two is
        pair_strided(Xor(), False, out, o, 1, x, p, 1, [True], 0, 0, n)
    else:
        for i in range(n): out[o +% i] = apply1(op, z, x[p +% i])

def one_parallel(op, z, out, x, p: int, n: int) -> bool:
    if isinstance(op, Sqrt) and isinstance(z, float):
        if n < PARALLEL_ROOT: return False
        parallel for i in range(n): out[i] = __builtin_sqrt(x[p + i])
        return True
    elif isinstance(op, (Neg, Abs, Square, Floor, Ceil, Trunc, Rint, Sign, Reciprocal, Invert, LogicalNot, IsNan, IsInf, IsFinite, Signbit)): return False
    elif isinstance(op, Tanh) and isinstance(z, float):
        if n < PARALLEL_ROOT: return False
        parallel for i in range(n): out[i] = tanh_of(x[p + i])
        return True
    elif isinstance(z, float):
        if n < PARALLEL_HEAVY: return False
        parallel for i in range(n): out[i] = _call(op, x[p + i])
        return True
    else: return False

# ---------------------------------------------------------------- reductions of a row to one value

# Pairwise summation with numpy's block structure, so that the results agree to the last bit
# Elements that lie side by side: the same sums as below. Only here the C compiler sees neighbours, and makes vectors of the eight.
def _sum_beside[T](x: list[T], p: int, n: int) -> T:
    if n <= 128:
        end = p + n // 8 * 8
        r0 = r1 = r2 = r3 = r4 = r5 = r6 = r7 = T(0)
        for i in range(p, end, 8):
            r0 += x[i]
            r1 += x[i + 1]
            r2 += x[i + 2]
            r3 += x[i + 3]
            r4 += x[i + 4]
            r5 += x[i + 5]
            r6 += x[i + 6]
            r7 += x[i + 7]
        r = ((r0 + r1) + (r2 + r3)) + ((r4 + r5) + (r6 + r7))
        for i in range(end, p + n): r += x[i]
        return r
    h = n // 2
    h -= h % 8
    return _sum_beside(x, p, h) + _sum_beside(x, p + h, n - h)
def sum_float[T](x: list[T], p: int, s: int, n: int) -> T:
    if s == 1 and n >= 8: return _sum_beside(x, p, n)
    if n < 8:
        r = T(0)
        for i in range(n): r += x[p +% i *% s]
        return r
    if n <= 128:
        r0 = x[p]
        r1 = x[p +% s]
        r2 = x[p +% 2 *% s]
        r3 = x[p +% 3 *% s]
        r4 = x[p +% 4 *% s]
        r5 = x[p +% 5 *% s]
        r6 = x[p +% 6 *% s]
        r7 = x[p +% 7 *% s]
        s2 = s +% s
        s4 = s2 +% s2
        i = p +% 8 *% s
        for _ in range(n // 8 - 1):
            j = i +% s4
            r0 += x[i]
            r1 += x[i +% s]
            r2 += x[i +% s2]
            r3 += x[i +% s2 +% s]
            r4 += x[j]
            r5 += x[j +% s]
            r6 += x[j +% s2]
            r7 += x[j +% s2 +% s]
            i = j +% s4
        r = ((r0 + r1) + (r2 + r3)) + ((r4 + r5) + (r6 + r7))
        for k in range(n // 8 * 8, n): r += x[p +% k *% s]
        return r
    h = n // 2
    h -= h % 8
    return sum_float(x, p, s, h) + sum_float(x, p + h * s, s, n - h)
# The two halves of a long row, and theirs, on all cores
def _halves(p: int, s: int, n: int, depth: int, at: list[int], size: list[int]):
    if depth == 0:
        at.append(p)
        size.append(n)
        return
    h = n // 2
    h -= h % 8
    _halves(p, s, h, depth - 1, at, size)
    _halves(p + h * s, s, n - h, depth - 1, at, size)
# The pieces of n elements that several cores add up: where they begin, and how long they are
def pieces(p: int, s: int, n: int) -> (list[int], list[int]):
    at: list[int] = []
    size: list[int] = []
    _halves(p, s, n, 6, at, size)
    return (at, size)
def _sum_parallel[T](x: list[T], p: int, s: int, n: int) -> T:
    at, size = pieces(p, s, n)
    part = [T(0)] * len(at)
    parallel for i in range(len(at)): part[i] = sum_float(x, at[i], s, size[i])
    return joined(part)
# The sum of all pieces, neighbours first
def joined[T](part: list[T]) -> T:
    k = len(part)
    while k > 1:
        k //= 2
        for i in range(k): part[i] = part[2 * i] + part[2 * i + 1]
    return part[0]

# The same for complex numbers, whose parts are added up side by side
def _sum_complex(x: list[complex128], p: int, s: int, n: int) -> complex128:
    if n > 64:
        h = 2 * n // 2
        h = (h - h % 8) // 2
        return _plus(_sum_complex(x, p, s, h), _sum_complex(x, p + h * s, s, n - h))
    a, b = 0.0, 0.0
    m = n // 4 * 4
    if m > 0:
        r0, r1, r2, r3 = x[p], x[p + s], x[p + 2 * s], x[p + 3 * s]
        for i in range(4, m, 4):
            q = p + i * s
            r0 = _plus(r0, x[q])
            r1 = _plus(r1, x[q + s])
            r2 = _plus(r2, x[q + 2 * s])
            r3 = _plus(r3, x[q + 3 * s])
        a = (r0.real + r1.real) + (r2.real + r3.real)
        b = (r0.imag + r1.imag) + (r2.imag + r3.imag)
    for i in range(m, n):
        a += x[p + i * s].real
        b += x[p + i * s].imag
    return complex128(a, b)
def sum_row(z, x, p: int, s: int, n: int):
    if isinstance(z, complex128): return _sum_complex(x, p, s, n)
    elif isinstance(z, (float, f32)): return sum_float(x, p, s, n) if n < PARALLEL_CHEAP else _sum_parallel(x, p, s, n)
    elif isinstance(z, bool):
        r = 0
        if s == 1:
            for i in range(n): r = r +% (1 if x[p + i] else 0)
        else:
            for i in range(n): r = r +% (1 if x[p +% i *% s] else 0)
        return r
    else:
        r = 0
        if s == 1:
            for i in range(n): r = r +% cast(0, x[p + i])
        else:
            for i in range(n): r = r +% cast(0, x[p +% i *% s])
        return r
def prod_row(z, x, p: int, s: int, n: int):
    if isinstance(z, (float, f32, complex128)):
        r = one_like(z)
        for i in range(n): r = r * x[p +% i *% s]
        return r
    else:
        r = 1
        for i in range(n): r = r *% cast(0, x[p +% i *% s])
        return r

# The largest or smallest element; nan when there is one
def _extreme(op, z, x, p: int, s: int, n: int):
    r = x[p]
    for i in range(1, n):
        v = x[p +% i *% s]
        if isinstance(op, Max): r = r if (r > v) | (r != r) else v
        else: r = r if (r < v) | (r != r) else v
    return r
def extreme_row(op, z, x, p: int, s: int, n: int):
    if n >= PARALLEL_CHEAP and isinstance(z, (int, float)):
        k = 64
        part = new(k, z)
        parallel for i in range(k): part[i] = _extreme_part(op, z, x, p + n * i // k * s, s, n * (i + 1) // k - n * i // k)
        return _extreme(op, z, part, 0, 1, k)
    return _extreme_part(op, z, x, p, s, n)
def _extreme_part(op, z, x, p: int, s: int, n: int):
    if n <= 0: raise ValueError(f"zero-size array to reduction operation {'maximum' if isinstance(op, Max) else 'minimum'} which has no identity")
    if s != 1 or n < 64: return _extreme(op, z, x, p, s, n)
    if isinstance(z, (int, float, u8, f32, i32)):
        # many lanes side by side, so that the loop vectorises
        w = min(n // 2, 256)
        lanes = x[p:p + w]
        k = p + w
        end = p + n
        while k < end:
            m = min(w, end - k)
            if isinstance(op, Max):
                for j in range(m):
                    a = lanes[j]
                    b = x[k + j]
                    lanes[j] = a if (a > b) | (a != a) else b
            else:
                for j in range(m):
                    a = lanes[j]
                    b = x[k + j]
                    lanes[j] = a if (a < b) | (a != a) else b
            k += w
        return _extreme(op, z, lanes, 0, 1, w)
    else: return _extreme(op, z, x, p, s, n)
# The place of the largest or smallest element
def arg_row(op, z, x, p: int, s: int, n: int) -> int:
    if n >= PARALLEL_CHEAP and isinstance(z, (int, float)):
        k = 64
        part = [0] * k
        parallel for i in range(k): part[i] = n * i // k + _arg_part(op, z, x, p + n * i // k * s, s, n * (i + 1) // k - n * i // k)
        best = part[0]
        for i in part:
            a = x[p + best * s]
            b = x[p + i * s]
            if a == a and (b != b or (b > a if isinstance(op, Max) else b < a)): best = i
        return best
    return _arg_part(op, z, x, p, s, n)
def _arg_part(op, z, x, p: int, s: int, n: int) -> int:
    if n >= 32: return find_row(x, p, s, n, _extreme_part(op, z, x, p, s, n))
    k = 0
    r = x[p]
    for i in range(1, n):
        v = x[p +% i *% s]
        if (v > r if isinstance(op, Max) else v < r) or (v != v and r == r):
            r = v
            k = i
    return k
# The place of the first v, or of the first nan when v is nan
def find_row(x, p: int, s: int, n: int, v) -> int:
    k = 0
    if s == 1 and n > 64:
        # whole blocks without a hit
        while k < n:
            m = min(1024, n - k)
            q = p + k
            hits = 0
            if v == v:
                for i in range(m): hits = hits +% (1 if x[q + i] == v else 0)
            else:
                for i in range(m): hits = hits +% (1 if x[q + i] != x[q + i] else 0)
            if hits: break
            k += m
    for i in range(k, n):
        y = x[p +% i *% s]
        if y == v or (y != y and v != v): return i
    return -1

def any_row(x, p: int, s: int, n: int) -> bool:
    k = 0
    while k < n:
        m = min(1024, n - k)
        q = p +% k *% s
        hits = 0
        if s == 1:
            for i in range(m): hits = hits +% (1 if x[q + i] != 0 else 0)
        else:
            for i in range(m): hits = hits +% (1 if x[q +% i *% s] != 0 else 0)
        if hits: return True
        k += m
    return False
def all_row(x, p: int, s: int, n: int) -> bool:
    k = 0
    while k < n:
        m = min(1024, n - k)
        q = p +% k *% s
        gaps = 0
        if s == 1:
            for i in range(m): gaps = gaps +% (1 if x[q + i] == 0 else 0)
        else:
            for i in range(m): gaps = gaps +% (1 if x[q +% i *% s] == 0 else 0)
        if gaps: return False
        k += m
    return True

# Neighbouring numbers: eight sums, each over an eighth of the row, so that the bounds are checked once before the loop
def _dot_eighths(z, x, p: int, y, q: int, n: int):
    m = n // 8
    r0, r1, r2, r3 = cast(z, 0), cast(z, 0), cast(z, 0), cast(z, 0)
    r4, r5, r6, r7 = cast(z, 0), cast(z, 0), cast(z, 0), cast(z, 0)
    p1, p2, p3, p4, p5, p6, p7 = p + m, p + 2 * m, p + 3 * m, p + 4 * m, p + 5 * m, p + 6 * m, p + 7 * m
    q1, q2, q3, q4, q5, q6, q7 = q + m, q + 2 * m, q + 3 * m, q + 4 * m, q + 5 * m, q + 6 * m, q + 7 * m
    for i in range(m):
        r0 += x[p + i] * y[q + i]
        r1 += x[p1 + i] * y[q1 + i]
        r2 += x[p2 + i] * y[q2 + i]
        r3 += x[p3 + i] * y[q3 + i]
        r4 += x[p4 + i] * y[q4 + i]
        r5 += x[p5 + i] * y[q5 + i]
        r6 += x[p6 + i] * y[q6 + i]
        r7 += x[p7 + i] * y[q7 + i]
    for i in range(8 * m, n): r0 += x[p + i] * y[q + i]
    return ((r0 + r1) + (r2 + r3)) + ((r4 + r5) + (r6 + r7))
# Sum of products
def dot_row(z, x, p: int, s: int, y, q: int, t: int, n: int):
    if isinstance(z, (float, f32)):
        if n >= PARALLEL_CHEAP:
            k = 64
            part = new(k, z)
            parallel for i in range(k): part[i] = dot_row(z, x, p + n * i // k * s, s, y, q + n * i // k * t, t, n * (i + 1) // k - n * i // k)
            return sum_float(part, 0, 1, k)
        if s == 1 and t == 1 and n >= 24: return _dot_eighths(z, x, p, y, q, n)
        r0 = cast(z, 0)
        r1 = cast(z, 0)
        r2 = cast(z, 0)
        r3 = cast(z, 0)
        r4 = cast(z, 0)
        r5 = cast(z, 0)
        r6 = cast(z, 0)
        r7 = cast(z, 0)
        i = p
        j = q
        s2 = s +% s
        s4 = s2 +% s2
        t2 = t +% t
        t4 = t2 +% t2
        for _ in range(n // 8):
            r0 += x[i] * y[j]
            r1 += x[i +% s] * y[j +% t]
            r2 += x[i +% s2] * y[j +% t2]
            r3 += x[i +% s2 +% s] * y[j +% t2 +% t]
            i = i +% s4
            j = j +% t4
            r4 += x[i] * y[j]
            r5 += x[i +% s] * y[j +% t]
            r6 += x[i +% s2] * y[j +% t2]
            r7 += x[i +% s2 +% s] * y[j +% t2 +% t]
            i = i +% s4
            j = j +% t4
        r = ((r0 + r1) + (r2 + r3)) + ((r4 + r5) + (r6 + r7))
        for k in range(n // 8 * 8, n): r += x[p +% k *% s] * y[q +% k *% t]
        return r
    elif isinstance(z, bool):
        for k in range(n):
            if x[p +% k *% s] and y[q +% k *% t]: return True
        return False
    else:
        r = zero_of(x)
        for k in range(n): r = apply(Add(), z, r, apply(Mul(), z, x[p +% k *% s], y[q +% k *% t]))
        return r

# ---------------------------------------------------------------- sorting

# Sorted copy of a row; nan goes to the end
def sorted_row[T](z: T, x: list[T], p: int, s: int, n: int) -> list[T]:
    xs = x[p:p + n] if s == 1 else [x[p +% i *% s] for i in range(n)]
    sort_list(z, xs)
    return xs
def sort_list[T](z: T, xs: list[T]):
    if isinstance(z, (float, f32)):
        # numbers to the front, nan to the end
        k = 0
        for i in range(len(xs)):
            if xs[i] != xs[i]: k += 1
        if k:
            m = len(xs) - k
            ys = [v for v in xs if v == v]
            nan = [v for v in xs if v != v]
            ys.sort()
            for i in range(m): xs[i] = ys[i]
            for i in range(k): xs[m + i] = nan[i]
            return
    _sort_parallel(xs)
# The elements of a long list in 32 ranges of ascending values. Each range keeps the order of its elements, so that sorting
# the ranges, on all cores, sorts the list.
struct _Ranges:
    group: list[u8]     # the range of each element
    start: list[int]    # how many elements lie in the ranges before, one number more than ranges
def _ranges[T](xs: list[T]) -> _Ranges:
    n = len(xs)
    some = [xs[n * i // 1024] for i in range(1024)]
    some.sort()
    edge = [some[32 * i + 31] for i in range(31)]
    group = [u8(0)] * n
    e7, e15, e23 = edge[7], edge[15], edge[23]
    parallel for i in range(n):
        x = xs[i]
        k = 16 if x > e15 else 0
        k += 8 if x > (e23 if k else e7) else 0
        k += 4 if x > edge[k + 3] else 0
        k += 2 if x > edge[k + 1] else 0
        k += 1 if x > edge[k] else 0
        group[i] = u8(k)
    start = [0] * 33
    for g in group:
        k = int(g) + 1
        start[k] = start[k] +% 1
    for i in range(32): start[i + 1] += start[i]
    return _Ranges(group, start)
LONG = 60000
def _sort_parallel[T](xs: list[T]):
    n = len(xs)
    if n < LONG:
        xs.sort()
        return
    r = _ranges(xs)
    start = r.start
    at = start[:]
    ys = [xs[0]] * n
    for i in range(n):
        g = int(r.group[i])
        k = at[g]
        ys[k] = xs[i]
        at[g] = k +% 1
    parts = parallel [_sorted(ys[start[i]:start[i + 1]]) for i in range(32)]
    k = 0
    for part in parts:
        for i in range(len(part)): xs[k + i] = part[i]
        k += len(part)
def _sorted[T](xs: list[T]) -> list[T]:
    xs.sort()
    return xs
def _argsort_parallel[T](xs: list[T]) -> list[int]:
    n = len(xs)
    r = _ranges(xs)
    start = r.start
    at = start[:]
    order = [0] * n
    for i in range(n):
        g = int(r.group[i])
        k = at[g]
        order[k] = i
        at[g] = k +% 1
    parts = parallel [_sorted_places(xs, order[start[i]:start[i + 1]]) for i in range(32)]
    k = 0
    for part in parts:
        for i in range(len(part)): order[k + i] = part[i]
        k += len(part)
    return order
def _sorted_places[T](xs: list[T], order: list[int]) -> list[int]:
    order.sort(key=lambda i: xs[i])
    return order

# The places of the elements in ascending order; equal elements keep their order
def argsort_row[T](z: T, x: list[T], p: int, s: int, n: int) -> list[int]:
    order = list(range(n))
    if isinstance(z, (float, f32)):
        if any_nan(x, p, s, n):
            good = [i for i in order if x[p + i * s] == x[p + i * s]]
            good.sort(key=lambda i: x[p + i * s])
            return good + [i for i in order if x[p + i * s] != x[p + i * s]]
    if n >= LONG and isinstance(z, (float, int)): return _argsort_parallel([x[p +% i *% s] for i in range(n)])
    if s == 1 and p == 0: order.sort(key=lambda i: x[i])
    else: order.sort(key=lambda i: x[p + i * s])
    return order
def any_nan(x, p: int, s: int, n: int) -> bool:
    for i in range(n):
        if x[p +% i *% s] != x[p +% i *% s]: return True
    return False
