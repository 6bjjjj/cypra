# Exact rational numbers of unlimited size.
#
#   from fractions import Fraction
#   x = Fraction(1, 3) + Fraction(1, 6)          # Fraction(1, 2); the other operand may be an int
#   print(x, Fraction("3.125"), Fraction(0.1).limit_denominator(100), float(x), round(x), sum([x, x]))
#
# Fraction(x) and Fraction(n, d) take ints, BigInts, floats (exactly), texts and Fractions; the function fraction() does the same.
# An operation with a float gives a float, comparisons with floats are exact. numerator, denominator and the results of
# `//`, math.floor(), ceil(), trunc() and round() are BigInt (see the module bigint).
# Difference from Python: write the fraction first in comparisons.

import bigint as _bigint
from bigint import BigInt as _BigInt

struct _Missing: pass
# A numerator and a denominator in lowest terms
struct _Terms:
    n: _BigInt
    d: _BigInt
def _terms(n, d) -> _Terms:
    if isinstance(n, (int, bool)) and isinstance(d, _Missing): return _Terms(_BigInt(int(n)), _BigInt(1))
    elif isinstance(n, int) and isinstance(d, int):
        if d == 0: raise ZeroDivisionError(f"Fraction({n}, 0)")
        g = _bigint.gcd(n, d)
        if d < 0: g = -g
        return _Terms(_BigInt(n) // g, _BigInt(d) // g)
    else:
        f = fraction(n, d)
        return _Terms(f.numerator, f.denominator)

struct Fraction:
    numerator: _BigInt       # lowest terms, denominator > 0
    denominator: _BigInt
    def __init__(self, numerator=0, denominator=_Missing()):
        if isinstance(numerator, _Terms):
            self.numerator = numerator.n
            self.denominator = numerator.d
        else:
            r = _terms(numerator, denominator)
            self.numerator = r.n
            self.denominator = r.d
    @staticmethod
    def parse(s: str) -> Fraction: return _parse(s)
    @staticmethod
    def from_float(f: float) -> Fraction: return _from_float(f)

    def __add__(self, o):
        if isinstance(o, float): return float(self) + o
        else:
            b = fraction(o)
            return _sum(self, b.numerator, b.denominator)
    def __sub__(self, o):
        if isinstance(o, float): return float(self) - o
        else:
            b = fraction(o)
            return _sum(self, -b.numerator, b.denominator)
    def __mul__(self, o):
        if isinstance(o, float): return float(self) * o
        else:
            b = fraction(o)
            return _product(self.numerator, self.denominator, b.numerator, b.denominator)
    def __truediv__(self, o):
        if isinstance(o, float): return float(self) / o
        else:
            b = fraction(o)
            if not b.numerator: raise ZeroDivisionError(f"Fraction({self.numerator}, 0)")
            if b.numerator < 0: return _product(self.numerator, self.denominator, -b.denominator, -b.numerator)
            return _product(self.numerator, self.denominator, b.denominator, b.numerator)
    def __floordiv__(self, o):
        if isinstance(o, (float, f32)): return float(self) // o
        b = fraction(o)
        return self.numerator * b.denominator // (self.denominator * b.numerator)
    def __mod__(self, o):
        if isinstance(o, (float, f32)): return float(self) % o
        b = fraction(o)
        return _ratio(self.numerator * b.denominator % (b.numerator * self.denominator), self.denominator * b.denominator)
    def __pow__(self, e: int) -> Fraction:
        if e >= 0: return _raw(self.numerator ** e, self.denominator ** e)
        if not self.numerator: raise ZeroDivisionError(f"Fraction({self.denominator ** -e}, 0)")
        n = self.denominator ** -e
        d = self.numerator ** -e
        return _raw(-n, -d) if d < 0 else _raw(n, d)
    def __radd__(self, o): return self + o
    def __rmul__(self, o): return self * o
    def __rsub__(self, o):
        if isinstance(o, (float, f32)): return o - float(self)         # not -self + o: -0.0 - 0 is -0.0
        else: return -self + o
    def __rtruediv__(self, o):
        if isinstance(o, float): return o / float(self)
        else: return fraction(o) / self
    def __rfloordiv__(self, o):
        if isinstance(o, (float, f32)): return o // float(self)
        return fraction(o) // self
    def __rmod__(self, o):
        if isinstance(o, (float, f32)): return o % float(self)
        return fraction(o) % self
    def __neg__(self) -> Fraction: return _raw(-self.numerator, self.denominator)
    def __pos__(self) -> Fraction: return self
    def __abs__(self) -> Fraction: return _raw(abs(self.numerator), self.denominator)

    def __eq__(self, o) -> bool:
        if isinstance(o, str): return False                         # a text is never a number, also when it looks like one
        elif isinstance(o, (float, f32)): return _versus(self, o) == 0.0
        else:
            b = fraction(o)
            return self.numerator == b.numerator and self.denominator == b.denominator
    def __lt__(self, o) -> bool: return _versus(self, o) < 0.0
    def __le__(self, o) -> bool: return _versus(self, o) <= 0.0
    def __gt__(self, o) -> bool: return _versus(self, o) > 0.0
    def __ge__(self, o) -> bool: return _versus(self, o) >= 0.0
    def __hash__(self) -> int: return hash(self.numerator) *% 1000003 +% hash(self.denominator)
    def __bool__(self) -> bool: return bool(self.numerator)
    def __float__(self) -> float: return self.numerator / self.denominator
    def __int__(self) -> int: return int(self.trunc())
    def __str__(self) -> str: return str(self.numerator) if self.denominator == 1 else f"{self.numerator}/{self.denominator}"
    def __repr__(self) -> str: return f"Fraction({self.numerator}, {self.denominator})"
    # With e, f, g or % the value is formatted as a float, otherwise as text: f"{x:.3f}", f"{x:>10}"
    def __format__(self, spec: str) -> str: return f"{float(self):{spec}}" if spec and spec[-1] in "eEfFgG%" else f"{str(self):{spec}}"

    def floor(self) -> _BigInt: return self.numerator // self.denominator
    def ceil(self) -> _BigInt: return -(-self.numerator // self.denominator)
    def trunc(self) -> _BigInt: return self.floor() if self.numerator > 0 else self.ceil()
    # Nearest integer, halves to the even one
    def round(self) -> _BigInt:
        q, r = _bigint.divmod(self.numerator, self.denominator)
        c = _sign(r * 2 - self.denominator)
        return q + 1 if c > 0 or (c == 0 and q & 1 == 1) else q
    def __floor__(self) -> _BigInt: return self.floor()
    def __ceil__(self) -> _BigInt: return self.ceil()
    def __trunc__(self) -> _BigInt: return self.trunc()
    def __round__(self, ndigits=None):
        if ndigits is None: return self.round()
        else: return self.round_to(ndigits)
    # Rounded to so many decimal places
    def round_to(self, digits: int) -> Fraction:
        p = _BigInt(10) ** abs(digits)
        return _ratio((self * p).round(), p) if digits > 0 else _ratio((self / p).round() * p, _BigInt(1))
    def is_integer(self) -> bool: return self.denominator == 1
    def as_integer_ratio(self) -> (_BigInt, _BigInt): return (self.numerator, self.denominator)
    # Closest fraction with a denominator of at most `max_denominator`: recovers 1/3 from Fraction(0.3333333333)
    def limit_denominator(self, max_denominator: int = 1000000) -> Fraction:
        limit = max_denominator
        if limit < 1: raise ValueError("max_denominator should be at least 1")
        if self.denominator <= limit: return self
        # walk through the convergents of the continued fraction
        p0, q0, p1, q1 = _BigInt(0), _BigInt(1), _BigInt(1), _BigInt(0)
        n = self.numerator
        d = self.denominator
        while True:
            a, r = _bigint.divmod(n, d)
            q2 = q0 + a * q1
            if q2 > limit: break
            p0, q0, p1, q1 = p1, q1, p0 + a * p1, q2
            n, d = d, r
        k = (-q0 + limit) // q1
        if d * (q0 + k * q1) * 2 <= self.denominator: return _raw(p1, q1)
        return _raw(p0 + k * p1, q0 + k * q1)

# Converts an int, _BigInt, float, text ("3/4", "-1.25", "2e-3") or Fraction; with d, the quotient of two of them.
def fraction(x, d=_Missing()) -> Fraction:
    if isinstance(d, _Missing):
        if isinstance(x, Fraction): return x
        elif isinstance(x, _BigInt): return _raw(x, _BigInt(1))
        elif isinstance(x, str): return _parse(x)
        elif isinstance(x, float): return _from_float(x)
        else: return _raw(_BigInt(x), _BigInt(1))
    else: return fraction(x) / fraction(d)

def _raw(n: _BigInt, d: _BigInt) -> Fraction: return Fraction(_Terms(n, d))
# n / d in lowest terms, d != 0
def _ratio(n: _BigInt, d: _BigInt) -> Fraction:
    g = _bigint.gcd(n, d)
    if d < 0: g = -g
    return _raw(n, d) if g == 1 else _raw(n // g, d // g)

# Knuth, volume 2, 4.5.1: small gcds instead of one large one
def _sum(a: Fraction, n: _BigInt, d: _BigInt) -> Fraction:
    g = _bigint.gcd(a.denominator, d)
    if g == 1: return _raw(a.numerator * d + n * a.denominator, a.denominator * d)
    s = a.denominator // g
    t = a.numerator * (d // g) + n * s
    h = _bigint.gcd(t, g)
    return _raw(t, s * d) if h == 1 else _raw(t // h, s * (d // h))
def _product(a: _BigInt, b: _BigInt, c: _BigInt, d: _BigInt) -> Fraction:
    g = _bigint.gcd(a, d)
    h = _bigint.gcd(c, b)
    if not g == 1:
        a = a // g
        d = d // g
    if not h == 1:
        c = c // h
        b = b // h
    return _raw(a * c, b * d)
def _sign(x: _BigInt) -> int: return 1 if x > 0 else -1 if x < 0 else 0
def _cross(a: Fraction, b: Fraction) -> int: return _sign(a.numerator * b.denominator - b.numerator * a.denominator)

# Below 0 when a is the smaller one, 0 when they are equal, nan when o is: an infinite number is no fraction, but can be compared
def _versus(a: Fraction, o) -> float:
    if isinstance(o, (float, f32)):
        if o - o != 0.0: return -float(o)
    return float(_cross(a, fraction(o)))

def _from_float(x: float) -> Fraction:
    if x != x: raise ValueError("cannot convert NaN to integer ratio")
    if x - x != 0.0: raise OverflowError("cannot convert Infinity to integer ratio")
    # scale until the value is an integer; both steps are exact
    k = 0
    while x != 0.0 and abs(x) < 1e16 and x % 1.0 != 0.0:
        x *= 2.0
        k += 1
    return _ratio(_bigint.big(x), _BigInt(1) << k)

def _parse(s: str) -> Fraction:
    t = s.strip()
    try:
        if "/" in t:
            n, _, d = t.partition("/")
            if not n.strip()[-1:].isdigit() or not d.strip()[:1].isdigit(): raise ValueError("")
            q = _bigint.big(d)
            if not q: raise ZeroDivisionError(f"Fraction({_bigint.big(n)}, 0)")
            return _ratio(_bigint.big(n), q)
        m, _, e = t.lower().partition("e")
        if t.lower().endswith("e") or e != e.strip(): raise ValueError("")
        whole, _, digits = m.partition(".")
        neg = whole.startswith("-")
        if neg or whole.startswith("+"): whole = whole[1:]
        if whole + digits == "" or not (whole + digits).replace("_", "").isdigit(): raise ValueError("")
        if (whole != "" and not whole[:1].isdigit()) or whole.endswith("_") or digits.startswith("_") or digits.endswith("_"): raise ValueError("")
        n = _bigint.big(whole + digits)
        if neg: n = -n
        k = (int(e) if e else 0) - len(digits.replace("_", ""))
        return _raw(n * _BigInt(10) ** k, _BigInt(1)) if k >= 0 else _ratio(n, _BigInt(10) ** -k)
    except ValueError:
        raise ValueError(f"Invalid literal for Fraction: {s!r}")
