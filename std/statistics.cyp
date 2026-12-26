# Averages, spread, regression and the normal distribution.
#
#   import statistics as st
#   print(st.mean([1, 2, 4]), st.median([5, 1, 3]), st.stdev([1.5, 2.5, 4.0]))
#   print(st.NormalDist(100, 15).cdf(130))
#
# Data may be any iterable of ints or floats. Mean, variance and standard deviation are rounded once, at the end, so they are the same
# numbers as Python's, which computes them with fractions. Difference from Python: averages are always floats (mean([1, 3]) is 2.0);
# mode, median_low and median_high return an element of the data.


import _libm as _m
from math import fsum, frexp, ldexp, nextafter, inf, sumprod
import math as _math

class StatisticsError(ValueError): pass

def _floats(data) -> list[float]:
    if isinstance(data, list[float]): return data              # nobody changes it here
    else: return [float(x) for x in data]

# ---- sums without rounding: a number is kept as the sum of floats that do not overlap

# x + y and x * y as a float and what rounding left over (Knuth, Dekker). Products only between 1e-140 and 1e150.
@inline
def _plus(x: float, y: float) -> (float, float):
    s = x + y
    t = s - x
    return s, (x - (s - t)) + (y - t)
@inline
def _times(x: float, y: float) -> (float, float):
    p = x * y
    t, u = 134217729.0 * x, 134217729.0 * y
    a, b = t - (t - x), u - (u - y)
    c, d = x - a, y - b
    return p, ((a * b - p) + a * d + c * b) + c * d
# (h + l) / k, or its square root, rounded once; h + l is off by `tol` at most. None: that could decide between two numbers.
def _rounded(h: float, l: float, k: float, tol: float, root: bool) -> float?:
    q = h / k
    p, e = _times(q, k)
    c = (((h - p) - e) + l) / k
    t = tol / k
    if root:
        s = _m.sqrt(q)
        p, e = _times(s, s)
        c = (((q - p) - e) + c) / (2.0 * s)
        t /= s
        q = s
    t += q * 4e-31 if q > 0.0 else q * -4e-31
    r = q + (c + t)
    return r if r == q + (c - t) else None

# Exact sums of any length, for the rare cases: `parts` grow in size (Shewchuk)
def _add(parts: list[float], x: float):
    k = 0
    for i in range(len(parts)):
        x, lo = _plus(x, parts[i])
        if lo != 0.0:
            parts[k] = lo
            k += 1
    del parts[k:]
    if x != 0.0: parts.append(x)
def _add_times(parts: list[float], x: float, y: float):
    p, e = _times(x, y)
    _add(parts, e)
    _add(parts, p)
# The sign of parts / k - (x + h), or of parts / k - (x + h) ** 2
def _side(parts: list[float], k: float, x: float, h: float, root: bool) -> int:
    m: list[float] = [x]
    if root:
        m.clear()
        _add_times(m, h, h)
        _add_times(m, 2.0 * x, h)
        _add_times(m, x, x)
    else: _add(m, h)
    r = parts[:]
    for y in m: _add_times(r, -k, y)
    return 0 if not r else 1 if r[-1] > 0.0 else -1
# parts / k, or its square root, rounded once: compares with the middle between two floats
def _round(parts: list[float], k: float, root: bool) -> float:
    if not parts: return 0.0
    l = 0.0
    for i in range(len(parts) - 1): l += parts[i]
    h, l = _plus(parts[-1], l)
    q = h / k
    p, e = _times(q, k)
    c = (((h - p) - e) + l) / k
    if root:
        s = _m.sqrt(q)
        p, e = _times(s, s)
        c = (((q - p) - e) + c) / (2.0 * s)
        q = s
    x = q + c                                                  # right, or next to it
    up, down = nextafter(x, inf), nextafter(x, -inf)
    a, b = _side(parts, k, x, (up - x) * 0.5, root), _side(parts, k, x, (down - x) * 0.5, root)
    odd = int(frexp(x)[0] * 9007199254740992.0) & 1 == 1       # exactly in the middle: the even one
    return up if a > 0 or a == 0 and odd else down if b < 0 or b == 0 and odd else x

