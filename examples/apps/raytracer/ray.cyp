# A small ray tracer: spheres, a checkered floor, shadows, mirrors, glass and anti-aliasing, on all processor cores.
#
#   cypra run ray.cyp                       a preview in the terminal
#   cypra run ray.cyp 1280 picture.ppm      a picture of 1280 x 720 pixels
#   cypra test ray.cyp                      the tests at the end of this file
#
# Vec, Material and Hit are structs: values without an allocation. Shapes are classes with a common method hit().
import math
import sys
import time

struct Vec:
    x: float
    y: float
    z: float
    def __add__(self, o): return Vec(self.x + o.x, self.y + o.y, self.z + o.z)
    def __sub__(self, o): return Vec(self.x - o.x, self.y - o.y, self.z - o.z)
    def __mul__(self, k): return Vec(self.x * k, self.y * k, self.z * k)
    def __neg__(self): return Vec(-self.x, -self.y, -self.z)
    def dot(self, o): return self.x * o.x + self.y * o.y + self.z * o.z
    def tint(self, o): return Vec(self.x * o.x, self.y * o.y, self.z * o.z)
    def length(self): return math.sqrt(self.dot(self))
    def unit(self): return self * (1 / self.length())
    def reflect(self, n): return self - n * (2 * self.dot(n))

struct Material:
    color: Vec
    shine: float = 0.0
    mirror: float = 0.0
    glass: float = 0.0          # refraction index, 0 for opaque

struct Hit:
    t: float
    point: Vec
    normal: Vec
    material: Material

# Anything a ray can meet. hit() gives the nearest point in front of the origin; d has length 1.
class Shape:
    def hit(self, origin: Vec, d: Vec) -> Hit?: return None

class Sphere(Shape):
    center: Vec
    radius: float
    material: Material

    def hit(self, origin: Vec, d: Vec) -> Hit?:
        oc = origin - self.center
        b = oc.dot(d)
        c = oc.dot(oc) - self.radius * self.radius
        disc = b * b - c
        if disc < 0:
            return None
        root = math.sqrt(disc)
        for t in (-b - root, -b + root):
            if t > 1e-6:
                p = origin + d * t
                return Hit(t, p, (p - self.center) * (1 / self.radius), self.material)
        return None

class Floor(Shape):
    height: float
    light: Material
    dark: Material

    def hit(self, origin: Vec, d: Vec) -> Hit?:
        if abs(d.y) < 1e-9:
            return None
        t = (self.height - origin.y) / d.y
        if t < 1e-6:
            return None
        p = origin + d * t
        if abs(p.x) > 20 or abs(p.z) > 40:
            return None
        odd = (math.floor(p.x) + math.floor(p.z)) % 2 == 1
        return Hit(t, p, Vec(0, 1, 0), self.dark if odd else self.light)

BLACK = Vec(0, 0, 0)
WHITE = Vec(1, 1, 1)
LIGHTS = [(Vec(-6, 9, -4), 0.8), (Vec(7, 5, -6), 0.35)]

class Scene:
    shapes: list[Shape]

    def nearest(self, origin, d):
        best = None
        for s in self.shapes:
            h = s.hit(origin, d)
            if h is not None and (best is None or h.t < best.t):
                best = h
        return best

    def sky(self, d):
        k = 0.5 * (d.y + 1)
        return WHITE * (1 - k) + Vec(0.4, 0.6, 1.0) * k

    # The colour seen from origin in direction d. Mirrors and glass follow the ray up to 5 times.
    def trace(self, origin: Vec, d: Vec, depth: int = 0) -> Vec:
        h = self.nearest(origin, d)
        if h is None:
            return self.sky(d)
        m = h.material
        n = h.normal
        color = m.color * 0.12
        for pos, power in LIGHTS:
            to_light = pos - h.point
            dist = to_light.length()
            l = to_light * (1 / dist)
            facing = n.dot(l)
            if facing <= 0:
                continue
            block = self.nearest(h.point + n * 1e-4, l)
            if block is not None and block.t < dist and block.material.glass == 0:
                continue
            color = color + m.color * (facing * power)
            if m.shine > 0:
                spec = max(0.0, (-l).reflect(n).dot(-d))
                color = color + WHITE * (spec ** m.shine * power)
        if depth < 5:
            if m.mirror > 0:
                r = self.trace(h.point + n * 1e-4, d.reflect(n), depth + 1)
                color = color * (1 - m.mirror) + r * m.mirror
            if m.glass > 0:
                color = color * 0.1 + self.refract(h, d, depth).tint(m.color) * 0.9
        return color

    # Snell's law, or a reflection where the light cannot leave the glass
    def refract(self, h, d, depth):
        n, eta = (h.normal, 1 / h.material.glass) if d.dot(h.normal) < 0 else (-h.normal, h.material.glass)
        cos = -d.dot(n)
        k = 1 - eta * eta * (1 - cos * cos)
        if k < 0:
            return self.trace(h.point + n * 1e-4, d.reflect(n), depth + 1)
        t = d * eta + n * (eta * cos - math.sqrt(k))
        return self.trace(h.point - n * 1e-4, t.unit(), depth + 1)

