# cmath: functions for complex numbers, calculated as in CPython (cmathmodule.c), so that the last digit is the same. The way of each one avoids
# that something overflows or loses its digits on the way. inf and nan as arguments: only phase, polar, isclose and the tests have CPython's
# special answers; the others give what the formula gives.
import math

pi = math.pi
e = math.e
tau = math.tau
inf = math.inf
nan = math.nan
infj = complex(0.0, math.inf)
nanj = complex(0.0, math.nan)

_LARGE = 1.7976931348623157e308 / 4.0
_ROOT_LARGE = math.sqrt(_LARGE)
_LOG_LARGE = math.log(_LARGE)
_SMALL = 2.2250738585072014e-308 # below it, numbers have fewer digits
_ROOT_SMALL = math.sqrt(_SMALL)
_LN2 = 0.6931471805599453
_LN10 = 2.302585092994046

def _hypot(x: float, y: float) -> float: return __builtin_hypot(x, y)
extern "math.h" def __builtin_hypot(x: float, y: float) -> float
extern "math.h" def __builtin_ldexp(x: float, n: i32) -> float
# without the exceptions of math.exp() and the like: what is too large is noticed at the end
extern "math.h" def __builtin_exp(x: float) -> float
extern "math.h" def __builtin_sinh(x: float) -> float
extern "math.h" def __builtin_cosh(x: float) -> float

def _z(x) -> complex:
    if isinstance(x, complex): return x
    else: return complex(float(x))
def _checked(r: complex, z: complex) -> complex: # an infinite result of finite numbers
    if (math.isinf(r.real) or math.isinf(r.imag)) and isfinite(z): raise OverflowError("math range error")
    return r

def phase(x) -> float:
    z = _z(x)
    return math.atan2(z.imag, z.real)
def polar(x) -> tuple[float, float]:
    z = _z(x)
    return (abs(z), phase(z))
def rect(r: float, phi: float) -> complex:
    if phi == 0.0: return complex(r, r * phi)
    return complex(r * math.cos(phi), r * math.sin(phi))

def exp(x) -> complex:
    z = _z(x)
    if z.real > _LOG_LARGE:
        n = __builtin_exp(z.real - 1.0)
        return _checked(complex(n * math.cos(z.imag) * e, n * math.sin(z.imag) * e), z)
    n = __builtin_exp(z.real)
    return _checked(complex(n * math.cos(z.imag), n * math.sin(z.imag)), z)
def _ln(z: complex) -> complex:
    ax, ay = abs(z.real), abs(z.imag)
    if ax > _LARGE or ay > _LARGE: re = math.log(_hypot(ax / 2.0, ay / 2.0)) + _LN2
    elif ax < _SMALL and ay < _SMALL:
        if ax == 0.0 and ay == 0.0: raise ValueError("math domain error")
        re = math.log(_hypot(__builtin_ldexp(ax, 53), __builtin_ldexp(ay, 53))) - 53.0 * _LN2
    else:
        h = _hypot(ax, ay)
        if 0.71 <= h <= 1.73:
            am, an = max(ax, ay), min(ax, ay)
            re = math.log1p((am - 1.0) * (am + 1.0) + an * an) / 2.0
        else: re = math.log(h)
    return complex(re, math.atan2(z.imag, z.real))
def log(x, base=None) -> complex:
    if base is None: return _ln(_z(x))
    else: return _ln(_z(x)) / _ln(_z(base))
def log10(x) -> complex:
    r = _ln(_z(x))
    return complex(r.real / _LN10, r.imag / _LN10)
def sqrt(x) -> complex:
    z = _z(x)
    if z.real == 0.0 and z.imag == 0.0: return complex(0.0, z.imag)
    ax, ay = abs(z.real), abs(z.imag)
    if ax < _SMALL and ay < _SMALL:
        ax = __builtin_ldexp(ax, 53)
        s = __builtin_ldexp(math.sqrt(ax + _hypot(ax, __builtin_ldexp(ay, 53))), -27)
    else:
        ax /= 8.0
        s = 2.0 * math.sqrt(ax + _hypot(ax, ay / 8.0))
    d = ay / (2.0 * s)
    if z.real >= 0.0: return complex(s, math.copysign(d, z.imag))
    return complex(d, math.copysign(s, z.imag))

def cosh(x) -> complex:
    z = _z(x)
    if abs(z.real) > _LOG_LARGE:
        y = z.real - math.copysign(1.0, z.real)
        return _checked(complex(math.cos(z.imag) * __builtin_cosh(y) * e, math.sin(z.imag) * __builtin_sinh(y) * e), z)
    return _checked(complex(math.cos(z.imag) * __builtin_cosh(z.real), math.sin(z.imag) * __builtin_sinh(z.real)), z)
def sinh(x) -> complex:
    z = _z(x)
    if abs(z.real) > _LOG_LARGE:
        y = z.real - math.copysign(1.0, z.real)
        return _checked(complex(math.cos(z.imag) * __builtin_sinh(y) * e, math.sin(z.imag) * __builtin_cosh(y) * e), z)
    return _checked(complex(math.cos(z.imag) * __builtin_sinh(z.real), math.sin(z.imag) * __builtin_cosh(z.real)), z)
