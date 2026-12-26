# Mathematical functions and constants.
#
#   import math
#   print(math.sqrt(2), math.floor(-2.5), math.gcd(12, 18, 27), math.dist((0, 0), (3, 4)))
#   print(math.fsum([0.1] * 10), math.prod(range(1, 6)), math.frexp(10.0))
#
# floor, ceil and trunc give an int, and leave ints unchanged; for a Fraction or Decimal they give its result. As in Python the functions raise
# ValueError where there is no result (sqrt(-1), acos(2)) and OverflowError where it is too large (exp(1000)). Difference from Python: factorial, comb, perm and prod of ints raise
# OverflowError beyond 64 bits; the module bigint has versions without a limit.

pi = 3.141592653589793
e = 2.718281828459045
tau = 6.283185307179586
inf = float("inf")
nan = float("nan")

# As in Python: ValueError where there is no result, and OverflowError when it is too large.
extern "math.h" def sin(x: float) -> float
extern "math.h" def cos(x: float) -> float
extern "math.h" def tan(x: float) -> float
extern "math.h" def asin(x: float) -> float
extern "math.h" def acos(x: float) -> float
extern "math.h" def atan(x: float) -> float
extern "math.h" def atan2(y: float, x: float) -> float
extern "math.h" def sinh(x: float) -> float
extern "math.h" def cosh(x: float) -> float
extern "math.h" def tanh(x: float) -> float
extern "math.h" def exp(x: float) -> float
extern "math.h" def expm1(x: float) -> float
extern "math.h" def log1p(x: float) -> float
extern "math.h" def cbrt(x: float) -> float
extern "math.h" def acosh(x: float) -> float
extern "math.h" def asinh(x: float) -> float
extern "math.h" def atanh(x: float) -> float
extern "math.h" def exp2(x: float) -> float
extern "math.h" def erf(x: float) -> float
extern "math.h" def erfc(x: float) -> float
extern "math.h" def fabs(x: float) -> float
extern "math.h" def copysign(x: float, y: float) -> float
extern "math.h" def nextafter(x: float, y: float) -> float

extern "math.h" def sqrt(x: float) -> float

extern "math.h" def __builtin_floor(x: float) -> float
extern "math.h" def __builtin_ceil(x: float) -> float
extern "math.h" def __builtin_trunc(x: float) -> float
extern "math.h" def __builtin_log(x: float) -> float
extern "math.h" def log2(x: float) -> float
extern "math.h" def log10(x: float) -> float

def floor(x):
    if isinstance(x, int): return x
    elif isinstance(x, (float, f32, bool, i8, i16, i32, u8, u16, u32, u64)): return int(__builtin_floor(x))
    else: return x.__floor__()
def ceil(x):
    if isinstance(x, int): return x
    elif isinstance(x, (float, f32, bool, i8, i16, i32, u8, u16, u32, u64)): return int(__builtin_ceil(x))
    else: return x.__ceil__()
def trunc(x):
    if isinstance(x, (int, float, f32, bool, i8, i16, i32, u8, u16, u32, u64)): return int(x)
    else: return x.__trunc__()

def log(x: float, base: float? = None) -> float:
    if x <= 0.0:
        raise ValueError("math domain error")
    if base is None:
        return __builtin_log(x)
    return __builtin_log(x) / __builtin_log(base)

def degrees(x: float) -> float: return x * (180.0 / 3.141592653589793)
def radians(x: float) -> float: return x * (3.141592653589793 / 180.0)
def isnan(x: float) -> bool: return x != x
def isinf(x: float) -> bool: return x - x != 0.0 and x == x
def isfinite(x: float) -> bool: return x - x == 0.0
def isclose(a: float, b: float, rel_tol: float = 1e-9, abs_tol: float = 0.0) -> bool:
    if a == b: return True
    return abs(a - b) <= max(rel_tol * max(abs(a), abs(b)), abs_tol)

# The greatest common divisor of all arguments; gcd() is 0.
def gcd(a: int = 0, b: int = 0, *rest: int) -> int:
    a = abs(a)
    b = abs(b)
    while b:
        a, b = b, a % b
    for x in rest: a = gcd(a, x)
    return a
