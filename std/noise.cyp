# Noise: smooth random functions of a place, for landscapes, clouds, caves and textures. Names and results of the Python package `noise`.
#
#   import noise
#   h = noise.snoise2(x * 0.01, z * 0.01, octaves=4)            # simplex noise, about -1 .. 1, always the same number at the same place
#   v = noise.pnoise3(x, y, z, repeatx=16)                      # Perlin's improved noise; 0 at whole numbers, repeats itself
#
#   xs = noise.positions(0.0, 0.01, 256)                        # 0, 0.01, 0.02 ... 256 numbers
#   heights = noise.snoise2_grid(xs, xs, octaves=4)             # list[f32]: heights[i * 256 + j] is snoise2(xs[i], xs[j], octaves=4)
#   world = noise.Generator(seed=42)                            # another landscape for every seed, with the same functions
#   world.snoise3_grid(xs, ys, zs)
#
# octaves: how many layers of finer and finer noise are added; each has `lacunarity` times the frequency and `persistence` times the height
# of the one before. The sum is divided by the sum of the heights.
# base: pnoise takes another part of the table (0..255), snoise moves all coordinates by this number.
# repeat: pnoise repeats itself after so many units; with the default 1024 and with every multiple of 256 it does so after 256.
#
# The functions for a grid or for lists of points use the vectors of the processor and are 10 to 30 times faster than single calls. They give the
# same numbers as the single functions, on every processor (the arithmetic is + - * / of f32 in a fixed order). They may be called inside of
# 'parallel for'; the _grid functions share big grids out to the cores by themselves.
#
# Differences from the package: pnoise also repeats for negative coordinates; snoise2 with repeatx or repeaty takes the exact sine, so it
# differs in the last digits. Coordinates must be below 2 ** 31, and above a million an f32 has hardly any digits left for the place inside a unit.

import random
extern "noise.h" def cyn_line(kind: int, table: list[u8], x: list[f32], xi: int, dx: int, y: list[f32], yi: int, dy: int, z: list[f32], zi: int, dz: int, n: int, octaves: int, persistence: f32, lacunarity: f32, base: f32, rx: int, ry: int, rz: int, out: list[f32], at: int) threadsafe changes out
extern "noise.h" def cyn_plain() -> list[u8] threadsafe
extern "math.h" def __builtin_sin(x: float) -> float
extern "math.h" def __builtin_cos(x: float) -> float

# What the functions look up: a permutation of 0..255, its numbers % 12, and their directions for pnoise: that takes the lowest four bits, and the last
# four of the 16 directions are repetitions. The kernels read four bytes at a time, so there are four more. The table of the package, with Ken
# Perlin's permutation, is a constant in noise.h: spawned threads cannot read lists that are global variables.
def _table(p: list[u8]) -> list[u8]:
    same = [u8(k) for k in [0, 1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 11, 6, 7, 9, 8]]
    return [*p, *[x % 12 for x in p], *[same[x & 15] for x in p], u8(0), u8(0), u8(0), u8(0)]

# start, start + step, start + 2 * step ... as coordinates for the functions on grids
def positions(start: float, step: float, n: int) -> list[f32]: return [f32(start + i * step) for i in range(n)]

# ---------------------------------------------------------------- one number

@inline
def _floor(x: f32) -> int:
    i = int(x)
    return i - 1 if f32(i) > x else i
# i % r. Nearly always r is a multiple of 256, and then the lowest eight bits are all that counts
@inline
def _wrap(i: int, r: int) -> int: return i & 255 if r & 255 == 0 else i % r
@inline
def _look(t: list[u8], part: int, i: int) -> int: return int(t[part | i & 255])
# The product with one of the directions (+-1, +-1, 0), (+-1, 0, +-1), (0, +-1, +-1)
@inline
def _grad(g: int, x: f32, y: f32, z: f32) -> f32:
    u = x if g < 8 else y
    v = y if g < 4 else z
    return (-u if g & 1 else u) + (-v if g & 2 else v)
@inline
def _corner(f: f32, d: f32) -> f32: return f * f * f * f * d if f > 0 else f32(0)

