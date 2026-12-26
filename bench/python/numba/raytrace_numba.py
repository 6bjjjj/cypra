# Spheres, a floor and shadows: the program of bench/python with as few changes as Numba needs: @njit, named tuples with functions in place of the two classes with methods
import time
from math import sqrt
from typing import NamedTuple
from numba import njit

class Vec(NamedTuple):
    x: float
    y: float
    z: float

class Sphere(NamedTuple):
    at: Vec
    r: float
    color: Vec
    mirror: float

@njit
def add(a, b): return Vec(a.x + b.x, a.y + b.y, a.z + b.z)
@njit
def sub(a, b): return Vec(a.x - b.x, a.y - b.y, a.z - b.z)
@njit
def mul(a, k): return Vec(a.x * k, a.y * k, a.z * k)
@njit
def dot(a, b): return a.x * b.x + a.y * b.y + a.z * b.z
@njit
def unit(a): return mul(a, 1.0 / sqrt(dot(a, a)))

@njit
def hit(s, origin, way):
    to = sub(s.at, origin)
    b = dot(to, way)
    d = b * b - dot(to, to) + s.r * s.r
    if d < 0.0: return -1.0
    q = sqrt(d)
    if b - q > 0.0001: return b - q
    if b + q > 0.0001: return b + q
    return -1.0

@njit
def color(spheres, light, origin, way, depth):
    near, which = 1e30, -1
    for i, s in enumerate(spheres):
        t = hit(s, origin, way)
        if t > 0.0 and t < near: near, which = t, i
    if which < 0:
        k = 0.5 * (way.y + 1.0)
        return add(mul(Vec(1.0, 1.0, 1.0), 1.0 - k), mul(Vec(0.5, 0.7, 1.0), k))
    s = spheres[which]
    p = add(origin, mul(way, near))
    n = unit(sub(p, s.at))
    to = unit(sub(light, p))
    shade = 0.1
    dark = False
    for o in spheres:
        if hit(o, p, to) > 0.0:
            dark = True
            break
    if not dark: shade += max(0.0, dot(n, to)) * 0.9
    c = mul(s.color, shade)
    if depth > 0 and s.mirror > 0.0:
        c = add(mul(c, 1.0 - s.mirror), mul(color(spheres, light, p, sub(way, mul(n, 2.0 * dot(n, way))), depth - 1), s.mirror))
    return c

@njit
def picture(spheres, light, w, h):
    total = Vec(0.0, 0.0, 0.0)
    for y in range(h):
        for x in range(w):
            way = unit(Vec((x - w / 2) / h, (h / 2 - y) / h, -1.0))
            total = add(total, color(spheres, light, Vec(0.0, 0.3, 1.0), way, 3))
    return total

def main():
    spheres = [Sphere(Vec(0.0, -1000.5, -1.0), 1000.0, Vec(0.5, 0.5, 0.5), 0.1)]
    for i in range(12):
        spheres.append(Sphere(Vec(float(i % 4) - 1.5, float(i // 4) * 0.7 - 0.1, -2.0 - float(i // 4)), 0.4, Vec(0.2 + 0.06 * i, 0.9 - 0.05 * i, 0.4), 0.3))
    spheres = tuple(spheres)
    light = Vec(5.0, 8.0, 3.0)
    t = time.perf_counter(); picture(spheres, light, 4, 4); print("compile", time.perf_counter() - t)
    t = time.perf_counter()
    total = picture(spheres, light, 800, 450)
    print("picture", time.perf_counter() - t, "check", round(total.x, 3), round(total.y, 3), round(total.z, 3))

main()
