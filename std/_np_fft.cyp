# numpy.fft: Fourier transforms of any length along the last (or another) axis.
#
# Stockham's method with radix 4, 2, 3, 5 and any other prime up to 61; lengths with a larger prime factor go through a
# convolution (Bluestein). Real and imaginary parts are kept in separate lists, so that the loops vectorise.

from _np_core import *
from _np_kernel import *

extern "math.h" def __builtin_sqrt(x: float) -> float

struct Signal:
    re: list[float]
    im: list[float]

# Sine and cosine from 0 to 45 degrees without a branch: loops calculate several at once
@inline
def _sine(x: float) -> float:
    z = x * x
    return x + x * z * (-0.16666666666666632 + z * (0.00833333333332249 + z * (-0.0001984126982985795 + z * (2.7557313707070068e-06 + z * (-2.5050760253406863e-08 + z * 1.58969099521155e-10)))))
@inline
def _cosine(x: float) -> float:
    z = x * x
    h = 0.5 * z
    w = 1.0 - h
    return w + (((1.0 - w) - h) + z * z * (0.0416666666666666 + z * (-0.001388888888887411 + z * (2.480158728947673e-05 + z * (-2.7557314351390663e-07 + z * (2.087572321298175e-09 - z * 1.1359647557788195e-11))))))

# exp(-2 pi i k / n), exact to the last digits: the angle is first reduced to 0 .. 45 degrees
def _turn(k: int, n: int) -> (float, float):
    a = k % n * 8
    part = a // n                       # which eighth of the circle
    b = a - part * n                    # 0 <= b < n: the rest, in units of 1 / 8n
    if part % 2: b = n - b
    x = 0.7853981633974483 * (b / n)
    c, s = _cosine(x), _sine(x)
    if part == 0: return (c, -s)
    if part == 1: return (s, -c)
    if part == 2: return (-s, -c)
    if part == 3: return (-c, -s)
    if part == 4: return (-c, s)
    if part == 5: return (-s, c)
    if part == 6: return (s, c)
    return (c, s)

def _factors(n: int) -> list[int]:
    out: list[int] = []
    while n % 4 == 0:
        out.append(4)
        n //= 4
    for p in [2, 3, 5]:
        while n % p == 0:
            out.append(p)
            n //= p
    p = 7
    while p * p <= n:
        while n % p == 0:
            out.append(p)
            n //= p
        p += 2
    if n > 1: out.append(n)
    return out

struct Plan:
    n: int
    factors: list[int]
    c: list[float]          # _turn(k, n)
    s: list[float]
# _turn(k, n) for k up to n // 4, when 8 divides n: the second half of the quarter is the first one with both parts exchanged
def _first_quarter(c: list[float], s: list[float], n: int):
    e = n // 8
    size = float(n)
    for k in range(e + 1):
        x = 0.7853981633974483 * __quotient(float(k) * 8.0, size)
        c[k] = _cosine(x)
        s[k] = -_sine(x)
    for k in range(e):
        c[2 * e - k] = -s[k]
        s[2 * e - k] = -c[k]
def plan(n: int) -> Plan:
    c = [0.0] * n
    s = [0.0] * n
    # the other quarters follow from the first one
    part = n // 4 if n % 4 == 0 else n // 2 if n % 2 == 0 else n
    if n % 8 == 0: _first_quarter(c, s, n)
    else:
        for k in range(part): c[k], s[k] = _turn(k, n)
    for k in range(part, n):
        if n % 4 == 0:
            c[k] = s[k - part]
            s[k] = -c[k - part]
        else:
            c[k] = -c[k - part]
            s[k] = -s[k - part]
    return Plan(n, _factors(n), c, s)

# One pass: n numbers as m * r groups of l; group (i, j) is combined over j. Result in yr, yi.
def _pass2(p: Plan, l: int, m: int, xr: list[float], xi: list[float], yr: list[float], yi: list[float]):
    for i in range(m):
        c, s = p.c[i * l], p.s[i * l]
        a = i * l
        b = (i + m) * l
        o = 2 * i * l
        q = o + l
        for k in range(l):
            tr = xr[a + k] - xr[b + k]
            ti = xi[a + k] - xi[b + k]
            yr[o + k] = xr[a + k] + xr[b + k]
            yi[o + k] = xi[a + k] + xi[b + k]
            yr[q + k] = tr * c - ti * s
            yi[q + k] = tr * s + ti * c
