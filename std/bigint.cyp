# Integers of unlimited size.
#
#   from bigint import BigInt, big
#   n = big(2) ** 200 + 1              # the other operand may be a plain int
#   print(n % 1000007, big("123456789012345678901234567890") // 7, n > 5)
#
# `big(x)` converts an int, a float (truncated) or a text (`big("ff", 16)`); `BigInt(5)` is the constructor for an int.
# Operators: + - * // % ** / & | ^ ~ << >> and comparisons, all with Python's rules (floor division, two's complement);
# `/` gives a correctly rounded float, `int(n)` and `float(n)` raise OverflowError when the value does not fit. With a float
# on one side, + - * / give a float and comparisons are exact.
# Differences from Python's int: write the big number first in comparisons (`n == 5`, not `5 == n`), use
# `sum(xs, big(0))`. pow(b, e, m) works when b is a BigInt; `bigint.pow` and `bigint.divmod` also take ints and give BigInts.
#
# Values below 2**63 are kept in a machine word and cost little more than an int. Larger ones are lists of 32-bit limbs, which the
# loops in bigint.h take two at a time, multiplied by the schoolbook method, Karatsuba's or a number-theoretic transform depending on the size.

import _libm

extern "bigint.h" def cyn_add(r: list[u32], a: list[u32], b: list[u32]) threadsafe changes r
extern "bigint.h" def cyn_sub(r: list[u32], a: list[u32], b: list[u32]) threadsafe changes r
extern "bigint.h" def cyn_mul(r: list[u32], a: list[u32], b: list[u32]) threadsafe changes r
extern "bigint.h" def cyn_divmod(q: list[u32], r: list[u32], a: list[u32], b: list[u32]) threadsafe changes q, r
extern "bigint.h" def cyn_digits(m: list[u32], out: list[u8], end: int) threadsafe changes out
extern "bigint.h" def cyn_read(m: list[u32], digits: list[u8], a: int, b: int) -> int threadsafe changes m

