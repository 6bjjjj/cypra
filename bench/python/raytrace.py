# Spheres, a floor and shadows, with small classes as a Python programmer writes them
import time
from math import sqrt

class Vec:
    x: float
    y: float
    z: float
    def __init__(self, x: float, y: float, z: float):
        self.x = x
        self.y = y
        self.z = z
    def __add__(self, o): return Vec(self.x + o.x, self.y + o.y, self.z + o.z)
    def __sub__(self, o): return Vec(self.x - o.x, self.y - o.y, self.z - o.z)
    def __mul__(self, k: float): return Vec(self.x * k, self.y * k, self.z * k)
    def dot(self, o): return self.x * o.x + self.y * o.y + self.z * o.z
    def unit(self): return self * (1.0 / sqrt(self.dot(self)))

class Sphere:
    at: Vec
    r: float
    color: Vec
    mirror: float
    def __init__(self, at: Vec, r: float, color: Vec, mirror: float):
        self.at = at
        self.r = r
        self.color = color
        self.mirror = mirror
    def hit(self, origin, way):
        to = self.at - origin
        b = to.dot(way)
        d = b * b - to.dot(to) + self.r * self.r
        if d < 0.0: return -1.0
        s = sqrt(d)
        if b - s > 0.0001: return b - s
        if b + s > 0.0001: return b + s
        return -1.0

def color(spheres, light, origin, way, depth: int):
    near, which = 1e30, -1
    for i, s in enumerate(spheres):
        t = s.hit(origin, way)
        if t > 0.0 and t < near: near, which = t, i
    if which < 0:
        k = 0.5 * (way.y + 1.0)
        return Vec(1.0, 1.0, 1.0) * (1.0 - k) + Vec(0.5, 0.7, 1.0) * k
    s = spheres[which]
    p = origin + way * near
    n = (p - s.at).unit()
    to = (light - p).unit()
    shade = 0.1
    dark = False
    for o in spheres:
        if o.hit(p, to) > 0.0:
            dark = True
            break
    if not dark: shade += max(0.0, n.dot(to)) * 0.9
    c = s.color * shade
    if depth > 0 and s.mirror > 0.0:
        c = c * (1.0 - s.mirror) + color(spheres, light, p, way - n * (2.0 * n.dot(way)), depth - 1) * s.mirror
    return c

def main():
    spheres = [Sphere(Vec(0.0, -1000.5, -1.0), 1000.0, Vec(0.5, 0.5, 0.5), 0.1)]
    for i in range(12):
        spheres.append(Sphere(Vec(float(i % 4) - 1.5, float(i // 4) * 0.7 - 0.1, -2.0 - float(i // 4)), 0.4, Vec(0.2 + 0.06 * i, 0.9 - 0.05 * i, 0.4), 0.3))
    light = Vec(5.0, 8.0, 3.0)
    w, h = 800, 450
    t = time.time()
    total = Vec(0.0, 0.0, 0.0)
    for y in range(h):
        for x in range(w):
            way = Vec((x - w / 2) / h, (h / 2 - y) / h, -1.0).unit()
            total = total + color(spheres, light, Vec(0.0, 0.3, 1.0), way, 3)
    print("picture", time.time() - t, "check", round(total.x, 3), round(total.y, 3), round(total.z, 3))

main()
