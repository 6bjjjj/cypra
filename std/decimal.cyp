# Decimal numbers with exact decimal digits and a chosen precision, like Python's decimal: for money and long calculations.
#
#     from decimal import Decimal, getcontext, ROUND_HALF_UP
#     print(Decimal("0.1") + Decimal("0.2"), Decimal(1) / 3)              # 0.3  0.3333333333333333333333333333
#     print((Decimal("7.325") * 2).quantize(Decimal("0.01"), rounding=ROUND_HALF_UP))
#     getcontext().prec = 50
#     with localcontext() as c: c.prec = 10; print(Decimal(2).sqrt())
#
# Arithmetic, comparisons, formats and texts are Python's; + - * / with an int on one side work, with a float they are an error,
# as in Python. exp(), ln(), log10() and powers with a fraction are calculated with ten digits more than asked for and then rounded.
# Differences from Python: the context has no flags and traps: a division by zero, an invalid operation and an overflow always raise.
# DivisionByZero is a ZeroDivisionError. One context belongs to the whole program, so decimals cannot be used in spawned code.

from bigint import BigInt, big, divmod as _divmod, isqrt as _isqrt

ROUND_DOWN = "ROUND_DOWN"
ROUND_HALF_UP = "ROUND_HALF_UP"
ROUND_HALF_EVEN = "ROUND_HALF_EVEN"
ROUND_CEILING = "ROUND_CEILING"
ROUND_FLOOR = "ROUND_FLOOR"
ROUND_UP = "ROUND_UP"
ROUND_HALF_DOWN = "ROUND_HALF_DOWN"
ROUND_05UP = "ROUND_05UP"
MAX_PREC = 999999999999999999
MAX_EMAX = 999999999999999999
MIN_EMIN = -999999999999999999

class DecimalException(ArithmeticError): pass
class InvalidOperation(DecimalException): pass
class DivisionByZero(ZeroDivisionError): pass
class Overflow(DecimalException): pass
class FloatOperation(TypeError): pass

class Context:
    prec: int = 28
    rounding: str = "ROUND_HALF_EVEN"
    Emin: int = -999999
    Emax: int = 999999
    capitals: int = 1
    clamp: int = 0
    def copy(self) -> Context: return Context(self.prec, self.rounding, self.Emin, self.Emax, self.capitals, self.clamp)
    def Etiny(self) -> int: return self.Emin - self.prec + 1
    def create_decimal(self, num) -> Decimal: return Decimal(num)._fix(self)
    def sqrt(self, a) -> Decimal: return _dec(a).sqrt(self)
    def power(self, a, b) -> Decimal: return _power(_dec(a), _dec(b), self)
    def divide(self, a, b) -> Decimal: return _div(_dec(a), _dec(b), self)
    def add(self, a, b) -> Decimal: return _add(_dec(a), _dec(b), self)
    def subtract(self, a, b) -> Decimal: return _add(_dec(a), -_dec(b), self)
    def multiply(self, a, b) -> Decimal: return _mul(_dec(a), _dec(b), self)
_context = Context()
DefaultContext = Context()
BasicContext = Context(9, "ROUND_HALF_UP")
ExtendedContext = Context(9)
def getcontext() -> Context: return _context
def setcontext(ctx: Context):
    global _context
    _context = ctx
# with localcontext() as c: changes of c hold inside of the block
class localcontext:
    _old: Context
    _new: Context
    def __init__(self, ctx: Context? = None, prec: int? = None, rounding: str? = None):
        self._old = _context
        c = (ctx ?? _context).copy()
        c.prec = prec ?? c.prec
        c.rounding = rounding ?? c.rounding
        self._new = c
    def __enter__(self) -> Context:
        setcontext(self._new)
        return self._new
    def __exit__(self): setcontext(self._old)

def _ten(n: int) -> BigInt: return big(10) ** n if n > 18 else BigInt(10 ** n)
def _len(c: BigInt) -> int: return len(str(c))
def _invalid(what: str) -> InvalidOperation: return InvalidOperation(f"[<class 'decimal.{what}'>]")

# c / 10**k rounded to a whole number; `neg` is the sign of the number that c belongs to
def _shift_right(c: BigInt, k: int, neg: bool, mode: str) -> BigInt:
    if k <= 0: return c
    unit = _ten(k)
    q, r = _divmod(c, unit)
    if r == 0: return q
    half = r * 2
    up = False
    if mode == ROUND_HALF_EVEN: up = half > unit or half == unit and q % 2 == 1
    elif mode == ROUND_HALF_UP: up = half >= unit
    elif mode == ROUND_HALF_DOWN: up = half > unit
    elif mode == ROUND_UP: up = True
    elif mode == ROUND_CEILING: up = not neg
    elif mode == ROUND_FLOOR: up = neg
    elif mode == ROUND_05UP: up = q % 5 == 0
    elif mode != ROUND_DOWN: raise TypeError("valid values for rounding are: [ROUND_CEILING, ROUND_FLOOR, ROUND_UP, ROUND_DOWN, ROUND_HALF_UP, ROUND_HALF_DOWN, ROUND_HALF_EVEN, ROUND_05UP]")
    return q + 1 if up else q