def _simplex2(t: list[u8], x: f32, y: f32) -> f32:
    G2: f32 = 0.21132486540518713
    s = (x + y) * 0.3660254037844386
    i, j = _floor(x + s), _floor(y + s)
    back = (f32(i) + f32(j)) * G2
    x0, y0 = x - (f32(i) - back), y - (f32(j) - back)
    i1 = 1 if x0 > y0 else 0
    x1, y1 = x0 - f32(i1) + G2, y0 - f32(1 - i1) + G2
    x2, y2 = x0 + G2 * 2 - 1, y0 + G2 * 2 - 1
    g0 = _look(t, 256, i + _look(t, 0, j))
    g1 = _look(t, 256, i + i1 + _look(t, 0, j + 1 - i1))
    g2 = _look(t, 256, i + 1 + _look(t, 0, j + 1))
    return (_corner(0.5 - x0 * x0 - y0 * y0, _grad(g0, x0, y0, 0)) + _corner(0.5 - x1 * x1 - y1 * y1, _grad(g1, x1, y1, 0)) + _corner(0.5 - x2 * x2 - y2 * y2, _grad(g2, x2, y2, 0))) * 70

def _simplex3(t: list[u8], x: f32, y: f32, z: f32) -> f32:
    G3: f32 = f32(1) / f32(6)
    s = (x + y + z) * (f32(1) / f32(3))
    i, j, k = _floor(x + s), _floor(y + s), _floor(z + s)
    back = (f32(i) + f32(j) + f32(k)) * G3
    x0, y0, z0 = x - (f32(i) - back), y - (f32(j) - back), z - (f32(k) - back)
    # the cube falls into six tetrahedra by the order of x0, y0, z0: the largest is stepped along first, the smallest last
    xy, yz, xz = x0 >= y0, y0 >= z0, x0 >= z0
    i1, j1, k1 = int(xy and xz), int(not xy and yz), int(not xz and not yz)
    i2, j2, k2 = int(xy or xz), int(not xy or yz), int(not xz or not yz)
    x1, y1, z1 = x0 - f32(i1) + G3, y0 - f32(j1) + G3, z0 - f32(k1) + G3
    x2, y2, z2 = x0 - f32(i2) + 2 * G3, y0 - f32(j2) + 2 * G3, z0 - f32(k2) + 2 * G3
    x3, y3, z3 = x0 - 1 + 3 * G3, y0 - 1 + 3 * G3, z0 - 1 + 3 * G3
    g0 = _look(t, 256, i + _look(t, 0, j + _look(t, 0, k)))
    g1 = _look(t, 256, i + i1 + _look(t, 0, j + j1 + _look(t, 0, k + k1)))
    g2 = _look(t, 256, i + i2 + _look(t, 0, j + j2 + _look(t, 0, k + k2)))
    g3 = _look(t, 256, i + 1 + _look(t, 0, j + 1 + _look(t, 0, k + 1)))
    return (_corner(0.6 - (x0 * x0 + y0 * y0 + z0 * z0), _grad(g0, x0, y0, z0)) + _corner(0.6 - (x1 * x1 + y1 * y1 + z1 * z1), _grad(g1, x1, y1, z1))
            + _corner(0.6 - (x2 * x2 + y2 * y2 + z2 * z2), _grad(g2, x2, y2, z2)) + _corner(0.6 - (x3 * x3 + y3 * y3 + z3 * z3), _grad(g3, x3, y3, z3))) * 32