# The least common multiple of all arguments; lcm() is 1.
def lcm(a: int = 1, b: int = 1, *rest: int) -> int:
    r = 0 if a == 0 or b == 0 else abs(a // gcd(a, b) * b)
    for x in rest: r = lcm(r, x)
    return r
def factorial(n: int) -> int:
    if n < 0:
        raise ValueError("factorial() not defined for negative values")
    r = 1
    for i in range(2, n + 1): r *= i
    return r
def comb(n: int, k: int) -> int:
    if n < 0 or k < 0: raise ValueError(f"{'n' if n < 0 else 'k'} must be a non-negative integer")
    if k > n: return 0
    k = min(k, n - k)
    r = 1
    for i in range(1, k + 1):
        # r * (n - k + i) // i without a product larger than the result
        g = gcd(r, i)
        r = r // g * ((n - k + i) // (i // g))
    return r
def perm(n: int, k: int? = None) -> int:
    m = k ?? n
    if n < 0 or m < 0: raise ValueError(f"{'n' if n < 0 else 'k'} must be a non-negative integer")
    if m > n: return 0
    r = 1
    for i in range(n - m + 1, n + 1): r *= i
    return r
# The integer part of the square root
def isqrt(n: int) -> int:
    if n < 0:
        raise ValueError("isqrt() argument must be nonnegative")
    r = int(sqrt(float(n)))
    while r > 3037000499 or r * r > n: r -= 1
    while r < 3037000499 and (r + 1) * (r + 1) <= n: r += 1
    return r

# ---------------------------------------------------------------- sums and products

# The product of anything a `for` loop accepts; 1 when it is empty.
def prod(xs, start=1):
    r = start
    for x in xs: r *= x
    return r
# Sum of x * y for the pairs of two sequences
def sumprod(xs, ys):
    if len(xs) != len(ys): raise ValueError("Inputs are not the same length")
    if isinstance(xs, list[float]) and isinstance(ys, list[float]): return _float_products(xs, ys)
    else:
        v = [(x, y) for x, y in zip(xs, ys)]
        if isinstance(v, (list[(float, float)], list[(int, float)], list[(float, int)])): return _float_products([float(p[0]) for p in v], [float(p[1]) for p in v])
        else:
            r = 0
            for x, y in v: r += x * y
            return r
@inline
def _plus(x: float, y: float) -> (float, float):
    s = x + y
    t = s - x
    return s, (x - (s - t)) + (y - t)
# As CPython: the products and their sum are kept with three times the digits of a float, and rounded at the end
def _float_products(xs: list[float], ys: list[float]) -> float:
    done = hi = lo = tiny = 0.0
    for x, y in zip(xs, ys):
        p = x * y
        t, u = 134217729.0 * x, 134217729.0 * y
        a, b = t - (t - x), u - (u - y)
        c, d = x - a, y - b
        s, sl = _plus(hi, p)
        r1, l1 = _plus(lo, ((a * b - p) + a * d + c * b) + c * d)
        r2, l2 = _plus(r1, sl)
        if s - s == 0.0: hi, lo, tiny = s, r2, tiny + l1 + l2
        else:
            # too large, or no number: the rest is added in the plain way
            h, l = _plus(lo, hi)
            done = done + (tiny + l + h) + p
            hi = lo = tiny = 0.0
    h, l = _plus(lo, hi)
    return done + (tiny + l + h)
# The correctly rounded sum of floats or ints: `parts` are non-overlapping floats whose sum is exact (Shewchuk).
def fsum(data) -> float:
    parts: list[float] = []
    special = 0.0                                    # the sum of the infinities and nans
    for item in data:
        x = float(item)
        if x - x != 0.0:
            special += x
            continue
        k = 0
        for i in range(len(parts)):
            y = parts[i]
            if abs(x) < abs(y): x, y = y, x
            hi = x + y
            lo = y - (hi - x)
            if lo != 0.0:
                parts[k] = lo
                k += 1
            x = hi
        if x - x != 0.0: raise OverflowError("intermediate overflow in fsum")
        del parts[k:]
        parts.append(x)
    if special != 0.0:
        return special
    if not parts: return 0.0
    n = len(parts) - 1
    hi = parts[n]
    lo = 0.0
    while n > 0 and lo == 0.0:
        n -= 1
        x = hi
        hi = x + parts[n]
        lo = parts[n] - (hi - x)
    # halfway case: the next part decides the direction
    if n > 0 and ((lo < 0.0 and parts[n - 1] < 0.0) or (lo > 0.0 and parts[n - 1] > 0.0)):
        x = hi + lo * 2.0
        if lo * 2.0 == x - hi: hi = x
    return hi
# The distance between two points given as tuples or lists
def dist(a, b) -> float:
    if len(a) != len(b): raise ValueError("both points must have the same number of dimensions")
    return _length([float(x - y) for x, y in zip(a, b)])
extern "math.h" def __builtin_fabs(x: float) -> float
extern "math.h" def __builtin_fma(x: float, y: float, z: float) -> float
# The length of the vector with these coordinates
def hypot(x: float = 0.0, y: float = 0.0, *rest) -> float:
    for z in rest: return _length([x, y, *[float(q) for q in rest]]) # this loop is not there when nothing is passed for `rest`, also on the graphics card
    return _length2(x, y)

# As CPython does it, so that the results are the same to the last bit: the numbers are scaled to less than 1, their squares are added with the parts that rounding
# cuts off, and the root is corrected once.
def _length(xs: list[float]) -> float:
    top = 0.0
    lost = False
    for x in xs:
        a = abs(x)
        if a != a: lost = True
        elif a > top: top = a
    if top == inf: return inf
    if lost: return nan
    if top == 0.0 or len(xs) < 2: return top
    if top < 5.562684646268003e-309: return 2.2250738585072014e-308 * _length([x / 2.2250738585072014e-308 for x in xs])
    scale = __builtin_scalbn(1.0, i32(-1 - int(__builtin_logb(top))))
    total, small, smaller = 1.0, 0.0, 0.0
    for x in xs:
        a = abs(x) * scale
        square = a * a
        small += __builtin_fma(a, a, -square)
        s = total + square
        smaller += (total - s) + square
        total = s
    return _corrected(total, small, smaller) / scale
# The same for two numbers, written out. The C library has another last digit now and then (Linux 1 of 150 pairs, Windows 1 of 6), and is hardly faster: 9.3 against
# 10.7 ns in a loop. The graphics card has a way of its own (gpu/lower.rs).
def _length2(x: float, y: float) -> float:
    a, b = __builtin_fabs(x), __builtin_fabs(y)
    top = a if a > b else b
    if not 1e-290 < top < 1e290: return _length([x, y])         # also nan and inf
    # twice the largest power of two that is not above `top` (Rump)
    q = top * 4503599627370497.0
    up = (q - 0.9999999999999999 * q) * 2.0
    scale = 1.0 / up
    a *= scale
    b *= scale
    p = a * a
    r = b * b
    small = 0.0 + __builtin_fma(a, a, -p) + __builtin_fma(b, b, -r)
    s = 1.0 + p
    t = s + r
    return _corrected(t, small, ((1.0 - s) + p) + ((s - t) + r)) * up
def _corrected(total: float, small: float, smaller: float) -> float:
    h = sqrt(total - 1.0 + (small + smaller))
    square = -h * h
    small += __builtin_fma(-h, h, -square)
    s = total + square
    smaller += (total - s) + square
    return h + (s - 1.0 + (small + smaller)) / (2.0 * h)

# ---------------------------------------------------------------- the parts of a float

extern "math.h" def __builtin_fmod(x: float, y: float) -> float
extern "math.h" def __builtin_remainder(x: float, y: float) -> float
extern "math.h" def __builtin_logb(x: float) -> float
extern "math.h" def __builtin_scalbn(x: float, n: i32) -> float
extern "math.h" def __builtin_pow(x: float, y: float) -> float

# The rest of x / y with the sign of x, unlike x % y
def fmod(x: float, y: float) -> float:
    if y == 0.0 or isinf(x): raise ValueError("math domain error")
    return __builtin_fmod(x, y)
# The rest of x / y with the quotient rounded to the nearest integer
def remainder(x: float, y: float) -> float:
    if y == 0.0 or isinf(x): raise ValueError("math domain error")
    return __builtin_remainder(x, y)
# (fraction, integer part), both with the sign of x
def modf(x: float) -> (float, float):
    if isinf(x): return (copysign(0.0, x), x)
    whole = __builtin_trunc(x)
    return (copysign(x - whole, x), whole)
# (m, e) with x == m * 2 ** e and 0.5 <= abs(m) < 1
def frexp(x: float) -> (float, int):
    if x == 0.0 or not isfinite(x): return (x, 0)
    e = int(__builtin_logb(x)) + 1
    return (__builtin_scalbn(x, i32(-e)), e)
# x * 2 ** e
def ldexp(x: float, e: int) -> float:
    r = __builtin_scalbn(x, i32(min(max(e, -5000), 5000)))
    if isinf(r) and isfinite(x): raise OverflowError("math range error")
    return r
# The distance to the next larger float
def ulp(x: float) -> float:
    x = fabs(x)
    if not isfinite(x): return x
    up = nextafter(x, inf)
    return up - x if isfinite(up) else x - nextafter(x, 0.0)

# Always a float, unlike x ** y for ints
def pow(x: float, y: float) -> float:
    r = __builtin_pow(x, y)
    if isfinite(r) or not isfinite(x) or not isfinite(y): return r
    if isnan(r) or x == 0.0: raise ValueError("math domain error")
    raise OverflowError("math range error")
# Lanczos' approximation with CPython's coefficients: gamma and lgamma give Python's numbers on every system, whatever its C library does
def _lanczos_sum(x: float) -> float:
    num, den = 0.0, 0.0
    if x < 5.0:
        for a, b in ((2.5066282746310002701649081771338373386264310793408, 1.0), (210.82427775157934587250973392071336271166969580291, 66.0),
                     (8071.6720023658162106380029022722506138218516325024, 1925.0), (186056.26539522349504029498971604569928220784236328, 32670.0),
                     (2876370.6289353724412254090516208496135991145378768, 357423.0), (31426415.585400194380614231628318205362874684987640, 2637558.0),
                     (248874557.86205415651146038641322942321632125127801, 13339535.0), (1439720407.3117216736632230727949123939715485786772, 45995730.0),
                     (6039542586.3520280050642916443072979210699388420708, 105258076.0), (17921034426.037209699919755754458931112671403265390, 150917976.0),
                     (35711959237.355668049440185451547166705960488635843, 120543840.0), (42919803642.649098768957899047001988850926355848959, 39916800.0),
                     (23531376880.410759688572007674451636754734846804940, 0.0)):
            num, den = num * x + a, den * x + b
    else:
        for a, b in ((23531376880.410759688572007674451636754734846804940, 0.0), (42919803642.649098768957899047001988850926355848959, 39916800.0),
                     (35711959237.355668049440185451547166705960488635843, 120543840.0), (17921034426.037209699919755754458931112671403265390, 150917976.0),
                     (6039542586.3520280050642916443072979210699388420708, 105258076.0), (1439720407.3117216736632230727949123939715485786772, 45995730.0),
                     (248874557.86205415651146038641322942321632125127801, 13339535.0), (31426415.585400194380614231628318205362874684987640, 2637558.0),
                     (2876370.6289353724412254090516208496135991145378768, 357423.0), (186056.26539522349504029498971604569928220784236328, 32670.0),
                     (8071.6720023658162106380029022722506138218516325024, 1925.0), (210.82427775157934587250973392071336271166969580291, 66.0),
                     (2.5066282746310002701649081771338373386264310793408, 1.0)):
            num, den = num / x + a, den / x + b
    return num / den
# sin(pi * x), exact at the whole numbers
def _sinpi(x: float) -> float:
    y = __builtin_fmod(fabs(x), 2.0)
    n = int(__builtin_floor(2.0 * y + 0.5))
    r = 0.0
    if n == 0: r = sin(pi * y)
    elif n == 1: r = cos(pi * (y - 0.5))
    elif n == 2: r = sin(pi * (1.0 - y))
    elif n == 3: r = -cos(pi * (y - 1.5))
    else: r = sin(pi * (y - 2.0))
    return -r if x < 0.0 else r
# gamma(n + 1) == factorial(n)
def gamma(x: float) -> float:
    if isnan(x) or x == inf: return x
    if x == -inf or (x <= 0.0 and __builtin_floor(x) == x): raise ValueError("math domain error")
    if __builtin_floor(x) == x and x <= 23.0:
        whole = 1.0
        for k in range(2, int(x)): whole *= float(k)
        return whole
    r, ax = 0.0, fabs(x)
    if ax < 1e-20: r = 1.0 / x
    elif ax > 200.0: r = 0.0 / _sinpi(x) if x < 0.0 else inf
    else:
        y = ax + 5.524680040776729583740234375
        # what the sum has lost
        lost = (y - ax) - 5.524680040776729583740234375 if ax > 5.524680040776729583740234375 else (y - 5.524680040776729583740234375) - ax
        z = lost * 6.024680040776729583740234375 / y
        if x < 0.0:
            r = -pi / _sinpi(ax) / ax * exp(y) / _lanczos_sum(ax)
            r -= z * r
            if ax < 140.0: r /= __builtin_pow(y, ax - 0.5)
            else:
                half = __builtin_pow(y, ax / 2.0 - 0.25)
                r = r / half / half
        else:
            r = _lanczos_sum(ax) / exp(y)
            r += z * r
            if ax < 140.0: r *= __builtin_pow(y, ax - 0.5)
            else:
                half = __builtin_pow(y, ax / 2.0 - 0.25)
                r = r * half * half
    if isinf(r): raise OverflowError("math range error")
    return r
# The logarithm of abs(gamma(x))
def lgamma(x: float) -> float:
    if not isfinite(x): return x if isnan(x) else inf
    if __builtin_floor(x) == x and x <= 2.0:
        if x <= 0.0: raise ValueError("math domain error")
        return 0.0
    ax = fabs(x)
    if ax < 1e-20: return -log(ax)
    r = log(_lanczos_sum(ax)) - 6.024680040776729583740234375
    r += (ax - 0.5) * (log(ax + 6.024680040776729583740234375 - 0.5) - 1.0)
    if x < 0.0: r = 1.144729885849400174143427351353058711647 - log(fabs(_sinpi(ax))) - log(ax) - r
    if isinf(r): raise OverflowError("math range error")
    return r