# The power of two that brings the largest number near 1, when squares could become too large or too small for `_times`
def _scale(xs: list[float]) -> float:
    m = 0.0
    for x in xs: m = max(m, abs(x))
    return 1.0 if m == 0.0 or 1e-120 < m < 1e140 else ldexp(1.0, -frexp(m)[1])
def _finite(xs: list[float]) -> bool:
    for x in xs:
        if x - x != 0.0: return False
    return True

# The sum of the numbers, divided by k and rounded once
def _average(xs: list[float], k: int, root: bool) -> float:
    s = e = a = 0.0
    for x in xs:
        s, d = _plus(s, x)
        e += d
        a += abs(d)
    n = float(k)
    if 1e-120 < abs(s) < 1e140:
        r = _rounded(s, e, n, a * len(xs) * 2.3e-16, root)
        if r is not None: return r
    if s == 0.0 and a == 0.0: return 0.0
    if not _finite(xs):
        r1 = fsum(xs) / n
        return _m.sqrt(r1) if root else r1
    z = _scale(xs)
    parts: list[float] = []
    for x in xs: _add(parts, x * z)
    if not root: return _round(parts, n, False) / z
    if frexp(z)[1] & 1 == 0: z *= 0.5                          # an even power of two has a root
    parts.clear()
    for x in xs: _add(parts, x * z)
    return _round(parts, n, True) / _m.sqrt(z)

# n * (the sum of the squares) - (the sum) ** 2 for whole numbers and multiples of 1/2, 1/4 ...: with a power of two in front, sums of floats are
# exact as long as that of the squares stays below 2 ** 53. 0, 0.0: it does not work for these numbers.
def _whole(xs: list[float]) -> (int, float):
    n = len(xs)
    first = abs(xs[0]) + abs(xs[n >> 1])
    if first == 0.0: first = 1.0
    if not 1e-30 < first < 1e15: return 0, 0.0
    z = ldexp(1.0, 18 - frexp(first)[1])
    s = q = 0.0
    for x in xs:
        t = x * z
        if (t + 6755399441055744.0) - 6755399441055744.0 != t: return 0, 0.0
        s += t
        q += t * t
    if not q < 9007199254740992.0 or q * n > 9e18: return 0, 0.0
    return n * int(q) - int(s) * int(s), z

# The sum of the squared deviations from the mean, divided by k and rounded once
def _spread(xs: list[float], k: int, root: bool) -> float:
    n = len(xs)
    w, z = _whole(xs)
    if z != 0.0:
        if w == 0: return 0.0
        h = float(w)
        r = _rounded(h, float(w - int(h)), float(n * k), 0.0, root)
        if r is not None: return r / z if root else r / z / z
    m = float(n)
    c = 0.0
    for x in xs: c += x
    if c - c != 0.0:                                           # an infinite value or nan decides alone; finite ones may only be too large for this sum
        special = 0.0
        for x in xs:
            if x - x != 0.0: special += x
        if special != 0.0: return special - special if root else special   # nan: so has CPython in NormalDist.from_samples
    c /= m                                                     # near the mean; the exact one follows from the deviations
    q = qe = s = se = 0.0
    for x in xs:
        d, e = _plus(x, -c)
        p, pe = _times(d, d)
        q, lo = _plus(q, p)
        qe += (lo + pe) + 2.0 * d * e
        s, lo = _plus(s, d)
        se += lo + e
    if 1e-230 < q < 1e280 and abs(c) < 1e140:
        # q - s * s / n
        s, se = _plus(s, se)
        p, pe = _times(s, s)
        a = p / m
        u, ue = _times(a, m)
        h, l = _plus(q, -a)
        h, l = _plus(h, l + (qe - (((p - u) - ue) + pe + 2.0 * s * se) / m))
        if h > 0.0:
            # each term is off by 2 ** -106 of the sum at most, and so is each addition of a term
            r = _rounded(h, l, float(k), (q + a) * (m + 4.0) * (m + 4.0) * 5e-32, root)
            if r is not None: return r
    if not _finite(xs):
        r1 = _squares(xs, None) / k
        return _m.sqrt(r1) if root else r1
    return _exact_spread(xs, k, root)