def _pass4(p: Plan, l: int, m: int, xr: list[float], xi: list[float], yr: list[float], yi: list[float]):
    for i in range(m):
        c1, s1 = p.c[i * l], p.s[i * l]
        c2, s2 = p.c[2 * i * l], p.s[2 * i * l]
        c3, s3 = p.c[3 * i * l], p.s[3 * i * l]
        a = i * l
        b = a + m * l
        c = b + m * l
        d = c + m * l
        o = 4 * i * l
        # sums first, then the four outputs: few lists per loop, so that each one vectorises
        for k in range(l):
            pr = xr[a + k] + xr[c + k]
            qr = xr[b + k] + xr[d + k]
            pi = xi[a + k] + xi[c + k]
            qi = xi[b + k] + xi[d + k]
            yr[o + k] = pr + qr
            yi[o + k] = pi + qi
            tr = pr - qr
            ti = pi - qi
            yr[o + 2 * l + k] = tr * c2 - ti * s2
            yi[o + 2 * l + k] = tr * s2 + ti * c2
        for k in range(l):
            ur = xr[a + k] - xr[c + k]
            vr = xr[b + k] - xr[d + k]
            ui = xi[a + k] - xi[c + k]
            vi = xi[b + k] - xi[d + k]
            # u - i v and u + i v
            er = ur + vi
            ei = ui - vr
            fr = ur - vi
            fi = ui + vr
            yr[o + l + k] = er * c1 - ei * s1
            yi[o + l + k] = er * s1 + ei * c1
            yr[o + 3 * l + k] = fr * c3 - fi * s3
            yi[o + 3 * l + k] = fr * s3 + fi * c3
def _pass_any(p: Plan, r: int, l: int, m: int, xr: list[float], xi: list[float], yr: list[float], yi: list[float]):
    unit = p.n // r
    for i in range(m):
        for j in range(r):
            # output j: sum over t of x[t] * turn(t * j / r), then turned by i * j
            c0, s0 = p.c[i * j * l], p.s[i * j * l]
            o = (r * i + j) * l
            for k in range(l):
                yr[o + k] = 0.0
                yi[o + k] = 0.0
            for t in range(r):
                w = t * j % r * unit
                c = p.c[w] * c0 - p.s[w] * s0
                s = p.c[w] * s0 + p.s[w] * c0
                a = (i + t * m) * l
                for k in range(l):
                    yr[o + k] = yr[o + k] + (xr[a + k] * c - xi[a + k] * s)
                    yi[o + k] = yi[o + k] + (xr[a + k] * s + xi[a + k] * c)
# The transform of one signal; its lists are used up
def run(p: Plan, x: Signal) -> Signal:
    n = p.n
    y = Signal([0.0] * n, [0.0] * n)
    l = 1
    left = n
    for r in p.factors:
        m = left // r
        if r == 4: _pass4(p, l, m, x.re, x.im, y.re, y.im)
        elif r == 2: _pass2(p, l, m, x.re, x.im, y.re, y.im)
        else: _pass_any(p, r, l, m, x.re, x.im, y.re, y.im)
        x, y = y, x
        l *= r
        left = m
    return x

struct Transform:
    n: int
    p: Plan
    size: int               # Bluestein: length of the convolution, or 0
    chirp: Signal
    other: Signal
def _transform(n: int) -> Transform:
    f = _factors(n)
    if not f or max(f) <= 61: return Transform(n, plan(n), 0, Signal([], []), Signal([], []))
    size = 1
    while size < 2 * n - 1: size *= 2
    p = plan(size)
    chirp = Signal([0.0] * n, [0.0] * n)
    b = Signal([0.0] * size, [0.0] * size)
    for k in range(n):
        c, s = _turn(k * k % (2 * n), 2 * n)
        chirp.re[k] = c
        chirp.im[k] = s
        b.re[k] = c
        b.im[k] = -s
        if k:
            b.re[size - k] = c
            b.im[size - k] = -s
    return Transform(n, p, size, chirp, run(p, b))
