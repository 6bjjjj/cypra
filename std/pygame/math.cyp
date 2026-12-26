# pygame.math: vectors for places, speeds and directions.
#
#     pos += speed * dt
#     to = (target - pos).normalize() if target != pos else Vector2()
#     Vector2(1, 0).rotate(90) == Vector2(0, 1)           # degrees
#
# They are values: `a = b` copies, so changing a leaves b alone (in Python both names are the same vector). The module glm has vectors for shaders.

import math as _m

def clamp(value: float, min: float, max: float) -> float: return min if value < min else max if value > max else value
def lerp(a: float, b: float, weight: float, do_clamp: bool = True) -> float: return a + (b - a) * (clamp(weight, 0.0, 1.0) if do_clamp else weight)
def smoothstep(a: float, b: float, weight: float) -> float:
    t = clamp(weight, 0.0, 1.0)
    return a + (b - a) * t * t * (3 - 2 * t)
def invlerp(a: float, b: float, value: float) -> float: return (value - a) / (b - a)
def remap(i_min: float, i_max: float, o_min: float, o_max: float, value: float) -> float: return o_min + (value - i_min) * (o_max - o_min) / (i_max - i_min)
def _zero() -> Never: raise ValueError("Can't normalize Vector of length zero")

struct Vector2:
    x: float
    y: float
    def __init__(self, x=None, y=None):
        if x is None:
            self.x = 0.0
            self.y = 0.0
        elif y is not None:
            self.x = float(x)
            self.y = float(y)
        elif isinstance(x, (int, float)):
            self.x = float(x)
            self.y = float(x)
        else:
            self.x = float(x[0])
            self.y = float(x[1])
    def __repr__(self) -> str: return f"<Vector2({self.x}, {self.y})>"
    def __str__(self) -> str: return f"[{self.x}, {self.y}]"
    def __len__(self) -> int: return 2
    def __iter__(self) -> Iterator[float]:
        yield self.x
        yield self.y
    def __getitem__(self, i: int) -> float: return [self.x, self.y][i]
    def __setitem__(self, i: int, v: float):
        k = i + 2 if i < 0 else i
        if k == 0: self.x = v
        elif k == 1: self.y = v
        else: raise IndexError("invalid vector index")
    def __bool__(self) -> bool: return self.x != 0 or self.y != 0
    # The other side may be a tuple or list. Equal: closer than a millionth
    def __eq__(self, o) -> bool:
        v = Vector2(o)
        return abs(self.x - v.x) < 1e-6 and abs(self.y - v.y) < 1e-6
    def __hash__(self) -> int: return hash((self.x, self.y))
    def __add__(self, o) -> Vector2:
        v = Vector2(o)
        return Vector2(self.x + v.x, self.y + v.y)
    def __sub__(self, o) -> Vector2:
        v = Vector2(o)
        return Vector2(self.x - v.x, self.y - v.y)
    def __radd__(self, o) -> Vector2: return Vector2(o) + self
    def __rsub__(self, o) -> Vector2: return Vector2(o) - self
    # With a number: longer; with a vector: the dot product
    def __mul__(self, o):
        if isinstance(o, (int, float)): return Vector2(self.x * o, self.y * o)
        else: return self.dot(o)
    def __rmul__(self, o: float) -> Vector2: return Vector2(self.x * o, self.y * o)
    def __truediv__(self, o: float) -> Vector2: return Vector2(self.x / o, self.y / o)
    def __floordiv__(self, o: float) -> Vector2: return Vector2(self.x // o, self.y // o)
    def __neg__(self) -> Vector2: return Vector2(-self.x, -self.y)
    def __pos__(self) -> Vector2: return self
    def copy(self) -> Vector2: return self
    def update(self, x=None, y=None): self = Vector2(x, y)
    def dot(self, o) -> float:
        v = Vector2(o)
        return self.x * v.x + self.y * v.y
    def length_squared(self) -> float: return self.x * self.x + self.y * self.y
    def length(self) -> float: return _m.sqrt(self.length_squared())
    def magnitude(self) -> float: return self.length()
    def magnitude_squared(self) -> float: return self.length_squared()
    def distance_to(self, o) -> float: return (self - o).length()
    def distance_squared_to(self, o) -> float: return (self - o).length_squared()
    # The same direction with length 1. ValueError for a vector without length
    def normalize(self) -> Vector2:
        n = self.length()
        if n == 0: _zero()
        return self / n
    def normalize_ip(self): self = self.normalize()
    def is_normalized(self) -> bool: return abs(self.length_squared() - 1) < 1e-6
    def scale_to_length(self, length: float): self = self.normalize() * length
    def lerp(self, o, t: float) -> Vector2:
        if t < 0 or t > 1: raise ValueError("Argument 2 must be in range [0, 1]")
        return self + (Vector2(o) - self) * t
    # Towards another one, by at most this distance
    def move_towards(self, target, max_distance: float) -> Vector2:
        d = Vector2(target) - self
        n = d.length()
        return Vector2(target) if n <= max_distance or n == 0 else self + d * (max_distance / n)
    def move_towards_ip(self, target, max_distance: float): self = self.move_towards(target, max_distance)
    def clamp_magnitude(self, max_length: float, min_length: float = 0.0) -> Vector2:
        n = self.length()
        return self * (max_length / n) if n > max_length else self * (min_length / n) if 0 < n < min_length else self
    # The part along another vector, and the mirror image at a wall with this normal
    def project(self, o) -> Vector2:
        v = Vector2(o)
        return v * (self.dot(v) / v.length_squared())
    def reflect(self, normal) -> Vector2:
        n = Vector2(normal).normalize()
        return self - n * (2 * self.dot(n))
    def reflect_ip(self, normal): self = self.reflect(normal)
    def elementwise(self) -> Vector2: return self
    def cross(self, o) -> float:
        v = Vector2(o)
        return self.x * v.y - self.y * v.x
    # Degrees; from the x axis towards the y axis, which is clockwise on the screen
    def rotate(self, angle: float) -> Vector2: return self.rotate_rad(_m.radians(angle % 360))
    def rotate_ip(self, angle: float): self = self.rotate(angle)
    def rotate_rad(self, angle: float) -> Vector2:
        s, c = _m.sin(angle), _m.cos(angle)
        return Vector2(self.x * c - self.y * s, self.x * s + self.y * c)
    def angle_to(self, o) -> float:
        v = Vector2(o)
        return _m.degrees(_m.atan2(v.y, v.x) - _m.atan2(self.y, self.x))
    def as_polar(self) -> (float, float): return (self.length(), _m.degrees(_m.atan2(self.y, self.x)))
    def from_polar(self, polar: (float, float)): self = Vector2(polar[0] * _m.cos(_m.radians(polar[1])), polar[0] * _m.sin(_m.radians(polar[1])))
    @property
    def angle(self) -> float: return _m.degrees(_m.atan2(self.y, self.x))
    @property
    def yx(self) -> Vector2: return Vector2(self.y, self.x)

struct Vector3:
    x: float
    y: float
    z: float
    def __init__(self, x=None, y=None, z=None):
        if x is None:
            self.x = 0.0
            self.y = 0.0
            self.z = 0.0
        elif y is not None:
            self.x = float(x)
            self.y = float(y)
            self.z = 0.0 if z is None else float(z)
        elif isinstance(x, (int, float)):
            self.x = float(x)
            self.y = float(x)
            self.z = float(x)
        else:
            self.x = float(x[0])
            self.y = float(x[1])
            self.z = float(x[2])
    def __repr__(self) -> str: return f"<Vector3({self.x}, {self.y}, {self.z})>"
    def __str__(self) -> str: return f"[{self.x}, {self.y}, {self.z}]"
    def __len__(self) -> int: return 3
    def __iter__(self) -> Iterator[float]:
        yield self.x
        yield self.y
        yield self.z
    def __getitem__(self, i: int) -> float: return [self.x, self.y, self.z][i]
    def __setitem__(self, i: int, v: float):
        k = i + 3 if i < 0 else i
        if k == 0: self.x = v
        elif k == 1: self.y = v
        elif k == 2: self.z = v
        else: raise IndexError("invalid vector index")
    def __bool__(self) -> bool: return self.x != 0 or self.y != 0 or self.z != 0
    # The other side may be a tuple or list. Equal: closer than a millionth
    def __eq__(self, o) -> bool:
        v = Vector3(o)
        return abs(self.x - v.x) < 1e-6 and abs(self.y - v.y) < 1e-6 and abs(self.z - v.z) < 1e-6
    def __hash__(self) -> int: return hash((self.x, self.y, self.z))
    def __add__(self, o) -> Vector3:
        v = Vector3(o)
        return Vector3(self.x + v.x, self.y + v.y, self.z + v.z)
    def __sub__(self, o) -> Vector3:
        v = Vector3(o)
        return Vector3(self.x - v.x, self.y - v.y, self.z - v.z)
    def __radd__(self, o) -> Vector3: return Vector3(o) + self
    def __rsub__(self, o) -> Vector3: return Vector3(o) - self
    # With a number: longer; with a vector: the dot product
    def __mul__(self, o):
        if isinstance(o, (int, float)): return Vector3(self.x * o, self.y * o, self.z * o)
        else: return self.dot(o)
    def __rmul__(self, o: float) -> Vector3: return Vector3(self.x * o, self.y * o, self.z * o)
    def __truediv__(self, o: float) -> Vector3: return Vector3(self.x / o, self.y / o, self.z / o)
    def __floordiv__(self, o: float) -> Vector3: return Vector3(self.x // o, self.y // o, self.z // o)
    def __neg__(self) -> Vector3: return Vector3(-self.x, -self.y, -self.z)
    def __pos__(self) -> Vector3: return self
    def copy(self) -> Vector3: return self
    def update(self, x=None, y=None, z=None): self = Vector3(x, y, z)
    def dot(self, o) -> float:
        v = Vector3(o)
        return self.x * v.x + self.y * v.y + self.z * v.z
    def length_squared(self) -> float: return self.x * self.x + self.y * self.y + self.z * self.z
    def length(self) -> float: return _m.sqrt(self.length_squared())
    def magnitude(self) -> float: return self.length()
    def magnitude_squared(self) -> float: return self.length_squared()
    def distance_to(self, o) -> float: return (self - o).length()
    def distance_squared_to(self, o) -> float: return (self - o).length_squared()
    # The same direction with length 1. ValueError for a vector without length
    def normalize(self) -> Vector3:
        n = self.length()
        if n == 0: _zero()
        return self / n
    def normalize_ip(self): self = self.normalize()
    def is_normalized(self) -> bool: return abs(self.length_squared() - 1) < 1e-6
    def scale_to_length(self, length: float): self = self.normalize() * length
    def lerp(self, o, t: float) -> Vector3:
        if t < 0 or t > 1: raise ValueError("Argument 2 must be in range [0, 1]")
        return self + (Vector3(o) - self) * t
    # Towards another one, by at most this distance
    def move_towards(self, target, max_distance: float) -> Vector3:
        d = Vector3(target) - self
        n = d.length()
        return Vector3(target) if n <= max_distance or n == 0 else self + d * (max_distance / n)
    def move_towards_ip(self, target, max_distance: float): self = self.move_towards(target, max_distance)
    def clamp_magnitude(self, max_length: float, min_length: float = 0.0) -> Vector3:
        n = self.length()
        return self * (max_length / n) if n > max_length else self * (min_length / n) if 0 < n < min_length else self
    # The part along another vector, and the mirror image at a wall with this normal
    def project(self, o) -> Vector3:
        v = Vector3(o)
        return v * (self.dot(v) / v.length_squared())
    def reflect(self, normal) -> Vector3:
        n = Vector3(normal).normalize()
        return self - n * (2 * self.dot(n))
    def reflect_ip(self, normal): self = self.reflect(normal)
    def elementwise(self) -> Vector3: return self
    def cross(self, o) -> Vector3:
        v = Vector3(o)
        return Vector3(self.y * v.z - self.z * v.y, self.z * v.x - self.x * v.z, self.x * v.y - self.y * v.x)
    # Degrees around an axis
    def rotate(self, angle: float, axis) -> Vector3:
        a = Vector3(axis).normalize()
        r = _m.radians(angle % 360)
        s, c = _m.sin(r), _m.cos(r)
        return self * c + a.cross(self) * s + a * (a.dot(self) * (1 - c))
    def rotate_ip(self, angle: float, axis): self = self.rotate(angle, axis)
    def rotate_x(self, angle: float) -> Vector3: return self.rotate(angle, (1, 0, 0))
    def rotate_y(self, angle: float) -> Vector3: return self.rotate(angle, (0, 1, 0))
    def rotate_z(self, angle: float) -> Vector3: return self.rotate(angle, (0, 0, 1))
    def angle_to(self, o) -> float:
        v = Vector3(o)
        return _m.degrees(_m.acos(clamp(self.dot(v) / _m.sqrt(self.length_squared() * v.length_squared()), -1.0, 1.0)))
    @property
    def xy(self) -> Vector2: return Vector2(self.x, self.y)