def tanh(x) -> complex:
    z = _z(x)
    if abs(z.real) > _LOG_LARGE:
        return complex(math.copysign(1.0, z.real), 4.0 * math.sin(z.imag) * math.cos(z.imag) * __builtin_exp(-2.0 * abs(z.real)))
    tx, ty, cx = math.tanh(z.real), math.tan(z.imag), 1.0 / __builtin_cosh(z.real)
    txty = tx * ty
    d = 1.0 + txty * txty
    return complex(tx * (1.0 + ty * ty) / d, ((ty / d) * cx) * cx)
# cos(z) = cosh(iz), sin(z) = -i sinh(iz), tan(z) = -i tanh(iz), and so on
def _turned(z: complex) -> complex: return complex(-z.imag, z.real)
def _back(s: complex) -> complex: return complex(s.imag, -s.real)
def cos(x) -> complex: return cosh(_turned(_z(x)))
def sin(x) -> complex: return _back(sinh(_turned(_z(x))))
def tan(x) -> complex: return _back(tanh(_turned(_z(x))))

def _is_large(z: complex) -> bool: return abs(z.real) > _LARGE or abs(z.imag) > _LARGE
def _log_large(z: complex) -> float: return math.log(_hypot(z.real / 2.0, z.imag / 2.0)) + _LN2 * 2.0
def acos(x) -> complex:
    z = _z(x)
    if _is_large(z):
        n = _log_large(z)
        return complex(math.atan2(abs(z.imag), z.real), -math.copysign(n, z.imag) if z.real < 0.0 else math.copysign(n, -z.imag))
    s1, s2 = sqrt(complex(1.0 - z.real, -z.imag)), sqrt(complex(1.0 + z.real, z.imag))
    return complex(2.0 * math.atan2(s1.real, s2.real), math.asinh(s2.real * s1.imag - s2.imag * s1.real))
def acosh(x) -> complex:
    z = _z(x)
    if _is_large(z): return complex(_log_large(z), math.atan2(z.imag, z.real))
    s1, s2 = sqrt(complex(z.real - 1.0, z.imag)), sqrt(complex(z.real + 1.0, z.imag))
    return complex(math.asinh(s1.real * s2.real + s1.imag * s2.imag), 2.0 * math.atan2(s1.imag, s2.real))
def asinh(x) -> complex:
    z = _z(x)
    if _is_large(z):
        n = _log_large(z)
        return complex(math.copysign(n, z.real) if z.imag >= 0.0 else -math.copysign(n, -z.real), math.atan2(z.imag, abs(z.real)))
    s1, s2 = sqrt(complex(1.0 + z.imag, -z.real)), sqrt(complex(1.0 - z.imag, z.real))
    return complex(math.asinh(s1.real * s2.imag - s2.real * s1.imag), math.atan2(z.imag, s1.real * s2.real - s1.imag * s2.imag))
def atanh(x) -> complex:
    z = _z(x)
    if z.real < 0.0 or (z.real == 0.0 and math.copysign(1.0, z.real) < 0.0): return -atanh(-z)
    ay = abs(z.imag)
    if z.real > _ROOT_LARGE or ay > _ROOT_LARGE:
        h = _hypot(z.real / 2.0, z.imag / 2.0)
        return complex(z.real / 4.0 / h / h, -math.copysign(pi / 2.0, -z.imag))
    if z.real == 1.0 and ay < _ROOT_SMALL:
        if ay == 0.0: raise ValueError("math domain error")
        return complex(-math.log(math.sqrt(ay) / math.sqrt(_hypot(ay, 2.0))), math.copysign(math.atan2(2.0, -ay) / 2.0, z.imag))
    return complex(math.log1p(4.0 * z.real / ((1.0 - z.real) * (1.0 - z.real) + ay * ay)) / 4.0,
                   -math.atan2(-2.0 * z.imag, (1.0 - z.real) * (1.0 + z.real) - ay * ay) / 2.0)
def asin(x) -> complex: return _back(asinh(_turned(_z(x))))
def atan(x) -> complex: return _back(atanh(_turned(_z(x))))

def isfinite(x) -> bool:
    z = _z(x)
    return math.isfinite(z.real) and math.isfinite(z.imag)
def isinf(x) -> bool:
    z = _z(x)
    return math.isinf(z.real) or math.isinf(z.imag)
def isnan(x) -> bool:
    z = _z(x)
    return math.isnan(z.real) or math.isnan(z.imag)
def isclose(a, b, rel_tol: float = 1e-09, abs_tol: float = 0.0) -> bool:
    if rel_tol < 0.0 or abs_tol < 0.0: raise ValueError("tolerances must be non-negative")
    x, y = _z(a), _z(b)
    if x == y: return True
    if isinf(x) or isinf(y): return False
    d = abs(x - y)
    return d <= rel_tol * abs(y) or d <= rel_tol * abs(x) or d <= abs_tol