def _exact_spread(xs: list[float], k: int, root: bool) -> float:
    m, z = float(len(xs)), _scale(xs)
    c = fsum([x * z for x in xs]) / m
    q: list[float] = []
    s: list[float] = []
    for x in xs:
        d, e = _plus(x * z, -c)
        _add(s, e)
        _add(s, d)
        if abs(d) > 1e-140:
            _add_times(q, e, e)
            _add_times(q, 2.0 * d, e)
            _add_times(q, d, d)
    r: list[float] = []
    for x in q: _add_times(r, m, x)
    for x in s:
        for y in s: _add_times(r, -x, y)
    if root: return _round(r, m * k, True) / z
    return _round(r, m * k, False) / z / z

def _mean(xs: list[float], what: str) -> float:
    if not xs: raise StatisticsError(f"{what} requires at least one data point")
    return fsum(xs) / len(xs)
def mean(data) -> float:
    xs = _floats(data)
    if not xs: raise StatisticsError("mean requires at least one data point")
    return _average(xs, len(xs), False)
struct _Missing: pass
def fmean(data, weights=_Missing()) -> float:
    xs = _floats(data)
    if isinstance(weights, _Missing): return _mean(xs, "fmean")
    else:
        ws = _floats(weights)
        if len(ws) != len(xs): raise StatisticsError("data and weights must be the same length")
        total = fsum(ws)
        if total == 0.0: raise StatisticsError("sum of weights must be non-zero")
        return sumprod(xs, ws) / total
def geometric_mean(data) -> float:
    xs = _floats(data)
    if not xs or not all(x > 0.0 for x in xs): raise StatisticsError("geometric mean requires a non-empty dataset containing positive numbers")
    return _m.exp(fsum([_m.log(x) for x in xs]) / len(xs))
# a / b rounded once, for two exact sums; both are positive
def _quotient(a: list[float], b: list[float]) -> float:
    l = m = 0.0
    for i in range(len(a) - 1): l += a[i]
    for i in range(len(b) - 1): m += b[i]
    x = (a[-1] + l) / (b[-1] + m)                              # right, or a step or two from it
    # the sign of a / b - (x + h), where x + h lies in the middle between two floats
    def side(x: float, h: float) -> int:
        r = a[:]
        for y in b:
            _add_times(r, -y, x)
            _add_times(r, -y, h)
        return 0 if not r else 1 if r[-1] > 0.0 else -1
    while True:
        up, down = nextafter(x, inf), nextafter(x, -inf)
        over, under = side(x, (up - x) * 0.5), side(x, (down - x) * 0.5)
        odd = int(frexp(x)[0] * 9007199254740992.0) & 1 == 1   # exactly in the middle: the even one
        if over > 0 or over == 0 and odd: x = up
        elif under < 0 or under == 0 and odd: x = down
        else: return x
def harmonic_mean(data, weights=_Missing()) -> float:
    xs = _floats(data)
    if not xs: raise StatisticsError("harmonic_mean requires at least one data point")
    given = not isinstance(weights, _Missing)
    if len(xs) == 1 and not given:
        if xs[0] < 0.0: raise StatisticsError("harmonic mean does not support negative values")
        return xs[0]
    ws = [1.0] * len(xs) if isinstance(weights, _Missing) else _floats(weights)
    if len(ws) != len(xs): raise StatisticsError("Number of weights does not match data size")
    if any(x < 0.0 for x in ws) or any(x < 0.0 for x in xs): raise StatisticsError("harmonic mean does not support negative values")
    if any(x == 0.0 and w != 0.0 for x, w in zip(xs, ws)): return 0.0
    parts = [w / x if w != 0.0 else 0.0 for x, w in zip(xs, ws)]
    if not _finite(parts) or not _finite(ws): return sum(ws) / sum(parts)
    if max(parts) == 0.0: raise StatisticsError("Weighted sum must be positive")
    z, y = _scale(parts), _scale(ws)
    a: list[float] = []
    b: list[float] = []
    for w in ws: _add(a, w * y)
    for p in parts: _add(b, p * z)
    return _quotient(a, b) / y * z