struct BigInt:
    _v: int                  # the value, or +1/-1 when there are limbs
    _m: list[u32]? = None    # magnitude, least significant limb first; only for values outside the int range

    @staticmethod
    def parse(s: str, base: int = 10) -> BigInt: return _parse(s, base)
    @staticmethod
    def from_bytes(data: list[u8], byteorder: str = "big", signed: bool = False) -> BigInt:
        d = data if _is_big_endian(byteorder) else data[::-1]
        m: list[u32] = []
        for end in range(len(d), 0, -4):
            w: u32 = 0
            for x in d[max(end - 4, 0):end]: w = w << 8 | u32(x)
            m.append(w)
        r = _make(False, m)
        if signed and d and d[0] >= 128: return r - (BigInt(1) << 8 * len(d))
        return r

    def __add__(self, o):
        if isinstance(o, float): return float(self) + o
        else: return _add(self, _b(o))
    def __sub__(self, o):
        if isinstance(o, float): return float(self) - o
        else: return _sub(self, _b(o))
    def __mul__(self, o):
        if isinstance(o, float): return float(self) * o
        else: return _mul(self, _b(o))
    def __floordiv__(self, o) -> BigInt:
        b = _b(o)
        if self._m is None and b._m is None and b._v != -1: return BigInt(self._v // b._v)
        # a small quotient follows from the leading 64 bits, unless they are on the edge
        x, y = self._m, b._m
        if x is not None and y is not None and self._v > 0 and b._v > 0 and len(x) - len(y) <= 1:
            at = max(_bits(x) - 63, _bits(y) - 63, 0)
            u, v = _window(x, at), _window(y, at)
            if v >> 32 != 0:
                q = u // (v + 1)
                if (u + 1) // v == q: return BigInt(int(q))
        return divmod(self, b)[0]
    def __mod__(self, o) -> BigInt:
        b = _b(o)
        if self._m is None and b._m is None: return BigInt(self._v % b._v)
        x, y = self._m, b._m
        if x is not None and y is not None and b._v > 0 and len(y) < _BLOCKS:
            # only the remainder: modulo a prime of some hundred bits this is most of the work
            if _cmpm(x, y) < 0: return self if self._v > 0 else _make(False, _subm(y, x))
            r: list[u32] = [0] * len(y)
            none: list[u32] = []
            cyn_divmod(none, r, x, y)
            m = _make(False, r)
            return m if self._v > 0 or m._v == 0 else b - m
        return divmod(self, b)[1]
    def __truediv__(self, o) -> float:
        if isinstance(o, float): return float(self) / o
        else: return _truediv(self, _b(o))
    def __pow__(self, e, m=_Missing()) -> BigInt: return pow(self, e, m)
    def __radd__(self, o): return self + o
    def __rsub__(self, o): return -self + o
    def __rmul__(self, o): return self * o
    def __rfloordiv__(self, o: int) -> BigInt: return BigInt(o) // self
    def __rmod__(self, o: int) -> BigInt: return BigInt(o) % self
    def __rtruediv__(self, o) -> float:
        if isinstance(o, float): return o / float(self)
        else: return BigInt(o) / self
    def __rpow__(self, b: int) -> BigInt: return pow(b, self)

    def __neg__(self) -> BigInt:
        m = self._m
        if m is None:
            if self._v != -9223372036854775807 - 1: return BigInt(-self._v)
            return BigInt(1, _mag(self))
        return _make(self._v > 0, m)
    def __pos__(self) -> BigInt: return self
    def __abs__(self) -> BigInt: return -self if self._v < 0 else self
    def __invert__(self) -> BigInt: return -self - 1

    def __and__(self, o) -> BigInt: return _bitop(self, _b(o), 0)
    def __or__(self, o) -> BigInt: return _bitop(self, _b(o), 1)
    def __xor__(self, o) -> BigInt: return _bitop(self, _b(o), 2)
    def __rand__(self, o: int) -> BigInt: return self & o
    def __ror__(self, o: int) -> BigInt: return self | o
    def __rxor__(self, o: int) -> BigInt: return self ^ o
    def __lshift__(self, n: int) -> BigInt:
        if n < 0: raise ValueError("negative shift count")
        if self._m is None and (self._v == 0 or n + self._v.bit_length() < 63): return BigInt(self._v << n)
        return _make(self._v < 0, _shlm(_mag(self), n))
    def __rshift__(self, n: int) -> BigInt:
        if n < 0: raise ValueError("negative shift count")
        if self._m is None: return BigInt(self._v >> min(n, 63))
        if self._v < 0: return ~(~self >> n)
        return _make(False, _shrm(_mag(self), n))

    def __eq__(self, o) -> bool: return _order(self, o) == 0
    def __lt__(self, o) -> bool: return _order(self, o) < 0
    def __le__(self, o) -> bool: return _order(self, o) <= 0
    def __gt__(self, o) -> bool: return _order(self, o) > 0
    def __ge__(self, o) -> bool: return _order(self, o) >= 0
    def __hash__(self) -> int:
        h = self._v
        m = self._m
        if m is not None:
            for x in m: h = (h ^ int(x)) *% 0x2127599BF4325C37 +% (h >> 29)
        return h
    def __bool__(self) -> bool: return self._v != 0

    def __int__(self) -> int:
        if self._m is not None: raise OverflowError("BigInt too large to convert to int")
        return self._v
    def __float__(self) -> float:
        m = self._m
        if m is None: return float(self._v)
        # 64 leading bits, the last of which also stands for everything below: rounds correctly
        e = _bits(m) - 64
        x = _window(m, e)
        if _any_below(m, e): x |= 1
        r = _libm.ldexp(float(x), i32(min(e, 5000)))
        if r - r != 0.0: raise OverflowError("BigInt too large to convert to float")
        return -r if self._v < 0 else r
    def __str__(self) -> str: return str(self._v) if self._m is None else self.to_base(10)
    def __repr__(self) -> str: return str(self)

    # As for an int: f"{n:,}", f"{n:>40}", f"{n:#x}"; with e, f, g or % the value is formatted as a float.
    def __format__(self, spec: str) -> str: return _format(self, spec)

    # Text in base 2 to 36, without a prefix: big(255).to_base(16) == "ff"
    def to_base(self, base: int) -> str:
        if base < 2 or base > 36: raise ValueError("base must be >= 2 and <= 36")
        d = _digits(_mag(self), base)
        return ("-" if self._v < 0 else "") + d.decode()
    def hex(self) -> str: return _prefixed("0x", self.to_base(16))
    def bin(self) -> str: return _prefixed("0b", self.to_base(2))
    def oct(self) -> str: return _prefixed("0o", self.to_base(8))

    def bit_length(self) -> int: return _bits(_mag(self))
    def bit_count(self) -> int: return sum(x.bit_count() for x in _mag(self))
    # True when the value fits in an int, so that int(n) works
    def is_small(self) -> bool: return self._m is None
    def to_bytes(self, length: int, byteorder: str = "big", signed: bool = False) -> list[u8]:
        backwards = _is_big_endian(byteorder)
        if self._v < 0 and not signed: raise OverflowError("can't convert negative BigInt to unsigned")
        x = self
        if self._v < 0: x = self + (BigInt(1) << 8 * length)
        limit = 8 * length - (1 if signed and self._v >= 0 else 0)
        if x._v < 0 or x.bit_length() > limit or (self._v < 0 and x.bit_length() < 8 * length):
            raise OverflowError("BigInt too big to convert")
        m = _mag(x)
        out: list[u8] = [0] * length
        for i in range(min(length, 4 * len(m))): out[i] = u8(m[i // 4] >> 8 * (i % 4) & 255)
        return out[::-1] if backwards else out

# Converts an int, a float (truncating), a text in the given base, or a BigInt.
def big(x, base: int = 10) -> BigInt:
    if isinstance(x, BigInt): return x
    elif isinstance(x, str): return _parse(x, base)
    elif isinstance(x, float): return _from_float(x)
    else: return BigInt(x)

# Floor division and remainder at once: a == q * b + r, where r has the sign of b.
def divmod(a, b) -> (BigInt, BigInt):
    x = _b(a)
    y = _b(b)
    if y._v == 0: raise ZeroDivisionError("integer division or modulo by zero")
    if x._m is None and y._m is None and y._v != -1: return (BigInt(x._v // y._v), BigInt(x._v % y._v))
    q, r = _divmodm(_mag(x), _mag(y))
    if (x._v < 0) == (y._v < 0): return (_make(False, q), _make(x._v < 0, r))
    if not r: return (_make(True, q), BigInt(0))
    return (_make(True, _addm(q, [1])), _make(y._v < 0, _subm(_mag(y), r)))

# b ** e, or b ** e % m when m is given (then e may be negative if b is invertible modulo m).
def pow(b, e, m=_Missing()) -> BigInt:
    x = _b(b)
    n = _b(e)
    if isinstance(m, _Missing):
        if n._v < 0: raise ValueError("negative exponent: the result is not an integer")
        if n._v == 0 or x == 1: return BigInt(1)
        if n._v == 2 and n._m is None: return _mul(x, x)
        if x._v == 0: return x
        if x == -1: return x if n & 1 == 1 else BigInt(1)
        if n._m is not None: raise OverflowError("the exponent is too large")
        return _make(x._v < 0 and n._v % 2 == 1, _powm(_mag(x), n._v))
    else:
        d = _b(m)
        if d._v == 0: raise ValueError("pow() 3rd argument cannot be 0")
        if n._v < 0:
            x = _inverse(x % d, d)
            n = -n
        r = _make(False, _powmod(_mag(x % abs(d)), _mag(n), _mag(d)))
        return r + d if d._v < 0 and r._v != 0 else r

def gcd(a, b) -> BigInt:
    x = _b(a)
    y = _b(b)
    if x._m is None and y._m is None:
        p = _abs(x._v)
        q = _abs(y._v)
        while q != 0: p, q = q, p % q
        return BigInt(int(p)) if p >> 63 == 0 else _make(False, [0, 0x80000000])
    return _make(False, _gcdm(_mag(x), _mag(y)))
def lcm(a, b) -> BigInt:
    x = _b(a)
    y = _b(b)
    if x._v == 0 or y._v == 0: return BigInt(0)
    return abs(x // gcd(x, y) * y)

# Largest r with r * r <= n
def isqrt(n) -> BigInt:
    x = _b(n)
    if x._v < 0: raise ValueError("isqrt() argument must be nonnegative")
    if x._v == 0: return x
    # Newton's method, doubling the number of correct digits in each step
    c = (x.bit_length() - 1) // 2
    a = BigInt(1)
    d = 0
    for s in range(c.bit_length() - 1, -1, -1):
        e = d
        d = c >> s
        a = (a << d - e - 1) + (x >> 2 * c - e - d + 1) // a
    return a - 1 if a * a > x else a

def factorial(n: int) -> BigInt:
    if n < 0: raise ValueError("factorial() not defined for negative values")
    return _product(1, n) if n > 1 else BigInt(1)
def perm(n: int, k: int) -> BigInt:
    if n < 0 or k < 0: raise ValueError("n and k must be non-negative integers")
    return BigInt(0) if k > n else BigInt(1) if k == 0 else _product(n - k + 1, n)
def comb(n: int, k: int) -> BigInt: return perm(n, min(k, n - k)) // factorial(min(k, n - k)) if 0 <= k <= n else perm(n, k)

# ---------------------------------------------------------------- helpers

struct _Missing: pass

# [[fill]align][sign][#][0][width][,_][type]
def _format(n: BigInt, spec: str) -> str:
    if spec and spec[-1] in "eEfFgG%": return f"{float(n):{spec}}"
    fill, align, i = " ", ">", 0
    if len(spec) > 1 and spec[1] in "<>=^": fill, align, i = spec[0], spec[1], 2
    elif spec and spec[0] in "<>=^": align, i = spec[0], 1
    end = len(spec)
    kind = "d"
    if end > i and spec[end - 1] in "bdnoxX":
        kind = spec[end - 1]
        end -= 1
    sign = ""
    if i < end and spec[i] in "+- ":
        sign = spec[i] if spec[i] != "-" else ""
        i += 1
    prefix = ""
    if i < end and spec[i] == "#":
        prefix = "" if kind in "dn" else "0" + kind
        i += 1
    if i < end and spec[i] == "0":
        if i == 0 or spec[i - 1] not in "<>=^": fill, align = "0", "="
        i += 1
    width = 0
    while i < end and spec[i].isdigit():
        width = width * 10 + int(spec[i])
        i += 1
    group = ""
    if i < end and spec[i] in ",_":
        group = spec[i]
        i += 1
        if group == "," and kind not in "dn": raise ValueError(f"Cannot specify ',' with '{kind}'.")
    if i < end: raise ValueError(f"Invalid format specifier '{spec}' for object of type 'int'")
    t = abs(n).to_base(16 if kind in "xX" else 8 if kind == "o" else 2 if kind == "b" else 10)
    if kind == "X": t = t.upper()
    sign = "-" if n._v < 0 else sign
    size = 3 if kind in "dn" else 4
    if fill == "0" and align == "=" and group:
        # zeros take part in the grouping
        while len(sign + prefix) + len(t) + (len(t) - 1) // size < width: t = "0" + t
    if group:
        first = (len(t) - 1) % size + 1
        t = t[:first] + "".join([group + t[k:k + size] for k in range(first, len(t), size)])
    head = sign + prefix
    pad = max(0, width - len(head) - len(t))
    if align == "<": return head + t + fill * pad
    if align == "=": return head + fill * pad + t
    if align == "^": return fill * (pad // 2) + head + t + fill * (pad - pad // 2)
    return fill * pad + head + t

def _b(x) -> BigInt:
    if isinstance(x, BigInt): return x
    else: return BigInt(x)

def _is_big_endian(order: str) -> bool:
    if order != "big" and order != "little": raise ValueError("byteorder must be either 'little' or 'big'")
    return order == "big"

def _prefixed(p: str, s: str) -> str: return "-" + p + s[1:] if s[0] == "-" else p + s

def _abs(v: int) -> u64: return u64(v) if v >= 0 else u64(-(v + 1)) + 1
def _mag(x: BigInt) -> list[u32]:
    m = x._m
    if m is not None: return m
    if x._v == 0: return []
    u = _abs(x._v)
    if u >> 32 == 0: return [u32(u)]
    return [u32(u & 0xFFFFFFFF), u32(u >> 32)]

# Value from sign and magnitude; takes ownership of `m`.
def _make(neg: bool, m: list[u32]) -> BigInt:
    n = len(m)
    while n > 0 and m[n - 1] == 0: n -= 1
    if n <= 2:
        if n == 0: return BigInt(0)
        u = _low64(m)
        if u < 0x8000000000000000: return BigInt(-int(u) if neg else int(u))
        if neg and u == 0x8000000000000000: return BigInt(-9223372036854775807 - 1)
    if n < len(m): m = m[:n]
    return BigInt(-1 if neg else 1, m)

def _cmp(a: BigInt, b: BigInt) -> int:
    if a._m is None and b._m is None: return int(a._v > b._v) - int(a._v < b._v)
    neg = a._v < 0
    if neg != (b._v < 0): return -1 if neg else 1
    # a value without limbs is nearer to zero than one with them
    x, y = a._m, b._m
    c = (0 if y is None else -1) if x is None else 1 if y is None else _cmpm(x, y)
    return -c if neg else c

# The same for an int or a float on the right: exact, and nan is not equal, less or greater.
def _order(a: BigInt, o):
    if isinstance(o, float):
        if o - o != 0.0: return -o                  # infinity or nan
        t = _from_float(o)
        c = _cmp(a, t)
        return float(c) if c != 0 else float(t) - o
    else: return _cmp(a, _b(o))

def _add(a: BigInt, b: BigInt) -> BigInt:
    if a._m is None and b._m is None:
        s = a._v +% b._v
        if ((a._v ^ s) & (b._v ^ s)) >= 0: return BigInt(s)
    return _add_large(a, b)
def _sub(a: BigInt, b: BigInt) -> BigInt:
    if a._m is None and b._m is None:
        s = a._v -% b._v
        if ((a._v ^ b._v) & (a._v ^ s)) >= 0: return BigInt(s)
    return _add_large(a, -b)
def _mul(a: BigInt, b: BigInt) -> BigInt:
    if a._m is None and b._m is None and abs(float(a._v) * float(b._v)) < 9.2e18: return BigInt(a._v *% b._v)
    return _make((a._v < 0) != (b._v < 0), _mulm(_mag(a), _mag(b)))
def _add_large(a: BigInt, b: BigInt) -> BigInt:
    x = _mag(a)
    y = _mag(b)
    na = a._v < 0
    if na == (b._v < 0): return _make(na, _addm(x, y))
    c = _cmpm(x, y)
    if c == 0: return BigInt(0)
    return _make(na, _subm(x, y)) if c > 0 else _make(not na, _subm(y, x))

def _bitop(a: BigInt, b: BigInt, op: int) -> BigInt:
    if a._m is None and b._m is None:
        return BigInt(a._v & b._v if op == 0 else a._v | b._v if op == 1 else a._v ^ b._v)
    if op == 0:
        # n & 1, n & 0xFFFF: the lowest 64 bits decide
        if b._m is None and b._v >= 0: return BigInt(int(_low_twos(a) & u64(b._v)))
        if a._m is None and a._v >= 0: return BigInt(int(_low_twos(b) & u64(a._v)))
    n = max(len(_mag(a)), len(_mag(b))) + 1
    x = _twos(a, n)
    y = _twos(b, n)
    if op == 0:
        for i in range(n): x[i] &= y[i]
    elif op == 1:
        for i in range(n): x[i] |= y[i]
    else:
        for i in range(n): x[i] ^= y[i]
    if x[n - 1] >> 31 == 0: return _make(False, x)
    return _make(True, _negate(x))

# The lowest 64 bits of the two's complement
def _low_twos(a: BigInt) -> u64:
    u = _low64(_mag(a))
    return 0 -% u if a._v < 0 else u
# Two's complement of a value in n limbs, as a new list
def _twos(a: BigInt, n: int) -> list[u32]:
    x = _padded(_mag(a), n)
    return _negate(x) if a._v < 0 else x
def _negate(x: list[u32]) -> list[u32]:
    c: u64 = 1
    for i in range(len(x)):
        t = u64(~x[i]) +% c
        x[i] = u32(t & 0xFFFFFFFF)
        c = t >> 32
    return x

def _from_float(x: float) -> BigInt:
    if x != x: raise ValueError("cannot convert float NaN to integer")
    if x - x != 0.0: raise OverflowError("cannot convert float infinity to integer")
    if abs(x) < 9e18: return BigInt(int(x))
    e = int(_libm.ilogb(x)) - 52
    return BigInt(int(_libm.ldexp(x, i32(-e)))) << e

def _truediv(a: BigInt, b: BigInt) -> float:
    if b._v == 0: raise ZeroDivisionError("division by zero")
    if a._v == 0: return 0.0
    if a._m is None and b._m is None and abs(a._v) < 1 << 53 and abs(b._v) < 1 << 53: return float(a._v) / float(b._v)
    x = abs(a)
    y = abs(b)
    s = 63 - (x.bit_length() - y.bit_length())     # the quotient gets 63 or 64 bits
    tiny = s > 1074 + 10                           # subnormal result: round here, at the last representable bit
    if tiny: s = 1074
    q, r = divmod(x << max(s, 0), y << max(-s, 0))
    if tiny:
        c = _cmp(r * 2, y)
        if c > 0 or (c == 0 and q._v % 2 == 1): q = q + 1
    elif r._v != 0: q = q | 1
    v = _libm.ldexp(float(q), i32(max(-s, -2000))) if -s < 2000 else 1e308 * 10.0
    if v - v != 0.0: raise OverflowError("integer division result too large for a float")
    return -v if (a._v < 0) != (b._v < 0) else v

def _product(lo: int, hi: int) -> BigInt:
    if hi - lo < 16:
        r = BigInt(lo)
        for i in range(lo + 1, hi + 1): r = r * i
        return r
    mid = (lo + hi) // 2
    return _product(lo, mid) * _product(mid + 1, hi)

# ---------------------------------------------------------------- magnitudes: lists of limbs without leading zeros

def _trim(m: list[u32]) -> list[u32]:
    while m and m[-1] == 0: m.pop()
    return m
def _low(m: list[u32], k: int) -> list[u32]: return _trim(m[:k])
def _padded(m: list[u32], n: int) -> list[u32]:
    r: list[u32] = [0] * n
    for i in range(len(m)): r[i] = m[i]
    return r
# hi * 2**(32k) + lo, where lo has at most k limbs
def _join(hi: list[u32], lo: list[u32], k: int) -> list[u32]:
    if not hi: return lo
    r: list[u32] = [0] * (k + len(hi))
    for i in range(len(lo)): r[i] = lo[i]
    j = k
    for x in hi:
        r[j] = x
        j += 1
    return r

def _bits(m: list[u32]) -> int: return 32 * (len(m) - 1) + int(m[-1]).bit_length() if m else 0
def _low64(m: list[u32]) -> u64:
    if not m: return 0
    return u64(m[1]) << 32 | u64(m[0]) if len(m) > 1 else u64(m[0])
# 64 bits from the given bit position on
def _window(m: list[u32], pos: int) -> u64:
    k = pos // 32
    s = pos % 32
    if k >= len(m): return 0
    r = u64(m[k]) >> s
    if k + 1 < len(m): r |= u64(m[k + 1]) << 32 - s
    if k + 2 < len(m) and s > 0: r |= u64(m[k + 2]) << 64 - s
    return r
def _any_below(m: list[u32], bits: int) -> bool:
    k = bits // 32
    for i in range(min(k, len(m))):
        if m[i] != 0: return True
    return k < len(m) and int(m[k]) & ((1 << bits % 32) - 1) != 0

def _cmpm(a: list[u32], b: list[u32]) -> int:
    if len(a) != len(b): return 1 if len(a) > len(b) else -1
    for i in range(len(a) - 1, -1, -1):
        if a[i] != b[i]: return 1 if a[i] > b[i] else -1
    return 0

def _addm(a: list[u32], b: list[u32]) -> list[u32]:
    r: list[u32] = [0] * (max(len(a), len(b)) + 1)
    cyn_add(r, a, b)
    return _trim(r)

# r += x << 32k in place; the result must fit
def _add_at(r: list[u32], x: list[u32], k: int):
    c: u64 = 0
    if k == 0:
        for i in range(len(x)):
            t = u64(r[i]) + u64(x[i]) + c
            r[i] = u32(t & 0xFFFFFFFF)
            c = t >> 32
        k = len(x)
    else:
        for v in x:
            t = u64(r[k]) + u64(v) + c
            r[k] = u32(t & 0xFFFFFFFF)
            c = t >> 32
            k += 1
    while c != 0:
        t = u64(r[k]) + c
        r[k] = u32(t & 0xFFFFFFFF)
        c = t >> 32
        k += 1

# a - b for a >= b
def _subm(a: list[u32], b: list[u32]) -> list[u32]:
    r: list[u32] = [0] * len(a)
    cyn_sub(r, a, b)
    return _trim(r)

def _shlm(a: list[u32], n: int) -> list[u32]:
    if not a: return a
    k = n // 32
    s = n % 32
    r: list[u32] = [0] * (len(a) + k + 1)
    c: u64 = 0
    j = k
    for x in a:
        t = u64(x) << s | c
        r[j] = u32(t & 0xFFFFFFFF)
        c = t >> 32
        j += 1
    r[j] = u32(c)
    return _trim(r)
def _shrm(a: list[u32], n: int) -> list[u32]:
    k = n // 32
    s = n % 32
    if k >= len(a): return []
    r = a[k:]
    if s == 0: return r
    for i in range(len(r) - 1): r[i] = u32((u64(r[i + 1]) << 32 | u64(r[i])) >> s & 0xFFFFFFFF)
    r[-1] = r[-1] >> s
    return _trim(r)

# Quotient and remainder by one limb
def _divrem1(a: list[u32], d: u32) -> (list[u32], u32):
    q = a.copy()
    r: u64 = 0
    y = u64(d)
    for i in range(len(a) - 1, -1, -1):
        t = r << 32 | u64(a[i])
        q[i] = u32(t // y)
        r = t % y
    return (_trim(q), u32(r))

# ---------------------------------------------------------------- multiplication

def _mulm(a: list[u32], b: list[u32]) -> list[u32]:
    if len(a) > len(b): a, b = b, a
    n = len(a)
    m = len(b)
    if n == 0: return a
    # the transform needs a power of two of at least n + m limbs, so it pays off earlier just below one
    if n > _TRANSFORM:
        if 2 * n <= m:
            r: list[u32] = [0] * (n + m)
            for i in range(0, m, n): _add_at(r, _mulm(a, _trim(b[i:i + n])), i)
            return _trim(r)
        if n + m <= 1 << 23 and (n + m) * 5 > (1 << (n + m - 1).bit_length()) * 3: return _mul_ntt(a, b)
    r: list[u32] = [0] * (n + m)
    cyn_mul(r, a, b)
    return _trim(r)
_TRANSFORM = 9000       # limbs from which it is faster than Karatsuba
_BLOCKS = 240           # limbs from which dividing by blocks is faster than one digit after the other

# Convolution of the limbs by number-theoretic transforms modulo three primes (each k * 2**23 + 1 and below 2**30 with
# primitive root 3). A column sum is below 2**86, the product of the primes, so the Chinese remainder theorem restores it.
def _mul_ntt(a: list[u32], b: list[u32]) -> list[u32]:
    n = len(a) + len(b)
    size = 1
    while size < n: size *= 2
    r1 = _convolve(a, b, size, 998244353)
    r2 = _convolve(a, b, size, 167772161)
    r3 = _convolve(a, b, size, 469762049)
    # value = r1 + p1 * x2 + p1 * p2 * x3, with p1 * p2 = 38993920 * 2**32 + 1166016513
    out: list[u32] = [0] * n
    c: u64 = 0
    for i in range(n):
        x1 = u64(r1[i])
        x2 = (u64(r2[i]) +% 1006632966 -% x1) *% 47450712 % 167772161
        t = x1 +% x2 *% 998244353
        x3 = (u64(r3[i]) +% 469762049 -% t % 469762049) *% 115990628 % 469762049
        t = t +% x3 *% 1166016513 +% c
        out[i] = u32(t & 0xFFFFFFFF)
        c = (t >> 32) +% x3 *% 38993920
    return _trim(out)

# Cyclic convolution modulo p. Products w * x % p use a precomputed v = w * 2**32 // p: with q = v * x >> 32,
# w * x - q * p lies in [0, 2p). Values stay below 4p in between and are reduced at the end.
def _convolve(a: list[u32], b: list[u32], size: int, p: u64) -> list[u32]:
    w: list[u32] = [1] * (size // 2)
    v: list[u32] = [0] * (size // 2)
    v[0] = u32(0x100000000 // p)
    m = 1
    while m < size // 2:
        z = _powp(3, (p - 1) // u64(4 * m), p)
        for j in range(m): w[m + j] = u32(u64(w[j]) *% z % p)
        for j in range(m, 2 * m): v[j] = u32((u64(w[j]) << 32) // p)
        m *= 2
    x = _reduced(a, size, p, v[0])
    _forward(x, w, v, p)
    if a is b:
        for i in range(size): x[i] = u32(u64(x[i]) *% u64(x[i]) % p)
    else:
        y = _reduced(b, size, p, v[0])
        _forward(y, w, v, p)
        for i in range(size): x[i] = u32(u64(x[i]) *% u64(y[i]) % p)
    _backward(x, w, v, p)
    z = _powp(u64(size), p - 2, p)
    zv = (z << 32) // p
    for i in range(size):
        t = u64(x[i])
        t = t *% z -% (t *% zv >> 32) *% p
        x[i] = u32((t if t < p else t -% p) & 0xFFFFFFFF)
    return x
def _powp(b: u64, e: u64, p: u64) -> u64:
    r: u64 = 1
    while e > 0:
        if e & 1 == 1: r = r *% b % p
        b = b *% b % p
        e >>= 1
    return r
def _reduced(a: list[u32], size: int, p: u64, one: u32) -> list[u32]:
    r: list[u32] = [0] * size
    for i in range(len(a)):
        x = u64(a[i])
        r[i] = u32((x -% (x *% u64(one) >> 32) *% p) & 0xFFFFFFFF)
    return r
def _forward(a: list[u32], w: list[u32], v: list[u32], p: u64):
    p2 = 2 * p
    t = len(a) // 2
    m = 1
    while t > 0:
        k = 0
        for i in range(m):
            wi = u64(w[i])
            vi = u64(v[i])
            for j in range(k, k + t):
                x = u64(a[j])
                y = u64(a[j + t])
                y = y *% wi -% (y *% vi >> 32) *% p
                x = min(x, x -% p2)              # x - p2 when x >= p2: the difference wraps around otherwise
                a[j] = u32((x +% y) & 0xFFFFFFFF)
                a[j + t] = u32((x +% p2 -% y) & 0xFFFFFFFF)
            k += 2 * t
        t //= 2
        m *= 2
# Undoes _forward up to the factor len(a). The inverse of w[i] is -w[i'], where i' mirrors i within [2**k, 2**(k + 1)).
def _backward(a: list[u32], w: list[u32], v: list[u32], p: u64):
    p2 = 2 * p
    # pointwise products are below p
    t = 1
    m = len(a) // 2
    while m > 0:
        k = 0
        for i in range(m):
            mirror = (3 << i.bit_length() - 1) - 1 - i if i else 0
            wi = u64(w[mirror])
            vi = u64(v[mirror])
            for j in range(k, k + t):
                x = u64(a[j])
                y = u64(a[j + t])
                s = x +% y
                a[j] = u32(min(s, s -% p2) & 0xFFFFFFFF)
                d = y +% p2 -% x if i else x +% p2 -% y
                a[j + t] = u32((d *% wi -% (d *% vi >> 32) *% p) & 0xFFFFFFFF)
            k += 2 * t
        t *= 2
        m //= 2

def _powm(a: list[u32], e: int) -> list[u32]:
    if e == 0: return [1]
    # powers of two in the base become a shift
    z = 0
    while a[z // 32] >> z % 32 & 1 == 0: z += 1
    b = _shrm(a, z)
    r: list[u32] = [1]
    if len(b) > 1 or b[0] != 1:
        r = b
        for i in range(e.bit_length() - 2, -1, -1):
            r = _mulm(r, r)
            if e >> i & 1: r = _mulm(r, b)
    return _shlm(r, z * e) if z else r

# ---------------------------------------------------------------- division

def _divmodm(a: list[u32], b: list[u32]) -> (list[u32], list[u32]):
    none: list[u32] = []
    if _cmpm(a, b) < 0: return (none, a)
    # zero limbs at the low end of the divisor, as in powers of ten, take no part
    z = 0
    while b[z] == 0: z += 1
    if z > 0:
        q, r = _divmodm(a[z:], b[z:])
        return (q, _join(r, _low(a, z), z))
    if len(b) == 1:
        q, r = _divrem1(a, b[0])
        return (q, [r] if r else none)
    if len(b) < _BLOCKS or len(a) - len(b) < _BLOCKS: return _div_base(a, b)
    s = 32 - int(b[-1]).bit_length()
    # Burnikel-Ziegler: pad the divisor to t * 2**k limbs, then divide block by block
    t = len(b)
    k = 0
    while t >= _BLOCKS:
        t = (t + 1) // 2
        k += 1
    n = t << k
    s += 32 * (n - len(b))
    x = _shlm(a, s)
    y = _shlm(b, s)
    q: list[u32] = [0] * (len(x) + n)
    r = none
    for i in range((len(x) - 1) // n, -1, -1):
        qi, r = _div2n1n(_join(r, _trim(x[i * n:i * n + n]), n), y, n)
        _add_at(q, qi, i * n)
    return (_trim(q), _shrm(r, s))

# a / b where b has n limbs with the top bit set and a < b * 2**(32n)
def _div2n1n(a: list[u32], b: list[u32], n: int) -> (list[u32], list[u32]):
    if n < _BLOCKS or n % 2 == 1 or len(a) < n: return _div_base(a, b)
    h = n // 2
    q1, r1 = _div3n2n(a[h:], b, h)
    q0, r0 = _div3n2n(_join(r1, _low(a, h), h), b, h)
    return (_join(q1, q0, h), r0)
def _div3n2n(a: list[u32], b: list[u32], h: int) -> (list[u32], list[u32]):
    b1 = b[h:]
    b0 = _low(b, h)
    top = a[h:]
    q: list[u32] = []
    r: list[u32] = []
    if _cmpm(a[2 * h:], b1) < 0: q, r = _div2n1n(top, b1, h)
    else:
        q = [0xFFFFFFFF] * h
        r = _addm(_subm(top, _join(b1, [], h)), b1)
    d = _mulm(q, b0)
    r = _join(r, _low(a, h), h)
    while _cmpm(r, d) < 0:
        q = _subm(q, [1])
        r = _addm(r, b)
    return (q, _subm(r, d))

# One digit of the quotient after the other
def _div_base(a: list[u32], v: list[u32]) -> (list[u32], list[u32]):
    if len(a) < len(v): return ([], a)
    q: list[u32] = [0] * (len(a) - len(v) + 2)
    r: list[u32] = [0] * len(v)
    cyn_divmod(q, r, a, v)
    return (_trim(q), _trim(r))

def _gcdm(a: list[u32], b: list[u32]) -> list[u32]:
    if _cmpm(a, b) < 0: a, b = b, a
    # Lehmer: run Euclid's algorithm on the leading 60 bits and apply the combined steps to the whole numbers
    while len(a) > 2 and b:
        s = _bits(a) - 60
        x = int(_window(a, s))
        y = int(_window(b, s))
        p0, p1, q0, q1 = 1, 0, 0, 1
        steps = 0
        while y != q0:
            q = (x + p0 - 1) // (y - q0)
            s1 = p1 + q * q1
            t = x - q * y
            if s1 > t: break
            x, y = y, t
            t = p0 + q * q0
            p0, p1, q0, q1 = q1, q0, s1, t
            steps += 1
        if steps == 0:
            a, b = b, _divmodm(a, b)[1]
            continue
        n = len(a)
        bb = _padded(b, n)
        if steps % 2 == 1: a, b = _combine(bb, a, p0, p1), _combine(a, bb, q1, q0)
        else: a, b = _combine(a, bb, p0, p1), _combine(bb, a, q1, q0)
    if not b: return a
    x = _low64(a)
    y = _low64(b)
    while y != 0: x, y = y, x % y
    return _trim([u32(x & 0xFFFFFFFF), u32(x >> 32)])
# x * a - y * b for a result that is not negative
def _combine(a: list[u32], b: list[u32], x: int, y: int) -> list[u32]:
    r: list[u32] = [0] * len(a)
    c = 0
    for i in range(len(a)):
        t = x *% int(a[i]) -% y *% int(b[i]) +% c
        r[i] = u32(t & 0xFFFFFFFF)
        c = t >> 32
    return _trim(r)

# x such that a * x % m == 1
def _inverse(a: BigInt, m: BigInt) -> BigInt:
    n = abs(m)
    r0, r1 = n, a % n
    t0, t1 = BigInt(0), BigInt(1)
    while r1._v != 0:
        q, r = divmod(r0, r1)
        r0, r1 = r1, r
        t0, t1 = t1, t0 - q * t1
    if _cmp(r0, BigInt(1)) != 0: raise ValueError("base is not invertible for the given modulus")
    return t0 % n

# ---------------------------------------------------------------- modular power

def _powmod(b: list[u32], e: list[u32], m: list[u32]) -> list[u32]:
    if len(m) == 1 and m[0] == 1: return []
    if not e: return [1]
    if not b: return b
    if len(m) <= 1:
        d = u64(m[0])
        x = u64(b[0])
        r: u64 = 1
        for i in range(_bits(e)):
            if _bit(e, i): r = r *% x % d
            x = x *% x % d
        return [u32(r)] if r != 0 else []
    if m[0] & 1 == 1: return _powmod_odd(b, e, m)
    r2: list[u32] = [1]
    for i in range(_bits(e) - 1, -1, -1):
        r2 = _divmodm(_mulm(r2, r2), m)[1]
        if _bit(e, i): r2 = _divmodm(_mulm(r2, b), m)[1]
    return r2
def _bit(e: list[u32], i: int) -> bool: return i // 32 < len(e) and e[i // 32] >> i % 32 & 1 == 1

# Montgomery multiplication with a window of 1, 4 or 5 exponent bits
def _powmod_odd(b: list[u32], e: list[u32], m: list[u32]) -> list[u32]:
    n = len(m)
    inv: u32 = 1                 # -1 / m[0] modulo 2**32
    for _ in range(5): inv = inv *% (2 -% m[0] *% inv)
    inv = 0 -% inv
    mm = _padded(m, n + 1)
    one = _padded(_divmodm(_shlm([1], 32 * n), m)[1], n + 1)
    x = _padded(_divmodm(_shlm(b, 32 * n), m)[1], n + 1)
    acc: list[u64] = [0] * (n + 1)
    bits = _bits(e)
    w = 1 if bits < 24 else 4 if bits < 300 else 5
    table = [one, x]
    for i in range(2, 1 << w): table.append(_mont(table[i - 1], x, mm, inv, acc))
    r = one
    for k in range((bits - 1) // w, -1, -1):
        if k < (bits - 1) // w:
            for _ in range(w): r = _mont(r, r, mm, inv, acc)
        d = 0
        for i in range(w - 1, -1, -1): d = 2 * d + (1 if _bit(e, k * w + i) else 0)
        if d: r = _mont(r, table[d], mm, inv, acc)
    return _trim(_mont(r, _padded([1], n + 1), mm, inv, acc))

# a * b / 2**(32n) modulo m; operands and result have n limbs and a zero above them
def _mont(a: list[u32], b: list[u32], m: list[u32], inv: u32, acc: list[u64]) -> list[u32]:
    n = len(m) - 1
    for i in range(n + 1): acc[i] = 0
    b0 = u64(b[0])
    m0 = u64(m[0])
    for i in range(n):
        x = a[i]
        t = acc[0] +% (u64(x) *% b0 & 0xFFFFFFFF)
        q = u32(t & 0xFFFFFFFF) *% inv
        t = t +% (u64(q) *% m0 & 0xFFFFFFFF)
        _row_mont(acc, b, m, x, q, n)
        acc[0] = acc[0] +% (t >> 32)
    r: list[u32] = [0] * (n + 1)
    c: u64 = 0
    for i in range(n + 1):
        t = acc[i] +% c
        r[i] = u32(t & 0xFFFFFFFF)
        c = t >> 32
    # one conditional subtraction
    i = n
    while i > 0 and r[i] == m[i]: i -= 1
    if r[i] >= m[i]:
        c = 0
        for i in range(n + 1):
            t = u64(r[i]) -% u64(m[i]) -% c
            r[i] = u32(t & 0xFFFFFFFF)
            c = t >> 63
    return r
@noinline
def _row_mont(acc: list[u64], b: list[u32], m: list[u32], x: u32, q: u32, n: int):
    for j in range(n):
        acc[j] = (acc[j + 1] +% (u64(x) *% u64(b[j + 1]) & 0xFFFFFFFF) +% (u64(x) *% u64(b[j]) >> 32)
            +% (u64(q) *% u64(m[j + 1]) & 0xFFFFFFFF) +% (u64(q) *% u64(m[j]) >> 32))

# ---------------------------------------------------------------- text

# Largest power of the base below 2**32, and its number of digits
def _chunk(base: int) -> (int, int):
    p = base
    k = 1
    while p * base < 1 << 32:
        p *= base
        k += 1
    return (p, k)
def _log2(base: int) -> int: return base.bit_length() - 1 if base & (base - 1) == 0 else 0

def _digits(m: list[u32], base: int) -> list[u8]:
    if not m: return b"0"
    z = _log2(base)
    buf: list[u8] = []
    if z:
        n = (_bits(m) + z - 1) // z
        buf = [0] * n
        for i in range(n):
            p = i * z
            v = int(m[p // 32]) >> p % 32
            if p % 32 + z > 32 and p // 32 + 1 < len(m): v |= int(m[p // 32 + 1]) << 32 - p % 32
            buf[n - 1 - i] = _digit(v & (base - 1))
        return buf
    p, k = _chunk(base)
    # powers[i] = base ** (width << i); split by them until a piece is small
    width = 40 * k
    powers: list[list[u32]] = []
    n = _bits(m) // (base.bit_length() - 1) + k
    if len(m) > 60:
        powers.append(_powm([u32(p)], 40))
        while 2 * len(powers[-1]) - 1 <= len(m): powers.append(_mulm(powers[-1], powers[-1]))
        n = width << len(powers)
    buf = [48] * n
    _split(m, base, p, k, powers, len(powers), buf, n, width)
    i = 0
    while buf[i] == 48: i += 1
    return buf[i:]
def _digit(d: int) -> u8: return u8(d + 48 if d < 10 else d + 87)

# Writes m into the digits that end at buf[end - 1]; unused leading ones stay "0"
def _split(m: list[u32], base: int, p: int, k: int, powers: list[list[u32]], level: int, buf: list[u8], end: int, width: int):
    if not m: return
    if level > 0 and len(m) > 120:
        q, r = _divmodm(m, powers[level - 1])
        _split(r, base, p, k, powers, level - 1, buf, end, width)
        _split(q, base, p, k, powers, level - 1, buf, end - (width << level - 1), width)
        return
    if base == 10:
        cyn_digits(m, buf, end)
        return
    for x in _to_chunks(m, u64(p)):
        v = int(x)
        stop = max(end - k, 0)
        for i in range(end - 1, stop - 1, -1):
            buf[i] = _digit(v % base)
            v //= base
        end -= k
# Converts to base p, least significant first
def _to_chunks(m: list[u32], p: u64) -> list[u32]:
    out: list[u32] = []
    for i in range(len(m) - 1, -1, -1):
        c = u64(m[i])
        for j in range(len(out)):
            t = u64(out[j]) << 32 | c
            c = t // p
            out[j] = u32(t % p)
        while c != 0:
            out.append(u32(c % p))
            c = c // p
    return out

def _parse(s: str, base: int) -> BigInt:
    if base != 0 and (base < 2 or base > 36): raise ValueError("int() base must be >= 2 and <= 36, or 0")
    shown = base
    t = s.strip()
    neg = t.startswith("-")
    if neg or t.startswith("+"): t = t[1:]
    prefix = t[:2].lower()
    b = 16 if prefix == "0x" else 2 if prefix == "0b" else 8 if prefix == "0o" else 0
    if b != 0 and (base == b or base == 0):
        t = t[2:].removeprefix("_")
        base = b
    elif base == 0:
        base = 10
        if t.startswith("0") and t.strip("0_") != "": t = ""       # Python rejects 0123
    # digit values without the underscores, which may only stand between digits
    d: list[u8] = []
    ok = len(t) > 0
    last = 95
    for c in t.encode():
        if c == 95:
            if last == 95: ok = False
        else:
            v = int(c) - 48 if c < 58 else int(c | 32) - 87
            if c < 48 or (c >= 58 and v < 10) or v >= base: ok = False
            else: d.append(u8(v))
        last = int(c)
    if not ok or last == 95: raise ValueError(f"invalid literal for int() with base {shown}: {s!r}")
    z = _log2(base)
    if z:
        n = len(d)
        m: list[u32] = [0] * (n * z // 32 + 1)
        for i in range(n):
            x = u64(d[n - 1 - i]) << i * z % 32
            m[i * z // 32] |= u32(x & 0xFFFFFFFF)
            if x >> 32 != 0: m[i * z // 32 + 1] |= u32(x >> 32)
        return _make(neg, m)
    if base == 10:
        tens: list[list[u32]] = []          # 10 ** (1000 << i)
        while len(d) > 1000 << len(tens): tens.append(_mulm(tens[-1], tens[-1]) if tens else _powm([10], 1000))
        return _make(neg, _from_decimal(d, 0, len(d), tens, len(tens)))
    p, k = _chunk(base)
    # chunks of k digits, least significant first
    chunks: list[u32] = []
    for end in range(len(d), 0, -k):
        v = 0
        for i in range(max(end - k, 0), end): v = v * base + int(d[i])
        chunks.append(u32(v))
    powers: list[list[u32]] = []
    while len(chunks) > 64 << len(powers): powers.append(_mulm(powers[-1], powers[-1]) if powers else _powm([u32(p)], 64))
    return _make(neg, _from_chunks(chunks, 0, len(chunks), u32(p), powers, len(powers)))
def _from_decimal(d: list[u8], a: int, b: int, tens: list[list[u32]], level: int) -> list[u32]:
    if level == 0:
        r: list[u32] = [0] * ((b - a) // 9 + 2)
        n = cyn_read(r, d, a, b)
        del r[n:]
        return r
    low = 1000 << level - 1
    if b - a <= low: return _from_decimal(d, a, b, tens, level - 1)
    return _addm(_mulm(_from_decimal(d, a, b - low, tens, level - 1), tens[level - 1]), _from_decimal(d, b - low, b, tens, level - 1))
def _from_chunks(c: list[u32], lo: int, hi: int, p: u32, powers: list[list[u32]], level: int) -> list[u32]:
    if level > 0:
        half = 64 << level - 1
        if hi - lo <= half: return _from_chunks(c, lo, hi, p, powers, level - 1)
        top = _from_chunks(c, lo + half, hi, p, powers, level - 1)
        return _addm(_mulm(top, powers[level - 1]), _from_chunks(c, lo, lo + half, p, powers, level - 1))
    m: list[u32] = []
    for i in range(hi - 1, lo - 1, -1):
        # m = m * p + c[i], in place
        k = u64(c[i])
        for j in range(len(m)):
            t = u64(m[j]) *% u64(p) +% k
            m[j] = u32(t & 0xFFFFFFFF)
            k = t >> 32
        if k != 0: m.append(u32(k))
    return m