struct DecimalTuple:
    sign: int
    digits: list[int]
    exponent: int
    def __repr__(self) -> str: return f"DecimalTuple(sign={self.sign}, digits=({', '.join([str(d) for d in self.digits])}{',' if len(self.digits) == 1 else ''}), exponent={self.exponent})"

struct Decimal:
    _neg: bool
    _c: BigInt                  # the digits as a whole number
    _e: int                     # times 10 ** _e
    _k: int                     # 0: a number, 1: infinity, 2: nan
    # From a text, an int, a float (its exact value), a BigInt, another Decimal or (sign, digits, exponent)
    def __init__(self, value="0", context: Context? = None):
        d = _made(value)
        self._neg, self._c, self._e, self._k = d._neg, d._c, d._e, d._k
    @staticmethod
    def from_float(f: float) -> Decimal: return _from_float(f)

    # ------------------------------------------------------------ rounding

    def _fix(self, c: Context) -> Decimal:
        if self._k != 0: return self
        n = _len(self._c)
        if self._c == 0:
            e = min(max(self._e, c.Etiny()), c.Emax)
            return _num(self._neg, self._c, e)
        k = max(n - c.prec, c.Etiny() - self._e)
        r = self
        if k > 0:
            q = _shift_right(self._c, k, self._neg, c.rounding)
            e = self._e + k
            if _len(q) > c.prec:
                q = q // 10
                e += 1
            r = _num(self._neg, q, e)
        if r._c != 0 and r._e + _len(r._c) - 1 > c.Emax: raise Overflow("[<class 'decimal.Overflow'>]")
        return r
    def _rescale(self, e: int, mode: str) -> Decimal:
        if self._k != 0: return self
        if self._c == 0: return _num(self._neg, self._c, e)
        if self._e >= e: return _num(self._neg, self._c * _ten(self._e - e), e)
        return _num(self._neg, _shift_right(self._c, e - self._e, self._neg, mode), e)
    # At most n digits, n > 0
    def _digits(self, n: int, mode: str) -> Decimal:
        k = _len(self._c) - n
        if self._k != 0 or self._c == 0 or k == 0: return self
        if k < 0: return _num(self._neg, self._c * _ten(-k), self._e + k)
        q = _shift_right(self._c, k, self._neg, mode)
        return _num(self._neg, q // 10, self._e + k + 1) if _len(q) > n else _num(self._neg, q, self._e + k)
    # The same value with as many digits after the point as `exp` has
    def quantize(self, exp, rounding: str? = None, context: Context? = None) -> Decimal:
        c = context ?? _context
        x = _dec(exp)
        if self._k == 2 or x._k == 2: return _nan()
        if self._k == 1 or x._k == 1:
            if self._k == x._k: return self
            raise _invalid("InvalidOperation")
        r = self._rescale(x._e, rounding ?? c.rounding)
        if _len(r._c) > c.prec or r._c != 0 and r._e + _len(r._c) - 1 > c.Emax: raise _invalid("InvalidOperation")
        return r
    def to_integral_value(self, rounding: str? = None, context: Context? = None) -> Decimal: return self if self._k != 0 or self._e >= 0 else self._rescale(0, rounding ?? (context ?? _context).rounding)
    def to_integral(self, rounding: str? = None, context: Context? = None) -> Decimal: return self.to_integral_value(rounding, context)
    def to_integral_exact(self, rounding: str? = None, context: Context? = None) -> Decimal: return self.to_integral_value(rounding, context)
    def normalize(self, context: Context? = None) -> Decimal:
        # without zeros at the end
        c = context ?? _context
        r = self._fix(c)
        if r._k != 0: return r
        if r._c == 0: return _num(r._neg, r._c, 0)
        x, e = r._c, r._e
        while e < c.Emax:
            q, m = _divmod(x, 10)
            if m != 0: break
            x = q
            e += 1
        return _num(r._neg, x, e)
    # round(x) is an int, round(x, 2) a Decimal
    def __round__(self, n=None):
        if n is None: return int(self._rescale(0, ROUND_HALF_EVEN))
        else: return self.quantize(_num(False, BigInt(1), -n))
    def __floor__(self) -> int: return int(self._rescale(0, ROUND_FLOOR))
    def __ceil__(self) -> int: return int(self._rescale(0, ROUND_CEILING))
    def __trunc__(self) -> int: return int(self)
    def __pos__(self) -> Decimal: return (_num(False, self._c, self._e) if self._k == 0 and self._c == 0 and _context.rounding != ROUND_FLOOR else self)._fix(_context)
    def __neg__(self) -> Decimal: return (_num(False, self._c, self._e) if self._k == 0 and self._c == 0 and _context.rounding != ROUND_FLOOR else self.copy_negate())._fix(_context)
    def __abs__(self) -> Decimal: return self.copy_abs()._fix(_context)
    def copy_abs(self) -> Decimal: return _raw(False, self._c, self._e, self._k)
    def copy_negate(self) -> Decimal: return _raw(not self._neg, self._c, self._e, self._k)
    def copy_sign(self, other) -> Decimal: return _raw(_dec(other)._neg, self._c, self._e, self._k)

    # ------------------------------------------------------------ arithmetic

    def __add__(self, o) -> Decimal: return _add(self, _dec(o), _context)
    def __radd__(self, o) -> Decimal: return _add(_dec(o), self, _context)
    def __sub__(self, o) -> Decimal: return _add(self, _dec(o).copy_negate(), _context)
    def __rsub__(self, o) -> Decimal: return _add(_dec(o), self.copy_negate(), _context)
    def __mul__(self, o) -> Decimal: return _mul(self, _dec(o), _context)
    def __rmul__(self, o) -> Decimal: return _mul(_dec(o), self, _context)
    def __truediv__(self, o) -> Decimal: return _div(self, _dec(o), _context)
    def __rtruediv__(self, o) -> Decimal: return _div(_dec(o), self, _context)
    # // and % cut towards zero, unlike those of int
    def __floordiv__(self, o) -> Decimal: return _divide(self, _dec(o), _context)[0]
    def __rfloordiv__(self, o) -> Decimal: return _divide(_dec(o), self, _context)[0]
    def __mod__(self, o) -> Decimal: return _divide(self, _dec(o), _context)[1]
    def __rmod__(self, o) -> Decimal: return _divide(_dec(o), self, _context)[1]
    def __divmod__(self, o) -> (Decimal, Decimal): return _divide(self, _dec(o), _context)
    def __pow__(self, o) -> Decimal: return _power(self, _dec(o), _context)
    def __rpow__(self, o) -> Decimal: return _power(_dec(o), self, _context)
    def fma(self, other, third) -> Decimal:
        o = _dec(other)
        if self._k != 0 or o._k != 0: return _add(_mul(self, o, _context), _dec(third), _context)
        return _add(_num(self._neg != o._neg, self._c * o._c, self._e + o._e), _dec(third), _context)
    def remainder_near(self, other) -> Decimal:
        o = _dec(other)
        if self._k == 2 or o._k == 2: return self + o                # the rules of nan are those of every operation
        if self._k != 0 or o._c == 0 and o._k == 0: raise _invalid("InvalidOperation")
        if o._k == 1: return self._fix(_context)
        q = _div(self, o, Context(1000 + _len(self._c) + abs(self._e) + abs(o._e)))._rescale(0, ROUND_HALF_EVEN)
        r = _add(self, _num(q._neg == o._neg, q._c * o._c, q._e + o._e), _context)
        return _num(self._neg, r._c, r._e) if r._c == 0 and r._k == 0 else r        # a rest of 0 has the sign of self
    def sqrt(self, context: Context? = None) -> Decimal:
        c = context ?? _context
        if self._k == 2: return self
        if self._k == 1 and not self._neg: return self
        if self._c == 0 and self._k == 0: return _num(self._neg, self._c, self._e >> 1)._fix(c)
        if self._neg: raise _invalid("InvalidOperation")
        prec = c.prec + 1
        n = _len(self._c)
        e = self._e >> 1
        x = self._c
        l = n + 1 >> 1
        if self._e & 1:
            x = x * 10
            l = (n >> 1) + 1
        shift = prec - l
        exact = True
        if shift >= 0: x = x * _ten(2 * shift)
        else:
            q, r = _divmod(x, _ten(-2 * shift))
            x = q
            exact = r == 0
        e -= shift
        s = _isqrt(x)
        if exact and s * s == x:
            if shift >= 0: s = s // _ten(shift)
            else: s = s * _ten(-shift)
            e += shift
        elif s % 5 == 0: s = s + 1
        half = c.copy()
        half.rounding = ROUND_HALF_EVEN
        return _num(False, s, e)._fix(half)
    def exp(self, context: Context? = None) -> Decimal:
        c = context ?? _context
        if self._k == 2: return self
        if self._k == 1: return _num(False, BigInt(0), 0) if self._neg else self
        if self._c == 0: return _num(False, BigInt(1), 0)
        p = c.prec + 12 + max(self._e + _len(self._c), 0)
        return _exp(self, p)._fix(_even(c))
    def ln(self, context: Context? = None) -> Decimal:
        c = context ?? _context
        if self._k == 2: return self
        if self._c == 0 and self._k == 0: return _raw(True, BigInt(0), 0, 1)
        if self._k == 1 and not self._neg: return self
        if self._neg: raise _invalid("InvalidOperation")
        if self == 1: return _num(False, BigInt(0), 0)
        return _ln(self, c.prec + 12)._fix(_even(c))
    def log10(self, context: Context? = None) -> Decimal:
        c = context ?? _context
        if self._k == 2: return self
        if self._c == 0 and self._k == 0: return _raw(True, BigInt(0), 0, 1)
        if self._k == 1 and not self._neg: return self
        if self._neg: raise _invalid("InvalidOperation")
        s = str(self._c)
        if s == "1" + "0" * (len(s) - 1):
            v = self._e + len(s) - 1
            return _num(v < 0, BigInt(abs(v)), 0)._fix(c)
        wide = Context(c.prec + 12)
        return _div(_ln(self, c.prec + 14), _ln(_num(False, BigInt(10), 0), c.prec + 14), wide)._fix(_even(c))
    def scaleb(self, other) -> Decimal:
        o = _dec(other)
        if self._k == 2: return self
        if o._k != 0 or o._e != 0: raise _invalid("InvalidOperation")
        return self if self._k != 0 else _num(self._neg, self._c, self._e + int(o))._fix(_context)
    def logb(self) -> Decimal:
        if self._k != 0: return abs(self)
        if self._c == 0: raise DivisionByZero("[<class 'decimal.DivisionByZero'>]")
        return Decimal(self.adjusted())

    # ------------------------------------------------------------ comparing

    def __eq__(self, o) -> bool: return _same_kind(o) and _compare(self, _any(o)) == 0
    def __ne__(self, o) -> bool: return not (self == o)
    def __lt__(self, o) -> bool: return _ordered(self, _any(o)) < 0
    def __le__(self, o) -> bool: return _ordered(self, _any(o)) <= 0
    def __gt__(self, o) -> bool: return _ordered(self, _any(o)) > 0
    def __ge__(self, o) -> bool: return _ordered(self, _any(o)) >= 0
    def __hash__(self) -> int:
        if self._k != 0: return hash((self._k, self._neg))
        r = self.normalize(Context(max(_len(self._c), 1)))
        return hash(int(r)) if 0 <= r._e and _len(r._c) + r._e < 19 else hash((r._neg, r._c, r._e))
    def __bool__(self) -> bool: return self._k != 0 or self._c != 0
    def compare(self, other) -> Decimal:
        o = _dec(other)
        return _nan() if self._k == 2 or o._k == 2 else Decimal(_compare(self, o))
    def max(self, other) -> Decimal:
        o = _dec(other)
        return (self if o._k == 2 or self._k != 2 and _compare(self, o) >= 0 else o)._fix(_context)
    def min(self, other) -> Decimal:
        o = _dec(other)
        return (self if o._k == 2 or self._k != 2 and _compare(self, o) < 0 else o)._fix(_context)
    def is_nan(self) -> bool: return self._k == 2
    def is_qnan(self) -> bool: return self._k == 2
    def is_snan(self) -> bool: return False
    def is_infinite(self) -> bool: return self._k == 1
    def is_finite(self) -> bool: return self._k == 0
    def is_zero(self) -> bool: return self._k == 0 and self._c == 0
    def is_signed(self) -> bool: return self._neg
    def is_normal(self) -> bool: return self._k == 0 and self._c != 0 and self.adjusted() >= _context.Emin
    def is_subnormal(self) -> bool: return self._k == 0 and self._c != 0 and self.adjusted() < _context.Emin
    def same_quantum(self, other) -> bool:
        o = _dec(other)
        return self._e == o._e if self._k == 0 and o._k == 0 else self._k == o._k

    # ------------------------------------------------------------ conversions

    def adjusted(self) -> int: return self._e + _len(self._c) - 1 if self._k == 0 else 0
    def as_tuple(self) -> DecimalTuple: return DecimalTuple(1 if self._neg else 0, [int(c) for c in str(self._c)], self._e)
    def as_integer_ratio(self) -> (BigInt, BigInt):
        if self._k == 2: raise ValueError("cannot convert NaN to integer ratio")
        if self._k == 1: raise OverflowError("cannot convert Infinity to integer ratio")
        n = -self._c if self._neg else self._c
        if self._e >= 0: return (n * _ten(self._e), BigInt(1))
        d = _ten(-self._e)
        g = _gcd(self._c, d)
        return (n // g, d // g)
    def __int__(self) -> int:
        if self._k == 2: raise ValueError("cannot convert NaN to integer")
        if self._k == 1: raise OverflowError("cannot convert Infinity to integer")
        return int(self.to_big())
    # The whole part without a limit of size
    def to_big(self) -> BigInt:
        v = self._c * _ten(self._e) if self._e >= 0 else self._c // _ten(-self._e)
        return -v if self._neg else v
    def __float__(self) -> float:
        if self._k == 2: return float("nan")
        if self._k == 1: return -float("inf") if self._neg else float("inf")
        return float(f"{'-' if self._neg else ''}{self._c}e{self._e}")
    def __str__(self) -> str: return self._text(False)
    def to_eng_string(self) -> str: return self._text(True)
    def _text(self, engineering: bool) -> str:
        sign = "-" if self._neg else ""
        if self._k == 1: return sign + "Infinity"
        if self._k == 2: return sign + "NaN"
        s = str(self._c)
        left = self._e + len(s)
        dot = left
        if not (self._e <= 0 and left > -6):
            dot = 1
            if engineering:
                if s == "0": dot = (left + 1) % 3 - 1
                else: dot = (left - 1) % 3 + 1
        if dot <= 0: s = "0." + "0" * -dot + s
        elif dot >= len(s): s = s + "0" * (dot - len(s))
        else: s = s[:dot] + "." + s[dot:]
        return sign + s + ("" if left == dot else ("E" if _context.capitals else "e") + f"{left - dot:+d}")
    def __repr__(self) -> str: return f"Decimal('{self}')"
    def __format__(self, spec: str) -> str: return _formatted(self, spec)

def _gcd(a: BigInt, b: BigInt) -> BigInt:
    while b != 0: a, b = b, a % b
    return a
def _raw(neg: bool, c: BigInt, e: int, k: int) -> Decimal: return Decimal(_Parts(neg, c, e, k))
def _num(neg: bool, c: BigInt, e: int) -> Decimal: return _raw(neg, c, e, 0)
def _nan() -> Decimal: return _raw(False, BigInt(0), 0, 2)
def _even(c: Context) -> Context:
    r = c.copy()
    r.rounding = ROUND_HALF_EVEN
    return r

# ---------------------------------------------------------------- making decimals

struct _Parts:
    _neg: bool
    _c: BigInt
    _e: int
    _k: int
def _made(x) -> _Parts:
    if isinstance(x, _Parts): return x
    elif isinstance(x, Decimal): return _Parts(x._neg, x._c, x._e, x._k)
    elif isinstance(x, str): return _parsed(x)
    elif isinstance(x, float): return _float_parts(x)
    elif isinstance(x, BigInt): return _Parts(x < 0, abs(x), 0, 0)
    elif isinstance(x, (int, bool)): return _Parts(int(x) < 0, abs(BigInt(int(x))), 0, 0)
    elif isinstance(x, DecimalTuple): return _Parts(x.sign == 1, big("".join([str(d) for d in x.digits]) if x.digits else "0"), x.exponent, 0)
    else: return _Parts(x[0] == 1, big("".join([str(d) for d in x[1]])), x[2], 0)
def _parsed(text: str) -> _Parts:
    s = text.strip().replace("_", "")
    neg = s.startswith("-")
    if s[:1] in ["+", "-"]: s = s[1:]
    low = s.lower()
    if low == "inf" or low == "infinity": return _Parts(neg, BigInt(0), 0, 1)
    if low.startswith("nan") and (len(low) == 3 or low[3:].isdigit()) or low == "snan": return _Parts(neg, BigInt(0), 0, 2)
    m, mark, x = low.partition("e")
    whole, _, frac = m.partition(".")
    digits = whole + frac
    ok = digits != "" and digits.isdecimal() and (not mark or x.lstrip("+-").isdecimal() and len(x) - len(x.lstrip("+-")) <= 1)
    if not ok: raise _invalid("ConversionSyntax")
    e = 0
    if mark:
        if len(x) > 18: raise _invalid("ConversionSyntax")
        e = int(x)
    return _Parts(neg, big(digits), e - len(frac), 0)
def _float_parts(x: float) -> _Parts:
    if x != x: return _Parts(False, BigInt(0), 0, 2)
    if x - x != 0.0: return _Parts(x < 0.0, BigInt(0), 0, 1)
    neg = x < 0.0 or x == 0.0 and str(x)[0] == "-"
    a = abs(x)
    # a = m * 2 ** -k with a whole m
    k = 0
    while a != float(int(a)) if a < 9e18 else False:
        a *= 2.0
        k += 1
    m = big(a)
    # m / 2 ** k = m * 5 ** k / 10 ** k
    return _Parts(neg, m * big(5) ** k, -k, 0)
def _from_float(x: float) -> Decimal:
    p = _float_parts(x)
    return _raw(p._neg, p._c, p._e, p._k)
# An operand of a calculation
def _dec(x) -> Decimal:
    if isinstance(x, Decimal): return x
    elif isinstance(x, (int, bool)): return _num(int(x) < 0, abs(BigInt(int(x))), 0)
    elif isinstance(x, BigInt): return _num(x < 0, abs(x), 0)
    elif isinstance(x, float): __error("a Decimal does not work with a float: write Decimal(str(x)) or Decimal(x)")
    else: __error("a Decimal works with another Decimal or an int")
def _any(x) -> Decimal:
    if isinstance(x, float): return _from_float(x)
    else: return _dec(x)
def _same_kind(x) -> bool: return True

# ---------------------------------------------------------------- calculations

def _add(a: Decimal, b: Decimal, c: Context) -> Decimal:
    if a._k != 0 or b._k != 0:
        if a._k == 2 or b._k == 2: return _nan()
        if a._k == 1 and b._k == 1 and a._neg != b._neg: raise _invalid("InvalidOperation")
        return a if a._k == 1 else b
    e = min(a._e, b._e)
    if a._c == 0 and b._c == 0:
        neg = a._neg and b._neg or a._neg != b._neg and c.rounding == ROUND_FLOOR
        return _num(neg, BigInt(0), e)._fix(c)
    if a._c == 0 or b._c == 0:
        x, other = (b, a) if a._c == 0 else (a, b)
        return x._rescale(max(min(e, x._e), x._e - c.prec - 1) if other._e < x._e else x._e, c.rounding)._fix(c)
    # a number far below the other one only decides the rounding
    hi, lo = (a, b) if a._e > b._e else (b, a)
    hc, he, lc, le = hi._c, hi._e, lo._c, lo._e
    if he - le > c.prec + 5:
        room = he + min(-1, _len(hc) - c.prec - 2)
        if _len(lc) + le - 1 < room:
            lc = BigInt(1)
            le = room
    hc = hc * _ten(he - le)
    x = -hc if hi._neg else hc
    y = -lc if lo._neg else lc
    s = x + y
    if s == 0: return _num(c.rounding == ROUND_FLOOR, BigInt(0), le)._fix(c)
    return _num(s < 0, abs(s), le)._fix(c)
def _mul(a: Decimal, b: Decimal, c: Context) -> Decimal:
    neg = a._neg != b._neg
    if a._k != 0 or b._k != 0:
        if a._k == 2 or b._k == 2: return _nan()
        if a.is_zero() or b.is_zero(): raise _invalid("InvalidOperation")
        return _raw(neg, BigInt(0), 0, 1)
    return _num(neg, a._c * b._c, a._e + b._e)._fix(c)
def _div(a: Decimal, b: Decimal, c: Context) -> Decimal:
    neg = a._neg != b._neg
    if a._k != 0 or b._k != 0:
        if a._k == 2 or b._k == 2: return _nan()
        if a._k == 1 and b._k == 1: raise _invalid("InvalidOperation")
        return _raw(neg, BigInt(0), 0, 1) if a._k == 1 else _num(neg, BigInt(0), c.Etiny())
    if b._c == 0:
        if a._c == 0: raise _invalid("DivisionUndefined")
        raise DivisionByZero("[<class 'decimal.DivisionByZero'>]")
    if a._c == 0: return _num(neg, BigInt(0), a._e - b._e)._fix(c)
    shift = _len(b._c) - _len(a._c) + c.prec + 1
    e = a._e - b._e - shift
    q, r = _divmod(a._c * _ten(shift), b._c) if shift >= 0 else _divmod(a._c, b._c * _ten(-shift))
    if r != 0:
        if q % 5 == 0: q = q + 1
    else:
        while e < a._e - b._e:
            t, m = _divmod(q, 10)
            if m != 0: break
            q = t
            e += 1
    return _num(neg, q, e)._fix(c)
def _divide(a: Decimal, b: Decimal, c: Context) -> (Decimal, Decimal):
    neg = a._neg != b._neg
    if a._k == 2 or b._k == 2: return (_nan(), _nan())
    if a._k == 1: raise _invalid("InvalidOperation")
    if b._k == 0 and b._c == 0:
        if a._c == 0: raise _invalid("DivisionUndefined")
        raise DivisionByZero("[<class 'decimal.DivisionByZero'>]")
    ideal = a._e if b._k == 1 else min(a._e, b._e)
    if a._c == 0 or b._k == 1 or a.adjusted() - b.adjusted() <= -2: return (_num(neg, BigInt(0), 0), a._rescale(ideal, c.rounding)._fix(c))
    if a.adjusted() - b.adjusted() > c.prec: raise _invalid("DivisionImpossible")
    x = a._c * _ten(a._e - ideal)
    y = b._c * _ten(b._e - ideal)
    q, r = _divmod(x, y)
    if _len(q) > c.prec: raise _invalid("DivisionImpossible")
    return (_num(neg, q, 0), _num(a._neg, r, ideal)._fix(c))
def _compare(a: Decimal, b: Decimal) -> int:
    if a._k == 2 or b._k == 2: return 2
    if a._k == 1 or b._k == 1:
        x = 0 if a._k == 0 else -1 if a._neg else 1
        y = 0 if b._k == 0 else -1 if b._neg else 1
        return (x > y) - (x < y)
    if a._c == 0 and b._c == 0: return 0
    if a._c == 0: return 1 if b._neg else -1
    if b._c == 0 or a._neg != b._neg: return -1 if a._neg else 1
    s = -1 if a._neg else 1
    p, q = a.adjusted(), b.adjusted()
    if p != q: return s if p > q else -s
    e = min(a._e, b._e)
    x, y = a._c * _ten(a._e - e), b._c * _ten(b._e - e)
    return 0 if x == y else s if x > y else -s
def _ordered(a: Decimal, b: Decimal) -> int:
    r = _compare(a, b)
    if r == 2: raise _invalid("InvalidOperation")
    return r

def _power(x: Decimal, y: Decimal, c: Context) -> Decimal:
    if x._k == 2 or y._k == 2: return _nan()
    if y._k == 0 and y._c == 0:
        if x._k == 0 and x._c == 0: raise _invalid("InvalidOperation")
        return _num(False, BigInt(1), 0)
    whole = y._k == 0 and (y._e >= 0 or y._c % _ten(-y._e) == 0)
    if x._neg and not whole and x._c != 0: raise _invalid("InvalidOperation")
    neg = x._neg and whole and y.to_big() % 2 != 0
    if x._k == 0 and x._c == 0:
        if y._neg: raise DivisionByZero("[<class 'decimal.DivisionByZero'>]")
        return _num(neg, BigInt(0), 0)
    if x._k == 1: return _num(neg, BigInt(0), 0) if y._neg else _raw(neg, BigInt(0), 0, 1)
    if y._k == 1:
        r = _compare(x.copy_abs(), _num(False, BigInt(1), 0))
        if r == 0: return _num(False, BigInt(1), 0)
        return _num(False, BigInt(0), 0) if (r > 0) == y._neg else _raw(False, BigInt(0), 0, 1)
    if whole and y.to_big().is_small() and abs(int(y)) * _len(x._c) < 200000:
        n = abs(int(y))
        p = _num(neg, x._c ** n, x._e * n)
        if not y._neg:
            r = p._fix(_even(c))
            return r
        return _div(_num(False, BigInt(1), 0), p, _even(c))
    # x ** y = exp(y * ln(x))
    wide = Context(c.prec + 15 + max(y.adjusted(), 0) + len(str(abs(x.adjusted()))))
    t = _mul(y, _ln(x.copy_abs(), wide.prec), wide)
    r = _exp(t, wide.prec)
    # an exact result has no more digits than needed: 4 ** 0.5 is 2.000000000000000000000000000
    return _num(neg, r._c, r._e)._fix(_even(c))

# e ** x with about p digits
def _exp(x: Decimal, p: int) -> Decimal:
    if x._c == 0: return _num(False, BigInt(1), 0)
    if x.adjusted() > 7: raise Overflow("[<class 'decimal.Overflow'>]") if not x._neg else _invalid("Underflow")
    # x = n * ln(10) + r, so e ** x = 10 ** n * e ** r
    unit = _ten(p + 6)
    v = _fixed(x, p + 6)
    l10 = _ln10(p + 6)
    n, r = _divmod(v, l10)
    # e ** r = (e ** (r / 256)) ** 256
    r = r // 256
    s, t, k = unit, unit, 1
    while t != 0:
        t = t * r // (unit * k)
        s = s + t
        k += 1
    for _ in range(8): s = s * s // unit
    return _num(False, s, int(n) - p - 6)
# x * 10 ** p as a whole number
def _fixed(x: Decimal, p: int) -> BigInt:
    v = x._c * _ten(x._e + p) if x._e + p >= 0 else x._c // _ten(-x._e - p)
    return -v if x._neg else v
def _atanh_sum(num: BigInt, den: BigInt, unit: BigInt) -> BigInt:
    # 2 * atanh(num / den) in units
    if num < 0: return -_atanh_sum(-num, den, unit)
    t = num * unit * 2 // den
    n2, d2 = num * num, den * den
    s = t
    k = 3
    while t != 0:
        t = t * n2 // d2
        s = s + t // k
        k += 2
    return s
def _ln2(p: int) -> BigInt: return _atanh_sum(BigInt(1), BigInt(3), _ten(p + 5)) // 100000
def _ln10(p: int) -> BigInt:
    # ln 10 = 3 ln 2 + ln 1.25
    return (_atanh_sum(BigInt(1), BigInt(3), _ten(p + 5)) * 3 + _atanh_sum(BigInt(1), BigInt(9), _ten(p + 5))) // 100000
def _ln(x: Decimal, p: int) -> Decimal:
    # x = m * 10 ** e with m from 0.1 to 1, then m * 2 ** k close to 1
    q = p + 8
    unit = _ten(q)
    e = x._e + _len(x._c)
    m = _fixed(_num(False, x._c, -_len(x._c)), q)
    k = 0
    while m * 4 < unit * 3:
        m = m * 2
        k += 1
    s = _atanh_sum(m - unit, m + unit, unit)
    v = s - _ln2(q) * k + _ln10(q) * e
    return _num(v < 0, abs(v), -q)

# ---------------------------------------------------------------- formats

def _formatted(d: Decimal, spec: str) -> str:
    if not spec: return str(d)
    fill, align, sign, zero, width, comma, prec, kind = " ", "", "-", False, 0, "", -1, ""
    s = spec
    if len(s) > 1 and s[1] in "<>=^": fill, align, s = s[0], s[1], s[2:]
    elif s[0] in "<>=^": align, s = s[0], s[1:]
    if s[:1] in ["+", "-", " "]: sign, s = s[0], s[1:]
    if s[:1] == "0":
        zero = True
        s = s[1:]
    i = 0
    while i < len(s) and s[i].isdigit(): i += 1
    if i: width = int(s[:i])
    s = s[i:]
    if s[:1] in [",", "_"]: comma, s = s[0], s[1:]
    if s[:1] == ".":
        i = 1
        while i < len(s) and s[i].isdigit(): i += 1
        if i == 1: raise ValueError(f"invalid format string")
        prec = int(s[1:i])
        s = s[i:]
    if s and s in "eEfFgGn%": kind = s
    elif s: raise ValueError("invalid format string")
    if zero:
        if not align: align = "="
        if fill == " ": fill = "0"
    if not align: align = ">"
    body = ""
    tail = ""
    neg = d._neg
    if d._k != 0: body = "NaN" if d._k == 2 else "Infinity"
    else:
        mode = _context.rounding
        x = _num(d._neg, d._c, d._e + 2) if kind == "%" else d
        big_e = kind in ["E", "G"] or not kind and _context.capitals == 1
        if not kind: kind = "g"
        if prec >= 0:
            if kind in "eE": x = x._digits(prec + 1, mode)
            elif kind in "fF%": x = x._rescale(-prec, mode)
            elif _len(x._c) > max(prec, 1): x = x._digits(max(prec, 1), mode)
        if x._c == 0 and x._e > 0 and kind in "fF%": x = x._rescale(0, mode)
        digits = str(x._c)
        left = x._e + len(digits)
        dot = left
        if kind in "eE": dot = 1 - prec if x._c == 0 and prec >= 0 else 1
        elif kind in "gGn" and not (x._e <= 0 and left > -6): dot = 1
        whole, frac = "0", ""
        if dot < 0: whole, frac = "0", "0" * -dot + digits
        elif dot > len(digits): whole = digits + "0" * (dot - len(digits))
        else: whole, frac = digits[:dot] if dot > 0 else "0", digits[dot:]
        e = left - dot
        if comma: whole = _grouped(whole, comma)
        body = whole + ("." + frac if frac else "")
        if e != 0 or kind in "eE": tail = ("E" if big_e else "e") + f"{e:+d}"
        if kind == "%": tail = "%"
        neg = x._neg
    lead = "-" if neg else "" if sign == "-" else sign
    n = len(lead) + len(body) + len(tail)
    if align == "=": return lead + _padded_group(body, fill, width - len(lead) - len(tail), comma) + tail
    t = lead + body + tail
    pad = max(width - n, 0)
    return t + fill * pad if align == "<" else fill * pad + t if align == ">" else fill * (pad // 2) + t + fill * (pad - pad // 2)
def _grouped(s: str, comma: str) -> str:
    out = ""
    for i, c in enumerate(s):
        if i > 0 and (len(s) - i) % 3 == 0: out += comma
        out += c
    return out
def _padded_group(body: str, fill: str, width: int, comma: str) -> str:
    if not comma or fill != "0": return fill * max(width - len(body), 0) + body
    whole, point, frac = body.partition(".")
    plain = whole.replace(comma, "")
    while len(_grouped(plain, comma)) + len(point) + len(frac) < width: plain = "0" + plain
    s = _grouped(plain, comma)
    return s + point + frac