# In four dimensions the corners are visited in the order of the coordinates, the largest first. The 32 directions have one 0 and three +-1
def _simplex4(t: list[u8], x: f32, y: f32, z: f32, w: f32) -> f32:
    G4: f32 = 0.1381966011250105
    s = (x + y + z + w) * 0.30901699437494745
    i, j, k, l = _floor(x + s), _floor(y + s), _floor(z + s), _floor(w + s)
    back = (f32(i) + f32(j) + f32(k) + f32(l)) * G4
    x0, y0, z0, w0 = x - (f32(i) - back), y - (f32(j) - back), z - (f32(k) - back), w - (f32(l) - back)
    xy, xz, yz, xw, yw, zw = int(x0 > y0), int(x0 > z0), int(y0 > z0), int(x0 > w0), int(y0 > w0), int(z0 > w0)
    a, b, c, d = xy + xz + xw, 1 - xy + yz + yw, 2 - xz - yz + zw, 3 - xw - yw - zw
    total: f32 = 0
    for n in range(5):
        i1, j1, k1, l1 = int(a >= 4 - n), int(b >= 4 - n), int(c >= 4 - n), int(d >= 4 - n)
        q = f32(n) * G4
        x1, y1, z1, w1 = x0 - f32(i1) + q, y0 - f32(j1) + q, z0 - f32(k1) + q, w0 - f32(l1) + q
        f = 0.6 - x1 * x1 - y1 * y1 - z1 * z1 - w1 * w1
        if f > 0:
            g = _look(t, 0, i + i1 + _look(t, 0, j + j1 + _look(t, 0, k + k1 + _look(t, 0, l + l1)))) & 31
            p, q2, r = (y1, z1, w1) if g < 8 else (x1, z1, w1) if g < 16 else (x1, y1, w1) if g < 24 else (x1, y1, z1)
            total += f * f * f * f * ((-p if g & 4 else p) + (-q2 if g & 2 else q2) + (-r if g & 1 else r))
    return total * 27

@inline
def _fade(x: f32) -> f32: return x * x * x * (x * (x * 6 - 15) + 10)
@inline
def _mix(t: f32, a: f32, b: f32) -> f32: return a + t * (b - a)
def _perlin1(t: list[u8], x: f32, r: int, base: int) -> f32:
    f = _floor(x)
    i = _wrap(f, r)
    ii = _wrap(i + 1, r)
    u = x - f32(f)
    a, b = _look(t, 0, i + base) & 15, _look(t, 0, ii + base) & 15
    return _mix(_fade(u), (-1 if a > 7 else f32(1 + a)) * u, (-1 if b > 7 else f32(1 + b)) * (u - 1)) * 0.4
def _perlin2(t: list[u8], x: f32, y: f32, rx: int, ry: int, base: int) -> f32:
    fi, fj = _floor(x), _floor(y)
    i, j = _wrap(fi, rx), _wrap(fj, ry)
    ii, jj = _wrap(i + 1, rx) + base, _wrap(j + 1, ry) + base
    u, v = x - f32(fi), y - f32(fj)
    a, b = _look(t, 0, i + base), _look(t, 0, ii)
    aa, ab, ba, bb = _look(t, 0, a + j + base), _look(t, 0, a + jj), _look(t, 0, b + j + base), _look(t, 0, b + jj)
    fu = _fade(u)
    return _mix(_fade(v), _mix(fu, _grad(_look(t, 512, aa), u, v, 0), _grad(_look(t, 512, ba), u - 1, v, 0)), _mix(fu, _grad(_look(t, 512, ab), u, v - 1, 0), _grad(_look(t, 512, bb), u - 1, v - 1, 0)))
def _perlin3(t: list[u8], x: f32, y: f32, z: f32, rx: int, ry: int, rz: int, base: int) -> f32:
    fi, fj, fk = _floor(x), _floor(y), _floor(z)
    i, j, k = _wrap(fi, rx), _wrap(fj, ry), _wrap(fk, rz)
    ii, jj, kk = _wrap(i + 1, rx) + base, _wrap(j + 1, ry) + base, _wrap(k + 1, rz) + base
    u, v, w = x - f32(fi), y - f32(fj), z - f32(fk)
    a, b = _look(t, 0, i + base), _look(t, 0, ii)
    aa, ab, ba, bb = _look(t, 0, a + j + base), _look(t, 0, a + jj), _look(t, 0, b + j + base), _look(t, 0, b + jj)
    fu, fv = _fade(u), _fade(v)
    front = _mix(fv, _mix(fu, _grad(_look(t, 512, aa + k + base), u, v, w), _grad(_look(t, 512, ba + k + base), u - 1, v, w)),
                 _mix(fu, _grad(_look(t, 512, ab + k + base), u, v - 1, w), _grad(_look(t, 512, bb + k + base), u - 1, v - 1, w)))
    back = _mix(fv, _mix(fu, _grad(_look(t, 512, aa + kk), u, v, w - 1), _grad(_look(t, 512, ba + kk), u - 1, v, w - 1)),
                _mix(fu, _grad(_look(t, 512, ab + kk), u, v - 1, w - 1), _grad(_look(t, 512, bb + kk), u - 1, v - 1, w - 1)))
    return _mix(_fade(w), front, back)