def _apply(t: Transform, x: Signal) -> Signal:
    if t.size == 0: return run(t.p, x)
    n = t.n
    a = Signal([0.0] * t.size, [0.0] * t.size)
    for k in range(n):
        a.re[k] = x.re[k] * t.chirp.re[k] - x.im[k] * t.chirp.im[k]
        a.im[k] = x.re[k] * t.chirp.im[k] + x.im[k] * t.chirp.re[k]
    f = run(t.p, a)
    g = Signal([0.0] * t.size, [0.0] * t.size)
    # the inverse transform is the transform with real and imaginary parts exchanged
    for k in range(t.size):
        g.im[k] = f.re[k] * t.other.re[k] - f.im[k] * t.other.im[k]
        g.re[k] = f.re[k] * t.other.im[k] + f.im[k] * t.other.re[k]
    h = run(t.p, g)
    out = Signal([0.0] * n, [0.0] * n)
    for k in range(n):
        im = h.re[k] / t.size
        re = h.im[k] / t.size
        out.re[k] = re * t.chirp.re[k] - im * t.chirp.im[k]
        out.im[k] = re * t.chirp.im[k] + im * t.chirp.re[k]
    return out

# One row of numbers, cut or filled with zeros to length n; `swap` exchanges the parts, which gives the inverse
def _load(x, p: int, s: int, have: int, n: int, swap: bool) -> Signal:
    r = Signal([0.0] * n, [0.0] * n)
    for i in range(min(have, n)):
        v = x[p + i * s]
        if isinstance(v, complex128):
            r.re[i] = v.imag if swap else v.real
            r.im[i] = v.real if swap else v.imag
        elif swap: r.im[i] = float(v)
        else: r.re[i] = float(v)
    return r
def _scale(n: int, norm: str, inverse: bool) -> float:
    if norm == "ortho": return 1.0 / __builtin_sqrt(float(n))
    if norm != "backward" and norm != "forward": raise ValueError(f"Invalid norm value {norm}; should be \"backward\", \"ortho\" or \"forward\".")
    return 1.0 / n if inverse == (norm == "backward") else 1.0
def _along(a, n: int?, axis: int, inverse: bool, norm: str):
    x = asarray(a)
    k = axis_of(axis, x.ndim)
    have = pick(x.shape, k)
    m = n ?? have
    if m < 1: raise ValueError(f"Invalid number of FFT data points ({m}) specified.")
    shape = put(x.shape, k, m)
    t = steps(shape)
    out = [complex128(0.0, 0.0)] * count(shape)
    f = _transform(m)
    scale = _scale(m, norm, inverse)
    start = places(drop(x.shape, k), drop(x._s, k), x._o)
    to = places(drop(shape, k), drop(t, k), 0)
    s, d = pick(x._s, k), pick(t, k)
    many = len(to) > 3 and len(to) * m >= 20000
    d1 = x._d
    done = parallel [_apply(f, _load(d1, p, s, have, m, inverse)) for p in start] if many else []
    for i in range(len(to)):
        r = done[i] if many else _apply(f, _load(x._d, start[i], s, have, m, inverse))
        q = to[i]
        if inverse:
            for j in range(m): out[q + j * d] = complex128(r.im[j] * scale, r.re[j] * scale)
        else:
            for j in range(m): out[q + j * d] = complex128(r.re[j] * scale, r.im[j] * scale)
    return ndarray(out, 0, shape, t)
# Real numbers need half of the work: the other half of the result is the conjugate of the first one
def _any_numbers(a, n: int?, axis: int, inverse: bool, norm: str):
    x = asarray(a)
    z = zero_of(x._d)
    if isinstance(z, complex128): return _along(x, n, axis, inverse, norm)
    else:
        m = n ?? pick(x.shape, axis_of(axis, x.ndim))
        if m < 16 or m % 2: return _along(x, n, axis, inverse, norm)
        return _of_real(as_type(0.0, x), m, axis, inverse, norm, True)
def fft(a, n: int? = None, axis: int = -1, norm: str = "backward"): return _any_numbers(a, n, axis, False, norm)
def ifft(a, n: int? = None, axis: int = -1, norm: str = "backward"): return _any_numbers(a, n, axis, True, norm)
def _cut(x, axis: int, lo: int, hi: int):
    k = axis_of(axis, x.ndim)
    return ndarray(x._d, x._o + lo * pick(x._s, k), put(x.shape, k, hi - lo), x._s)