def build_scene():
    shapes = [
        Floor(-1, Material(Vec(0.9, 0.9, 0.85)), Material(Vec(0.25, 0.3, 0.35), mirror=0.15)),
        Sphere(Vec(0, 0, 6), 1, Material(Vec(0.9, 0.2, 0.2), shine=50.0, mirror=0.2)),
        Sphere(Vec(-2.2, 0.2, 7), 1.2, Material(Vec(0.9, 0.9, 0.9), shine=200.0, mirror=0.8)),
        Sphere(Vec(1.6, -0.3, 4.2), 0.7, Material(Vec(0.95, 1, 0.95), shine=100.0, glass=1.5)),
    ]
    for i in range(8):
        a = i * math.pi / 4
        hue = Vec(0.5 + 0.5 * math.cos(a), 0.5 + 0.5 * math.cos(a + 2.1), 0.5 + 0.5 * math.cos(a + 4.2))
        shapes.append(Sphere(Vec(3.2 * math.cos(a), -0.75, 6 + 3.2 * math.sin(a)), 0.25, Material(hue, shine=20.0)))
    return Scene(shapes)

def render_row(scene, y, width, height, samples):
    eye = Vec(0, 0.8, -1)
    row = []
    for x in range(width):
        c = BLACK
        for i in range(samples):
            u = (x + (i % 2) * 0.5 + 0.25 - width / 2) / width * 1.6
            v = (height / 2 - y - (i // 2) * 0.5 - 0.25) / width * 1.6
            c = c + scene.trace(eye, Vec(u, v - 0.05, 1).unit())
        row.append(c * (1 / samples))
    return row

# The rows do not depend on each other, so they are computed on all cores. The compiler checks that this is safe.
def render(scene, width, height, samples=4):
    return parallel [render_row(scene, y, width, height, samples) for y in range(height)]

def to_byte(x): return u8(255 * min(1.0, max(0.0, x)) ** (1 / 2.2) + 0.5)

# The binary form of the PPM format, which most picture viewers open
def write_ppm(path, pixels):
    with open(path, "wb") as f:
        f.write_bytes(f"P6\n{len(pixels[0])} {len(pixels)}\n255\n".encode())
        for row in pixels:
            f.write_bytes([to_byte(v) for c in row for v in (c.x, c.y, c.z)])

def ascii_art(pixels, cols):
    ramp = " .:-=+*#%@"
    step = max(1, len(pixels[0]) // cols)
    lines = []
    for y in range(0, len(pixels), step * 2):
        line = ""
        for x in range(0, len(pixels[0]), step):
            c = pixels[y][x]
            lum = 0.3 * c.x + 0.6 * c.y + 0.1 * c.z
            line += ramp[min(9, int(lum * 10))]
        lines.append(line.rstrip())
    return "\n".join(lines)

def main():
    try:
        width = int(sys.argv[1]) if len(sys.argv) > 1 else 152
        if width < 16: raise ValueError("too small")
    except ValueError:
        sys.exit("usage: ray [width [output.ppm]], with a width of at least 16")
    height = width * 9 // 16
    start = time.perf_counter()
    pixels = render(build_scene(), width, height)
    seconds = time.perf_counter() - start
    if len(sys.argv) > 2:
        try: write_ppm(sys.argv[2], pixels)
        except OSError as e: sys.exit(f"ray: {e}")
    else:
        print(ascii_art(pixels, 76))
    print(f"{width} x {height} pixels in {seconds:.2f} s")

test "vectors":
    a = Vec(3, 4, 0)
    assert a.length() == 5.0 and abs(a.unit().length() - 1) < 1e-12 and a.dot(Vec(1, 1, 1)) == 7.0
    assert Vec(1, -1, 0).reflect(Vec(0, 1, 0)) == Vec(1, 1, 0) and -a + a == BLACK

test "shapes":
    s = Sphere(Vec(0, 0, 5), 1, Material(WHITE))
    h = s.hit(BLACK, Vec(0, 0, 1))
    assert h is not None and h.t == 4.0 and h.normal == Vec(0, 0, -1)
    assert s.hit(BLACK, Vec(0, 1, 0)) is None and s.hit(Vec(0, 0, 9), Vec(0, 0, 1)) is None
    inside = s.hit(Vec(0, 0, 5), Vec(0, 0, 1))
    assert inside is not None and inside.t == 1.0
    assert Floor(-1, Material(WHITE), Material(BLACK)).hit(BLACK, Vec(1, 0, 0)) is None

test "picture":
    pixels = render(build_scene(), 32, 18)
    assert len(pixels) == 18 and len(pixels[0]) == 32 and to_byte(0.0) == 0 and to_byte(7.0) == 255
    assert pixels[0][16].z > pixels[0][16].x and pixels[9][16].x > pixels[9][16].z       # blue sky, red sphere