# How often pnoise repeats in a layer; 256 stands for all numbers that make no difference
@inline
def _repeat(r: int, freq: f32) -> int:
    q = float(r) * float(freq)
    return int(q) if q >= 1.0 and q < 2147483648.0 else 256
def _check(octaves: int):
    if octaves <= 0: raise ValueError("Expected octaves value > 0")

# ---------------------------------------------------------------- all functions, for one table

class Generator:
    _t: list[u8]
    # Equal seeds give equal noise; Generator() is the noise of the package
    def __init__(self, seed: int? = None):
        self._t = cyn_plain()
        if seed is not None:
            p = cyn_plain()[:256]
            random.Random(seed).shuffle(p)
            self._t = _table(p)

    def pnoise1(self, x, octaves: int = 1, persistence: f32 = 0.5, lacunarity: f32 = 2.0, repeat: int = 1024, base: int = 0) -> float:
        _check(octaves)
        total, freq, amp, most = f32(0), f32(1), f32(1), f32(0)
        for _ in range(octaves):
            total += _perlin1(self._t, f32(x) * freq, _repeat(repeat, freq), base) * amp
            most += amp
            freq *= lacunarity
            amp *= persistence
        return float(total / most)
    def pnoise2(self, x, y, octaves: int = 1, persistence: f32 = 0.5, lacunarity: f32 = 2.0, repeatx: int = 1024, repeaty: int = 1024, base: int = 0) -> float:
        _check(octaves)
        total, freq, amp, most = f32(0), f32(1), f32(1), f32(0)
        for _ in range(octaves):
            total += _perlin2(self._t, f32(x) * freq, f32(y) * freq, _repeat(repeatx, freq), _repeat(repeaty, freq), base) * amp
            most += amp
            freq *= lacunarity
            amp *= persistence
        return float(total / most)
    def pnoise3(self, x, y, z, octaves: int = 1, persistence: f32 = 0.5, lacunarity: f32 = 2.0, repeatx: int = 1024, repeaty: int = 1024, repeatz: int = 1024, base: int = 0) -> float:
        _check(octaves)
        total, freq, amp, most = f32(0), f32(1), f32(1), f32(0)
        for _ in range(octaves):
            total += _perlin3(self._t, f32(x) * freq, f32(y) * freq, f32(z) * freq, _repeat(repeatx, freq), _repeat(repeaty, freq), _repeat(repeatz, freq), base) * amp
            most += amp
            freq *= lacunarity
            amp *= persistence
        return float(total / most)
    # With repeatx or repeaty the plane is rolled up to a cylinder in three or four dimensions, so that it closes without a seam
    def snoise2(self, x, y, octaves: int = 1, persistence: f32 = 0.5, lacunarity: f32 = 2.0, repeatx: float? = None, repeaty: float? = None, base: f32 = 0.0) -> float:
        _check(octaves)
        if repeatx is not None or repeaty is not None: return self._rolled(float(x), float(y), octaves, persistence, lacunarity, repeatx, repeaty, float(base))
        total, freq, amp, most = f32(0), f32(1), f32(1), f32(0)
        for _ in range(octaves):
            total += _simplex2(self._t, f32(x) * freq + base, f32(y) * freq + base) * amp
            most += amp
            freq *= lacunarity
            amp *= persistence
        return float(total / most)
    def snoise3(self, x, y, z, octaves: int = 1, persistence: f32 = 0.5, lacunarity: f32 = 2.0) -> float:
        _check(octaves)
        total, freq, amp, most = f32(0), f32(1), f32(1), f32(0)
        for _ in range(octaves):
            total += _simplex3(self._t, f32(x) * freq, f32(y) * freq, f32(z) * freq) * amp
            most += amp
            freq *= lacunarity
            amp *= persistence
        return float(total / most)
    def snoise4(self, x, y, z, w, octaves: int = 1, persistence: f32 = 0.5, lacunarity: f32 = 2.0) -> float:
        _check(octaves)
        total, freq, amp, most = f32(0), f32(1), f32(1), f32(0)
        for _ in range(octaves):
            total += _simplex4(self._t, f32(x) * freq, f32(y) * freq, f32(z) * freq, f32(w) * freq) * amp
            most += amp
            freq *= lacunarity
            amp *= persistence
        return float(total / most)
    def _rolled(self, x: float, y: float, octaves: int, persistence: f32, lacunarity: f32, rx: float?, ry: float?, base: float) -> float:
        z = w = base
        if ry is not None:
            a, r = y * 6.283185307179586 / ry, ry / 6.283185307179586
            y = __builtin_sin(a) * r
            w += __builtin_cos(a) * r
            if rx is None: return self.snoise3(x, y, w, octaves, persistence, lacunarity)
        if rx is not None:
            a, r = x * 6.283185307179586 / rx, rx / 6.283185307179586
            x = __builtin_sin(a) * r
            z += __builtin_cos(a) * r
            if ry is None: return self.snoise3(x, y, z, octaves, persistence, lacunarity)
        return self.snoise4(x, y, z, w, octaves, persistence, lacunarity)

    # A number for every pair of a position in xs and one in ys: out[i * len(ys) + j] belongs to xs[i], ys[j]. With `out` the numbers go into
    # this list, from place `at` on, and the result is this list
    def snoise2_grid(self, xs: list[f32], ys: list[f32], octaves: int = 1, persistence: f32 = 0.5, lacunarity: f32 = 2.0, base: f32 = 0.0, out: list[f32]? = None, at: int = 0) -> list[f32]:
        return self._grid2(2, xs, ys, octaves, persistence, lacunarity, base, 0, 0, out, at)
    def pnoise2_grid(self, xs: list[f32], ys: list[f32], octaves: int = 1, persistence: f32 = 0.5, lacunarity: f32 = 2.0, repeatx: int = 1024, repeaty: int = 1024, base: int = 0, out: list[f32]? = None, at: int = 0) -> list[f32]:
        return self._grid2(12, xs, ys, octaves, persistence, lacunarity, f32(base & 255), repeatx, repeaty, out, at)
    # out[(i * len(ys) + j) * len(zs) + k] belongs to xs[i], ys[j], zs[k]
    def snoise3_grid(self, xs: list[f32], ys: list[f32], zs: list[f32], octaves: int = 1, persistence: f32 = 0.5, lacunarity: f32 = 2.0, out: list[f32]? = None, at: int = 0) -> list[f32]:
        return self._grid3(3, xs, ys, zs, octaves, persistence, lacunarity, 0, 0, 0, 0, out, at)
    def pnoise3_grid(self, xs: list[f32], ys: list[f32], zs: list[f32], octaves: int = 1, persistence: f32 = 0.5, lacunarity: f32 = 2.0, repeatx: int = 1024, repeaty: int = 1024, repeatz: int = 1024, base: int = 0, out: list[f32]? = None, at: int = 0) -> list[f32]:
        return self._grid3(13, xs, ys, zs, octaves, persistence, lacunarity, f32(base & 255), repeatx, repeaty, repeatz, out, at)
    # A number for every point (xs[i], ys[i]) or (xs[i], ys[i], zs[i])
    def snoise2_points(self, xs: list[f32], ys: list[f32], octaves: int = 1, persistence: f32 = 0.5, lacunarity: f32 = 2.0, base: f32 = 0.0, out: list[f32]? = None, at: int = 0) -> list[f32]:
        r = _room([len(xs)], [len(ys)], octaves, out, at)
        cyn_line(2, self._t, xs, 0, 1, ys, 0, 1, xs, 0, 0, len(xs), octaves, persistence, lacunarity, base, 0, 0, 0, r, at)
        return r
    def pnoise2_points(self, xs: list[f32], ys: list[f32], octaves: int = 1, persistence: f32 = 0.5, lacunarity: f32 = 2.0, repeatx: int = 1024, repeaty: int = 1024, base: int = 0, out: list[f32]? = None, at: int = 0) -> list[f32]:
        r = _room([len(xs)], [len(ys)], octaves, out, at)
        cyn_line(12, self._t, xs, 0, 1, ys, 0, 1, xs, 0, 0, len(xs), octaves, persistence, lacunarity, f32(base & 255), repeatx, repeaty, 0, r, at)
        return r
    def snoise3_points(self, xs: list[f32], ys: list[f32], zs: list[f32], octaves: int = 1, persistence: f32 = 0.5, lacunarity: f32 = 2.0, out: list[f32]? = None, at: int = 0) -> list[f32]:
        r = _room([len(xs)], [len(ys), len(zs)], octaves, out, at)
        cyn_line(3, self._t, xs, 0, 1, ys, 0, 1, zs, 0, 1, len(xs), octaves, persistence, lacunarity, 0, 0, 0, 0, r, at)
        return r
    def pnoise3_points(self, xs: list[f32], ys: list[f32], zs: list[f32], octaves: int = 1, persistence: f32 = 0.5, lacunarity: f32 = 2.0, repeatx: int = 1024, repeaty: int = 1024, repeatz: int = 1024, base: int = 0, out: list[f32]? = None, at: int = 0) -> list[f32]:
        r = _room([len(xs)], [len(ys), len(zs)], octaves, out, at)
        cyn_line(13, self._t, xs, 0, 1, ys, 0, 1, zs, 0, 1, len(xs), octaves, persistence, lacunarity, f32(base & 255), repeatx, repeaty, repeatz, r, at)
        return r

    def _grid2(self, kind: int, xs: list[f32], ys: list[f32], octaves: int, persistence: f32, lacunarity: f32, base: f32, rx: int, ry: int, out: list[f32]?, at: int) -> list[f32]:
        n, t = len(ys), self._t
        r = _room([len(xs), n], [], octaves, out, at)
        # the lines write to parts of the list that do not overlap
        if len(xs) * n * octaves >= _MANY:
            parallel for i in range(len(xs)): cyn_line(kind, t, xs, i, 0, ys, 0, 1, xs, 0, 0, n, octaves, persistence, lacunarity, base, rx, ry, 0, r, at + i * n)
        else:
            for i in range(len(xs)): cyn_line(kind, t, xs, i, 0, ys, 0, 1, xs, 0, 0, n, octaves, persistence, lacunarity, base, rx, ry, 0, r, at + i * n)
        return r
    def _grid3(self, kind: int, xs: list[f32], ys: list[f32], zs: list[f32], octaves: int, persistence: f32, lacunarity: f32, base: f32, rx: int, ry: int, rz: int, out: list[f32]?, at: int) -> list[f32]:
        m, n, t = len(ys), len(zs), self._t
        r = _room([len(xs), m, n], [], octaves, out, at)
        lines = len(xs) * m
        if lines * n * octaves >= _MANY:
            parallel for i in range(lines): cyn_line(kind, t, xs, i // m, 0, ys, i % m, 0, zs, 0, 1, n, octaves, persistence, lacunarity, base, rx, ry, rz, r, at + i * n)
        else:
            for i in range(lines): cyn_line(kind, t, xs, i // m, 0, ys, i % m, 0, zs, 0, 1, n, octaves, persistence, lacunarity, base, rx, ry, rz, r, at + i * n)
        return r
_MANY = 60000       # below this many points sharing the work out costs more than it brings
# The list for as many results as the product of `sizes`, after checking everything that the kernel relies on
def _room(sizes: list[int], same: list[int], octaves: int, out: list[f32]?, at: int) -> list[f32]:
    _check(octaves)
    n = 1
    for s in sizes: n *= s
    for s in same:
        if s != n: raise ValueError(f"the lists of coordinates have different lengths: {n} and {s}")
    if out is None:
        if at != 0: raise ValueError("'at' is a place in the list 'out', which is missing")
        return [f32(0)] * n
    if at < 0 or n > len(out) - at: raise IndexError(f"{n} numbers from place {at} on do not fit into a list of {len(out)}")
    return out

# ---------------------------------------------------------------- the functions of the package

@inline
def _plain() -> Generator: return Generator()
def pnoise1(x, octaves: int = 1, persistence: f32 = 0.5, lacunarity: f32 = 2.0, repeat: int = 1024, base: int = 0) -> float: return _plain().pnoise1(x, octaves, persistence, lacunarity, repeat, base)
def pnoise2(x, y, octaves: int = 1, persistence: f32 = 0.5, lacunarity: f32 = 2.0, repeatx: int = 1024, repeaty: int = 1024, base: int = 0) -> float:
    return _plain().pnoise2(x, y, octaves, persistence, lacunarity, repeatx, repeaty, base)
def pnoise3(x, y, z, octaves: int = 1, persistence: f32 = 0.5, lacunarity: f32 = 2.0, repeatx: int = 1024, repeaty: int = 1024, repeatz: int = 1024, base: int = 0) -> float:
    return _plain().pnoise3(x, y, z, octaves, persistence, lacunarity, repeatx, repeaty, repeatz, base)
def snoise2(x, y, octaves: int = 1, persistence: f32 = 0.5, lacunarity: f32 = 2.0, repeatx: float? = None, repeaty: float? = None, base: f32 = 0.0) -> float:
    return _plain().snoise2(x, y, octaves, persistence, lacunarity, repeatx, repeaty, base)
def snoise3(x, y, z, octaves: int = 1, persistence: f32 = 0.5, lacunarity: f32 = 2.0) -> float: return _plain().snoise3(x, y, z, octaves, persistence, lacunarity)
def snoise4(x, y, z, w, octaves: int = 1, persistence: f32 = 0.5, lacunarity: f32 = 2.0) -> float: return _plain().snoise4(x, y, z, w, octaves, persistence, lacunarity)
def snoise2_grid(xs: list[f32], ys: list[f32], octaves: int = 1, persistence: f32 = 0.5, lacunarity: f32 = 2.0, base: f32 = 0.0, out: list[f32]? = None, at: int = 0) -> list[f32]:
    return _plain().snoise2_grid(xs, ys, octaves, persistence, lacunarity, base, out, at)
def pnoise2_grid(xs: list[f32], ys: list[f32], octaves: int = 1, persistence: f32 = 0.5, lacunarity: f32 = 2.0, repeatx: int = 1024, repeaty: int = 1024, base: int = 0, out: list[f32]? = None, at: int = 0) -> list[f32]:
    return _plain().pnoise2_grid(xs, ys, octaves, persistence, lacunarity, repeatx, repeaty, base, out, at)
def snoise3_grid(xs: list[f32], ys: list[f32], zs: list[f32], octaves: int = 1, persistence: f32 = 0.5, lacunarity: f32 = 2.0, out: list[f32]? = None, at: int = 0) -> list[f32]:
    return _plain().snoise3_grid(xs, ys, zs, octaves, persistence, lacunarity, out, at)
def pnoise3_grid(xs: list[f32], ys: list[f32], zs: list[f32], octaves: int = 1, persistence: f32 = 0.5, lacunarity: f32 = 2.0, repeatx: int = 1024, repeaty: int = 1024, repeatz: int = 1024, base: int = 0, out: list[f32]? = None, at: int = 0) -> list[f32]:
    return _plain().pnoise3_grid(xs, ys, zs, octaves, persistence, lacunarity, repeatx, repeaty, repeatz, base, out, at)
def snoise2_points(xs: list[f32], ys: list[f32], octaves: int = 1, persistence: f32 = 0.5, lacunarity: f32 = 2.0, base: f32 = 0.0, out: list[f32]? = None, at: int = 0) -> list[f32]:
    return _plain().snoise2_points(xs, ys, octaves, persistence, lacunarity, base, out, at)
def pnoise2_points(xs: list[f32], ys: list[f32], octaves: int = 1, persistence: f32 = 0.5, lacunarity: f32 = 2.0, repeatx: int = 1024, repeaty: int = 1024, base: int = 0, out: list[f32]? = None, at: int = 0) -> list[f32]:
    return _plain().pnoise2_points(xs, ys, octaves, persistence, lacunarity, repeatx, repeaty, base, out, at)
def snoise3_points(xs: list[f32], ys: list[f32], zs: list[f32], octaves: int = 1, persistence: f32 = 0.5, lacunarity: f32 = 2.0, out: list[f32]? = None, at: int = 0) -> list[f32]:
    return _plain().snoise3_points(xs, ys, zs, octaves, persistence, lacunarity, out, at)
def pnoise3_points(xs: list[f32], ys: list[f32], zs: list[f32], octaves: int = 1, persistence: f32 = 0.5, lacunarity: f32 = 2.0, repeatx: int = 1024, repeaty: int = 1024, repeatz: int = 1024, base: int = 0, out: list[f32]? = None, at: int = 0) -> list[f32]:
    return _plain().pnoise3_points(xs, ys, zs, octaves, persistence, lacunarity, repeatx, repeaty, repeatz, base, out, at)