def rfft(a, n: int? = None, axis: int = -1, norm: str = "backward"):
    # of real numbers
    x = as_type(0.0, asarray(a))
    k = axis_of(axis, x.ndim)
    have = pick(x.shape, k)
    m = n ?? have
    if m < 16 or m % 2: return _cut(fft(x, m, axis, norm), axis, 0, m // 2 + 1)
    return _of_real(x, m, axis, False, norm, False)
# The transform of rows of m real numbers, m even: the first m // 2 + 1 numbers of each result, or all of them
def _of_real(x, m: int, axis: int, inverse: bool, norm: str, whole: bool):
    k = axis_of(axis, x.ndim)
    have = pick(x.shape, k)
    # as many complex numbers as half of the row has pairs; their transform holds that of the even and that of the odd places
    h = m // 2
    shape = put(x.shape, k, m if whole else h + 1)
    t = steps(shape)
    out = [complex128(0.0, 0.0)] * count(shape)
    f = _transform(h)
    w = plan_turns(h, m)
    scale = _scale(m, norm, inverse) * 0.5
    sign = -1.0 if inverse else 1.0
    start = places(drop(x.shape, k), drop(x._s, k), x._o)
    to = places(drop(shape, k), drop(t, k), 0)
    s, d = pick(x._s, k), pick(t, k)
    d1 = x._d
    many = len(to) > 3 and len(to) * m >= 20000
    done = parallel [_apply(f, _pairs(d1, p, s, have, h)) for p in start] if many else []
    for i in range(len(to)):
        z = done[i] if many else _apply(f, _pairs(x._d, start[i], s, have, h))
        q = to[i]
        # the numbers in front and in the middle are real
        r0, i0 = z.re[0], z.im[0]
        out[q] = complex128((r0 + i0) * 2.0 * scale, 0.0)
        out[q + h * d] = complex128((r0 - i0) * 2.0 * scale, 0.0)
        _unfold(out, q, d, z.re, z.im, w.re, w.im, h, scale, sign)
        if whole:
            last = q + m * d
            for j in range(1, h):
                v = out[q + j * d]
                out[last - j * d] = complex128(v.real, 0.0 - v.imag)
    return ndarray(out, 0, shape, t)
# The numbers j and h - j come from the same four numbers. c and s: _turn(j, 2 h) for j up to h // 2
def _unfold(out: list[complex128], q: int, d: int, x: list[float], y: list[float], c: list[float], s: list[float], h: int, scale: float, sign: float):
    e = q + h * d
    # (+ 0.0: no -0.0 where the program would get 0.0 from numpy)
    for j in range(1, (h + 1) // 2):
        ar, ai = x[j] + x[h - j], y[j] - y[h - j]       # twice the even places
        br, bi = y[j] + y[h - j], x[h - j] - x[j]       # twice the odd places
        tr = br * c[j] - bi * s[j]
        ti = br * s[j] + bi * c[j]
        out[q + j * d] = complex128((ar + tr) * scale, (ai + ti) * scale * sign + 0.0)
        out[e - j * d] = complex128((ar - tr) * scale, (ti - ai) * scale * sign + 0.0)
    if h % 2 == 0:
        j = h // 2
        out[q + j * d] = complex128(2.0 * x[j] * scale, -2.0 * y[j] * scale * sign + 0.0)
# _turn(k, n) for k up to n // 4, where n is 2 h
def plan_turns(h: int, n: int) -> Signal:
    r = Signal([0.0] * (h // 2 + 1), [0.0] * (h // 2 + 1))
    if n % 8 == 0: _first_quarter(r.re, r.im, n)
    else:
        for k in range(h // 2 + 1): r.re[k], r.im[k] = _turn(k, n)
    return r
def _pairs(x: list[float], p: int, s: int, have: int, h: int) -> Signal:
    r = Signal([0.0] * h, [0.0] * h)
    m = min(have, 2 * h)
    if s == 1:
        for i in range(m // 2):
            r.re[i] = x[p + 2 * i]
            r.im[i] = x[p + 2 * i + 1]
    else:
        for i in range(m // 2):
            r.re[i] = x[p + 2 * i * s]
            r.im[i] = x[p + (2 * i + 1) * s]
    if m % 2: r.re[m // 2] = x[p + (m - 1) * s]
    return r
def irfft(a, n: int? = None, axis: int = -1, norm: str = "backward"):
    x = as_type(complex128(0.0, 0.0), asarray(a))
    k = axis_of(axis, x.ndim)
    have = pick(x.shape, k)
    m = n ?? 2 * (have - 1)
    if m < 1: raise ValueError(f"Invalid number of FFT data points ({m}) specified.")
    # fill in the other half: element m - i is the conjugate of element i
    shape = put(x.shape, k, m)
    t = steps(shape)
    y = ndarray([complex128(0.0, 0.0)] * count(shape), 0, shape, t)
    start = places(drop(x.shape, k), drop(x._s, k), x._o)
    to = places(drop(shape, k), drop(t, k), 0)
    s, d = pick(x._s, k), pick(t, k)
    for i in range(len(to)):
        for j in range(min(have, m // 2 + 1)):
            v = x._d[start[i] + j * s]
            y._d[to[i] + j * d] = v
            if j and 2 * j != m: y._d[to[i] + (m - j) * d] = v.conjugate()
    return real(ifft(y, m, axis, norm))
def fft2(a, norm: str = "backward"): return fft(fft(a, None, -1, norm), None, -2, norm)
def ifft2(a, norm: str = "backward"): return ifft(ifft(a, None, -1, norm), None, -2, norm)
def fftn(a, norm: str = "backward"):
    r = as_type(complex128(0.0, 0.0), asarray(a))
    for k in range(r.ndim): r = fft(r, None, k, norm)
    return r
def ifftn(a, norm: str = "backward"):
    r = as_type(complex128(0.0, 0.0), asarray(a))
    for k in range(r.ndim): r = ifft(r, None, k, norm)
    return r
def fftfreq(n: int, d: float = 1.0) -> ndarray[float, (int,)]:
    v = 1.0 / (n * d)
    return fresh([(i if i < (n + 1) // 2 else i - n) * v for i in range(n)], (n,))
def rfftfreq(n: int, d: float = 1.0) -> ndarray[float, (int,)]:
    v = 1.0 / (n * d)
    return fresh([i * v for i in range(n // 2 + 1)], (n // 2 + 1,))
def _rolled(x, axis: int, back: bool):
    k = axis_of(axis, x.ndim)
    n = pick(x.shape, k)
    m = n // 2 if back else (n + 1) // 2
    return take(x, [(i + m) % n for i in range(n)], axis)
def _shift(a, back: bool, axes=None):
    x = asarray(a)
    if axes is None:
        for k in range(x.ndim): x = _rolled(x, k, back)
        return x
    elif isinstance(axes, int): return _rolled(x, axes, back)
    else:
        for k in axes: x = _rolled(x, k, back)
        return x
def fftshift(x, axes=None): return _shift(x, False, axes)
def ifftshift(x, axes=None): return _shift(x, True, axes)
def rfft2(a, norm: str = "backward"): return fft(rfft(a, None, -1, norm), None, -2, norm)
def irfft2(a, norm: str = "backward"): return irfft(ifft(a, None, -2, norm), None, -1, norm)
def rfftn(a, norm: str = "backward"):
    r = rfft(a, None, -1, norm)
    for k in range(r.ndim - 1): r = fft(r, None, k, norm)
    return r
def irfftn(a, norm: str = "backward"):
    x = as_type(complex128(0.0, 0.0), asarray(a))
    for k in range(x.ndim - 1): x = ifft(x, None, k, norm)
    return irfft(x, None, -1, norm)
def hfft(a, n: int? = None, axis: int = -1, norm: str = "backward"):
    x = as_type(complex128(0.0, 0.0), asarray(a))
    m = n ?? (pick(x.shape, axis_of(axis, x.ndim)) - 1) * 2
    r = irfft(conj(x), m, axis, "backward")
    return r * float(m) if norm == "backward" else r * __builtin_sqrt(float(m)) if norm == "ortho" else r
def ihfft(a, n: int? = None, axis: int = -1, norm: str = "backward"):
    return conj(rfft(a, n, axis, "forward" if norm == "backward" else norm if norm == "ortho" else "backward"))
