# Spheres, a floor and shadows: the ray tracer for Numba, one thread
import time
from math import sqrt
import numpy as np
from numba import njit

# The check values stay equal with fastmath, so it is on
FAST = dict(fastmath=True, error_model="numpy", boundscheck=False)

SPHERES = 13
LANES = 16      # 13 spheres and 3 empty ones: whole vector registers, no rest loop

# The scene is one array with a row for every property, not a list of objects:
# the loop over the spheres then runs over neighbours in memory and becomes SIMD.
X, Y, Z, RADIUS, RED, GREEN, BLUE, MIRROR = range(8)
# Vectors are three plain numbers each: they stay in registers, nothing is allocated.

@njit(inline="always", **FAST)
def meet(s, near, ox, oy, oz, wx, wy, wz):
    """For every sphere: near[0] = distance to its middle along the ray, near[1] = below 0 if the ray misses it"""
    for i in range(LANES):
        tx = s[X, i] - ox
        ty = s[Y, i] - oy
        tz = s[Z, i] - oz
        b = tx * wx + ty * wy + tz * wz
        near[0, i] = b
        near[1, i] = b * b - (tx * tx + ty * ty + tz * tz) + s[RADIUS, i] * s[RADIUS, i]

@njit(inline="always", **FAST)
def nearest(s, near, ox, oy, oz, wx, wy, wz):
    # The root is taken only for the few spheres that are hit: quicker than a vector of 16 roots
    meet(s, near, ox, oy, oz, wx, wy, wz)
    best, which = 1e30, -1
    for i in range(SPHERES):
        d = near[1, i]
        if d >= 0.0:
            b = near[0, i]
            q = sqrt(d)
            t = b - q
            if not t > 0.0001:
                t = b + q
            if t > 0.0001 and t < best:
                best, which = t, i
    return best, which

@njit(inline="always", **FAST)
def in_shadow(s, near, ox, oy, oz, wx, wy, wz):
    meet(s, near, ox, oy, oz, wx, wy, wz)
    for i in range(SPHERES):
        d = near[1, i]
        if d >= 0.0 and near[0, i] + sqrt(d) > 0.0001:
            return True
    return False

@njit(**FAST)
def picture(s, lx, ly, lz, w, h, bounces):
    near = np.empty((2, LANES))
    red = green = blue = 0.0
    for y in range(h):
        for x in range(w):
            wx = (x - w / 2) / h
            wy = (h / 2 - y) / h
            wz = -1.0
            k = 1.0 / sqrt(wx * wx + wy * wy + wz * wz)
            wx *= k; wy *= k; wz *= k
            ox, oy, oz = 0.0, 0.3, 1.0
            # The recursion of the original as a loop: "part" is how much of the ray's color still counts
            part = 1.0
            for depth in range(bounces, -1, -1):
                t, i = nearest(s, near, ox, oy, oz, wx, wy, wz)
                if i < 0:
                    k = 0.5 * (wy + 1.0)
                    red += part * ((1.0 - k) + 0.5 * k)
                    green += part * ((1.0 - k) + 0.7 * k)
                    blue += part * ((1.0 - k) + k)
                    break
                px = ox + wx * t; py = oy + wy * t; pz = oz + wz * t
                nx = px - s[X, i]; ny = py - s[Y, i]; nz = pz - s[Z, i]
                k = 1.0 / sqrt(nx * nx + ny * ny + nz * nz)
                nx *= k; ny *= k; nz *= k
                tx = lx - px; ty = ly - py; tz = lz - pz
                k = 1.0 / sqrt(tx * tx + ty * ty + tz * tz)
                tx *= k; ty *= k; tz *= k
                shade = 0.1
                if not in_shadow(s, near, px, py, pz, tx, ty, tz):
                    shade += max(0.0, nx * tx + ny * ty + nz * tz) * 0.9
                mirror = s[MIRROR, i]
                again = depth > 0 and mirror > 0.0
                k = part * shade
                if again:
                    k *= 1.0 - mirror
                red += k * s[RED, i]; green += k * s[GREEN, i]; blue += k * s[BLUE, i]
                if not again:
                    break
                part *= mirror
                k = 2.0 * (nx * wx + ny * wy + nz * wz)
                wx -= nx * k; wy -= ny * k; wz -= nz * k
                ox, oy, oz = px, py, pz
    return red, green, blue

def scene():
    s = np.zeros((8, LANES))
    s[:, 0] = (0.0, -1000.5, -1.0, 1000.0, 0.5, 0.5, 0.5, 0.1)
    for i in range(12):
        s[:, i + 1] = (float(i % 4) - 1.5, float(i // 4) * 0.7 - 0.1, -2.0 - float(i // 4), 0.4,
                       0.2 + 0.06 * i, 0.9 - 0.05 * i, 0.4, 0.3)
    s[Y, SPHERES:] = 1e6        # the empty ones: far away, without a radius
    return s

def main():
    s = scene()
    t = time.perf_counter()
    picture(s, 5.0, 8.0, 3.0, 8, 4, 3)
    compiled = time.perf_counter() - t
    t = time.perf_counter()
    red, green, blue = picture(s, 5.0, 8.0, 3.0, 800, 450, 3)
    t = time.perf_counter() - t
    print("picture", t, "check", round(red, 3), round(green, 3), round(blue, 3))
    print("compile", compiled)

if __name__ == "__main__":
    main()