def _sorted(data):
    xs = sorted(data)
    if not xs: raise StatisticsError("no median for empty data")
    return xs
def median(data) -> float:
    xs = _sorted(data)
    n = len(xs)
    if n % 2 == 1: return float(xs[n // 2])
    return (float(xs[n // 2 - 1]) + float(xs[n // 2])) / 2.0
def median_low(data):
    xs = _sorted(data)
    return xs[(len(xs) - 1) // 2]
def median_high(data):
    xs = _sorted(data)
    return xs[len(xs) // 2]
# Median of data grouped into classes of the given width around the values
def median_grouped(data, interval: float = 1.0) -> float:
    xs = _floats(_sorted(data))
    x = xs[len(xs) // 2]
    below = sum(1 for y in xs if y < x)
    return x - interval / 2.0 + interval * (len(xs) / 2.0 - below) / xs.count(x)

# Most frequent element, the first one met among equals
def mode(data):
    m = multimode(data)
    if not m: raise StatisticsError("no mode for empty data")
    return m[0]
def multimode(data):
    counts = {}
    for x in data: counts[x] = counts.get(x, 0) + 1
    top = max(counts.values()) if counts else 0
    return [x for x, n in counts.items() if n == top]

# Cut points that divide the data into n groups of equal probability
def quantiles(data, n: int = 4, method: str = "exclusive") -> list[float]:
    if n < 1: raise StatisticsError("n must be at least 1")
    xs = sorted(_floats(data))
    if len(xs) < 2: raise StatisticsError("must have at least two data points")
    out: list[float] = []
    if method == "inclusive":
        m = len(xs) - 1
        for i in range(1, n):
            j = i * m // n
            d = i * m % n
            out.append((xs[j] * (n - d) + xs[j + 1] * d) / n)
    elif method == "exclusive":
        m = len(xs) + 1
        for i in range(1, n):
            j = min(max(i * m // n, 1), len(xs) - 1)
            d = i * m - j * n
            out.append((xs[j - 1] * (n - d) + xs[j] * d) / n)
    else: raise ValueError(f"Unknown method: {method!r}")
    return out

# Sum of squared deviations from the centre, by default the mean
def _squares(xs: list[float], center: float?) -> float:
    if center is not None: return fsum([(x - center) * (x - center) for x in xs])
    c = fsum(xs) / len(xs)
    d = [x - c for x in xs]
    e = fsum(d)                # what rounding the mean left over
    return fsum([x * x for x in d]) - e * e / len(xs)
def variance(data, xbar: float? = None) -> float:
    xs = _floats(data)
    if len(xs) < 2: raise StatisticsError("variance requires at least two data points")
    return _spread(xs, len(xs) - 1, False) if xbar is None else _average([(x - xbar) * (x - xbar) for x in xs], len(xs) - 1, False)
def pvariance(data, mu: float? = None) -> float:
    xs = _floats(data)
    if not xs: raise StatisticsError("pvariance requires at least one data point")
    return _spread(xs, len(xs), False) if mu is None else _average([(x - mu) * (x - mu) for x in xs], len(xs), False)
def stdev(data, xbar: float? = None) -> float:
    xs = _floats(data)
    if len(xs) < 2: raise StatisticsError("stdev requires at least two data points")
    return _spread(xs, len(xs) - 1, True) if xbar is None else _average([(x - xbar) * (x - xbar) for x in xs], len(xs) - 1, True)
def pstdev(data, mu: float? = None) -> float:
    xs = _floats(data)
    if not xs: raise StatisticsError("pstdev requires at least one data point")
    return _spread(xs, len(xs), True) if mu is None else _average([(x - mu) * (x - mu) for x in xs], len(xs), True)

# Sum of products of deviations from the means
def _products(xs: list[float], ys: list[float], what: str) -> float:
    if len(xs) != len(ys): raise StatisticsError(f"{what} requires that both inputs have same number of data points")
    if len(xs) < 2: raise StatisticsError(f"{what} requires at least two data points")
    return sumprod(_centred(xs), _centred(ys))
def _centred(xs: list[float]) -> list[float]:
    c = fsum(xs) / len(xs)
    return [x - c for x in xs]
def covariance(x, y) -> float:
    xs = _floats(x)
    return _products(xs, _floats(y), "covariance") / (len(xs) - 1)
# Pearson's correlation, or Spearman's with method="ranked"
def correlation(x, y, method: str = "linear") -> float:
    if method != "linear" and method != "ranked": raise ValueError(f"Unknown method: {method!r}")
    xs = _floats(x)
    ys = _floats(y)
    if method == "ranked":
        xs = _ranks(xs)
        ys = _ranks(ys)
    s = _products(xs, ys, "correlation")
    dx, dy = _centred(xs), _centred(ys)
    d = _m.sqrt(sumprod(dx, dx) * sumprod(dy, dy))
    if d == 0.0: raise StatisticsError("at least one of the inputs is constant")
    return s / d
# Average rank of each element
def _ranks(xs: list[float]) -> list[float]:
    ids = sorted(range(len(xs)), key=lambda i: xs[i])
    out = [0.0] * len(xs)
    i = 0
    while i < len(ids):
        j = i
        while j + 1 < len(ids) and xs[ids[j + 1]] == xs[ids[i]]: j += 1
        for k in range(i, j + 1): out[ids[k]] = (i + j) / 2.0
        i = j + 1
    return out

struct LinearRegression:
    slope: float
    intercept: float
# Least squares fit y = slope * x + intercept, or through the origin with proportional=True
def linear_regression(x, y, proportional: bool = False) -> LinearRegression:
    xs = _floats(x)
    ys = _floats(y)
    sxy = _products(xs, ys, "linear regression")
    if proportional:
        sxx = sumprod(xs, xs)
        if sxx == 0.0: raise StatisticsError("x is constant")
        return LinearRegression(sumprod(xs, ys) / sxx, 0.0)
    dx = _centred(xs)
    sxx = sumprod(dx, dx)
    if sxx == 0.0: raise StatisticsError("x is constant")
    slope = sxy / sxx
    return LinearRegression(slope, fsum(ys) / len(ys) - slope * (fsum(xs) / len(xs)))

struct NormalDist:
    mean: float
    stdev: float
    def __init__(self, mu: float = 0.0, sigma: float = 1.0):
        if sigma < 0.0: raise StatisticsError("sigma must be non-negative")
        self.mean = mu
        self.stdev = sigma
    def __repr__(self) -> str: return f"NormalDist(mu={self.mean!r}, sigma={self.stdev!r})"
    @staticmethod
    def from_samples(data) -> NormalDist:
        xs = _floats(data)
        return NormalDist(mean(xs), stdev(xs))
    @property
    def median(self) -> float: return self.mean
    @property
    def mode(self) -> float: return self.mean
    @property
    def variance(self) -> float: return self.stdev * self.stdev
    def _check(self):
        if self.stdev == 0.0: raise StatisticsError("not defined when sigma is zero")
    def pdf(self, x: float) -> float:
        self._check()
        z = x - self.mean
        return _m.exp(z * z / (-2.0 * self.variance)) / _m.sqrt(6.283185307179586 * self.variance)
    def cdf(self, x: float) -> float:
        self._check()
        return 0.5 * _m.erfc((self.mean - x) / (self.stdev * 1.4142135623730951))
    def inv_cdf(self, p: float) -> float:
        self._check()
        if not (p > 0.0 and p < 1.0): raise StatisticsError("p must be in the range 0.0 < p < 1.0")
        return self.mean + _probit(p) * self.stdev
    def quantiles(self, n: int = 4) -> list[float]: return [self.inv_cdf(i / n) for i in range(1, n)]
    def zscore(self, x: float) -> float:
        self._check()
        return (x - self.mean) / self.stdev
    # Shared area of two density curves, from 0 to 1
    def overlap(self, o: NormalDist) -> float:
        self._check()
        o._check()
        a = self if (self.stdev, self.mean) <= (o.stdev, o.mean) else o
        b = o if (self.stdev, self.mean) <= (o.stdev, o.mean) else self
        dv = b.variance - a.variance
        dm = abs(b.mean - a.mean)
        if dv == 0.0: return _m.erfc(dm / (2.0 * a.stdev * 1.4142135623730951))
        m = a.mean * b.variance - b.mean * a.variance
        r = a.stdev * b.stdev * _m.sqrt(dm * dm + dv * _m.log(b.variance / a.variance))
        x1 = (m + r) / dv
        x2 = (m - r) / dv
        return 1.0 - (abs(b.cdf(x1) - a.cdf(x1)) + abs(b.cdf(x2) - a.cdf(x2)))
    # Sum and difference of independent variables; scaling and shifting by a number
    def __add__(self, o) -> NormalDist:
        if isinstance(o, NormalDist): return NormalDist(self.mean + o.mean, _math._length([self.stdev, o.stdev]))
        else: return NormalDist(self.mean + o, self.stdev)
    def __sub__(self, o) -> NormalDist:
        if isinstance(o, NormalDist): return NormalDist(self.mean - o.mean, _math._length([self.stdev, o.stdev]))
        else: return NormalDist(self.mean - o, self.stdev)
    def __mul__(self, k: float) -> NormalDist: return NormalDist(self.mean * k, self.stdev * abs(k))
    def __truediv__(self, k: float) -> NormalDist: return NormalDist(self.mean / k, self.stdev / abs(k))
    def __radd__(self, k: float) -> NormalDist: return self + k
    def __rsub__(self, k: float) -> NormalDist: return -self + k
    def __rmul__(self, k: float) -> NormalDist: return self * k
    def __neg__(self) -> NormalDist: return NormalDist(-self.mean, self.stdev)

# Inverse of the standard normal distribution function (Wichura's algorithm AS 241)
def _probit(p: float) -> float:
    q = p - 0.5
    if abs(q) <= 0.425:
        r = 0.180625 - q * q
        return _ratio(q, r, [2509.0809287301227, 33430.57558358813, 67265.7709270087, 45921.95393154987,
            13731.69376550946, 1971.5909503065513, 133.14166789178438, 3.3871328727963665],
            [5226.495278852854, 28729.085735721943, 39307.89580009271, 21213.794301586597,
                5394.196021424751, 687.1870074920579, 42.31333070160091, 1.0])
    r = _m.sqrt(-_m.log(p if q <= 0.0 else 1.0 - p))
    x = 0.0
    if r <= 5.0:
        x = _ratio(1.0, r - 1.6, [0.0007745450142783414, 0.022723844989269184, 0.2417807251774506, 1.2704582524523684,
            3.6478483247632045, 5.769497221460691, 4.630337846156546, 1.4234371107496835],
            [1.0507500716444169e-09, 0.0005475938084995345, 0.015198666563616457, 0.14810397642748008,
                0.6897673349851, 1.6763848301838038, 2.053191626637759, 1.0])
    else:
        x = _ratio(1.0, r - 5.0, [2.0103343992922881e-07, 2.7115555687434876e-05, 0.0012426609473880784, 0.026532189526576124,
            0.29656057182850487, 1.7848265399172913, 5.463784911164114, 6.657904643501103],
            [2.0442631033899397e-15, 1.421511758316446e-07, 1.8463183175100548e-05, 0.0007868691311456133,
                0.014875361290850615, 0.1369298809227358, 0.599832206555888, 1.0])
    return -x if q < 0.0 else x
def _ratio(q: float, r: float, a: list[float], b: list[float]) -> float:
    num = 0.0
    den = 0.0
    for c in a: num = num * r + c
    for c in b: den = den * r + c
    return num * q / den
