# The vectors of glm.cyp, and the functions that work on them component by component: abs, sin, min, mix ...
#
# There is a struct for every size and type of number, because a struct has no base class. The text between the marks is written by
# tools/glm_vectors.py: change it there. The functions behind it are templates that ask with hasattr(v, "z") how many components a vector has.

import bits
extern "glm.h" def sqrtf(x: f32) -> f32 threadsafe
extern "glm.h" def sinf(x: f32) -> f32 threadsafe
extern "glm.h" def cosf(x: f32) -> f32 threadsafe
extern "glm.h" def tanf(x: f32) -> f32 threadsafe
extern "glm.h" def asinf(x: f32) -> f32 threadsafe
extern "glm.h" def acosf(x: f32) -> f32 threadsafe
extern "glm.h" def atanf(x: f32) -> f32 threadsafe
extern "glm.h" def atan2f(y: f32, x: f32) -> f32 threadsafe
extern "glm.h" def sinhf(x: f32) -> f32 threadsafe
extern "glm.h" def coshf(x: f32) -> f32 threadsafe
extern "glm.h" def tanhf(x: f32) -> f32 threadsafe
extern "glm.h" def expf(x: f32) -> f32 threadsafe
extern "glm.h" def exp2f(x: f32) -> f32 threadsafe
extern "glm.h" def logf(x: f32) -> f32 threadsafe
extern "glm.h" def log2f(x: f32) -> f32 threadsafe
extern "glm.h" def powf(x: f32, y: f32) -> f32 threadsafe
extern "glm.h" def glb_floorf(x: f32) -> f32 threadsafe
extern "glm.h" def glb_roundf(x: f32) -> f32 threadsafe
extern "glm.h" def glb_evenf(x: f32) -> f32 threadsafe
extern "glm.h" def __builtin_sqrt(x: float) -> float threadsafe
extern "glm.h" def __builtin_sin(x: float) -> float threadsafe
extern "glm.h" def __builtin_cos(x: float) -> float threadsafe
extern "glm.h" def __builtin_tan(x: float) -> float threadsafe
extern "glm.h" def __builtin_asin(x: float) -> float threadsafe
extern "glm.h" def __builtin_acos(x: float) -> float threadsafe
extern "glm.h" def __builtin_atan(x: float) -> float threadsafe
extern "glm.h" def __builtin_atan2(y: float, x: float) -> float threadsafe
extern "glm.h" def __builtin_sinh(x: float) -> float threadsafe
extern "glm.h" def __builtin_cosh(x: float) -> float threadsafe
extern "glm.h" def __builtin_tanh(x: float) -> float threadsafe
extern "glm.h" def __builtin_exp(x: float) -> float threadsafe
extern "glm.h" def __builtin_exp2(x: float) -> float threadsafe
extern "glm.h" def __builtin_log(x: float) -> float threadsafe
extern "glm.h" def __builtin_log2(x: float) -> float threadsafe
extern "glm.h" def __builtin_pow(x: float, y: float) -> float threadsafe
extern "glm.h" def __builtin_floor(x: float) -> float threadsafe
extern "glm.h" def __builtin_round(x: float) -> float threadsafe
extern "glm.h" def __builtin_rint(x: float) -> float threadsafe


# ---- begin of the vectors
struct vec2:
    x: f32
    y: f32
    def __init__(self, x=None, y=None):
        if y is not None: self.x, self.y = f32(x), f32(y)
        elif x is not None: self.x, self.y = two(f32(0), x)
        else: self.x, self.y = f32(0), f32(0)
    @property
    def yx(self) -> vec2: return vec2(self.y, self.x)
    def _new(self, x, y) -> vec2: return vec2(x, y)
    @inline
    def __add__(self, o) -> vec2:
        b = same(self, o)
        return vec2(self.x + b.x, self.y + b.y)
    @inline
    def __sub__(self, o) -> vec2:
        b = same(self, o)
        return vec2(self.x - b.x, self.y - b.y)
    @inline
    def __mul__(self, o) -> vec2:
        if hasattr(o, "_left"): return o._left(self)      # a matrix or a quaternion
        else:
            b = same(self, o)
            return vec2(self.x * b.x, self.y * b.y)
    @inline
    def __truediv__(self, o) -> vec2:
        b = same(self, o)
        return vec2(self.x / b.x, self.y / b.y)
    def __floordiv__(self, o) -> vec2: return both(FloorDiv(), self, same(self, o))
    def __mod__(self, o) -> vec2: return both(Mod(), self, same(self, o))
    def __pow__(self, o) -> vec2: return both(Pow(), self, same(self, o))
    def __radd__(self, o) -> vec2: return same(self, o) + self
    def __rsub__(self, o) -> vec2: return same(self, o) - self
    def __rmul__(self, o) -> vec2: return same(self, o) * self
    def __rtruediv__(self, o) -> vec2: return same(self, o) / self
    def __neg__(self) -> vec2: return vec2(-self.x, -self.y)
    def __pos__(self) -> vec2: return self
    def __abs__(self) -> vec2: return abs(self)
    def __len__(self) -> int: return 2
    def __getitem__(self, i: int) -> f32: return pick(self, i)
    def __setitem__(self, i: int, v): self.x, self.y = placed((self.x, self.y), i, scalar(self.x, v))
    def __iter__(self):
        yield self.x
        yield self.y
    def __repr__(self) -> str: return shown("vec2", self.to_list(), 0)
    def __str__(self) -> str: return shown("vec2", self.to_list(), 12)
    def to_list(self) -> list[f32]: return [self.x, self.y]
    def to_tuple(self) -> (f32, f32): return (self.x, self.y)
    def to_bytes(self) -> bytes: return to_bytes(self.to_list())

struct vec3:
    x: f32
    y: f32
    z: f32
    def __init__(self, x=None, y=None, z=None):
        if z is not None: self.x, self.y, self.z = f32(x), f32(y), f32(z)
        elif y is not None: self.x, self.y, self.z = three_of_two(f32(0), x, y)
        elif x is not None: self.x, self.y, self.z = three(f32(0), x)
        else: self.x, self.y, self.z = f32(0), f32(0), f32(0)
    @property
    def r(self) -> f32: return self.x
    @property
    def g(self) -> f32: return self.y
    @property
    def b(self) -> f32: return self.z
    @property
    def xy(self) -> vec2: return vec2(self.x, self.y)
    @property
    def xz(self) -> vec2: return vec2(self.x, self.z)
    @property
    def yz(self) -> vec2: return vec2(self.y, self.z)
    @property
    def zyx(self) -> vec3: return vec3(self.z, self.y, self.x)
    def _new(self, x, y, z) -> vec3: return vec3(x, y, z)
    @inline
    def __add__(self, o) -> vec3:
        b = same(self, o)
        return vec3(self.x + b.x, self.y + b.y, self.z + b.z)
    @inline
    def __sub__(self, o) -> vec3:
        b = same(self, o)
        return vec3(self.x - b.x, self.y - b.y, self.z - b.z)
    @inline
    def __mul__(self, o) -> vec3:
        if hasattr(o, "_left"): return o._left(self)      # a matrix or a quaternion
        else:
            b = same(self, o)
            return vec3(self.x * b.x, self.y * b.y, self.z * b.z)
    @inline
    def __truediv__(self, o) -> vec3:
        b = same(self, o)
        return vec3(self.x / b.x, self.y / b.y, self.z / b.z)
    def __floordiv__(self, o) -> vec3: return both(FloorDiv(), self, same(self, o))
    def __mod__(self, o) -> vec3: return both(Mod(), self, same(self, o))
    def __pow__(self, o) -> vec3: return both(Pow(), self, same(self, o))
    def __radd__(self, o) -> vec3: return same(self, o) + self
    def __rsub__(self, o) -> vec3: return same(self, o) - self
    def __rmul__(self, o) -> vec3: return same(self, o) * self
    def __rtruediv__(self, o) -> vec3: return same(self, o) / self
    def __neg__(self) -> vec3: return vec3(-self.x, -self.y, -self.z)
    def __pos__(self) -> vec3: return self
    def __abs__(self) -> vec3: return abs(self)
    def __len__(self) -> int: return 3
    def __getitem__(self, i: int) -> f32: return pick(self, i)
    def __setitem__(self, i: int, v): self.x, self.y, self.z = placed((self.x, self.y, self.z), i, scalar(self.x, v))
    def __iter__(self):
        yield self.x
        yield self.y
        yield self.z
    def __repr__(self) -> str: return shown("vec3", self.to_list(), 0)
    def __str__(self) -> str: return shown("vec3", self.to_list(), 12)
    def to_list(self) -> list[f32]: return [self.x, self.y, self.z]
    def to_tuple(self) -> (f32, f32, f32): return (self.x, self.y, self.z)
    def to_bytes(self) -> bytes: return to_bytes(self.to_list())

struct vec4:
    x: f32
    y: f32
    z: f32
    w: f32
    def __init__(self, x=None, y=None, z=None, w=None):
        if w is not None: self.x, self.y, self.z, self.w = f32(x), f32(y), f32(z), f32(w)
        elif z is not None: self.x, self.y, self.z, self.w = four_of_three(f32(0), x, y, z)
        elif y is not None: self.x, self.y, self.z, self.w = four_of_two(f32(0), x, y)
        elif x is not None: self.x, self.y, self.z, self.w = four(f32(0), x)
        else: self.x, self.y, self.z, self.w = f32(0), f32(0), f32(0), f32(0)
    @property
    def r(self) -> f32: return self.x
    @property
    def g(self) -> f32: return self.y
    @property
    def b(self) -> f32: return self.z
    @property
    def a(self) -> f32: return self.w
    @property
    def xy(self) -> vec2: return vec2(self.x, self.y)
    @property
    def xz(self) -> vec2: return vec2(self.x, self.z)
    @property
    def zw(self) -> vec2: return vec2(self.z, self.w)
    @property
    def xyz(self) -> vec3: return vec3(self.x, self.y, self.z)
    def _new(self, x, y, z, w) -> vec4: return vec4(x, y, z, w)
    @inline
    def __add__(self, o) -> vec4:
        b = same(self, o)
        return vec4(self.x + b.x, self.y + b.y, self.z + b.z, self.w + b.w)
    @inline
    def __sub__(self, o) -> vec4:
        b = same(self, o)
        return vec4(self.x - b.x, self.y - b.y, self.z - b.z, self.w - b.w)
    @inline
    def __mul__(self, o) -> vec4:
        if hasattr(o, "_left"): return o._left(self)      # a matrix or a quaternion
        else:
            b = same(self, o)
            return vec4(self.x * b.x, self.y * b.y, self.z * b.z, self.w * b.w)
    @inline
    def __truediv__(self, o) -> vec4:
        b = same(self, o)
        return vec4(self.x / b.x, self.y / b.y, self.z / b.z, self.w / b.w)
    def __floordiv__(self, o) -> vec4: return both(FloorDiv(), self, same(self, o))
    def __mod__(self, o) -> vec4: return both(Mod(), self, same(self, o))
    def __pow__(self, o) -> vec4: return both(Pow(), self, same(self, o))
    def __radd__(self, o) -> vec4: return same(self, o) + self
    def __rsub__(self, o) -> vec4: return same(self, o) - self
    def __rmul__(self, o) -> vec4: return same(self, o) * self
    def __rtruediv__(self, o) -> vec4: return same(self, o) / self
    def __neg__(self) -> vec4: return vec4(-self.x, -self.y, -self.z, -self.w)
    def __pos__(self) -> vec4: return self
    def __abs__(self) -> vec4: return abs(self)
    def __len__(self) -> int: return 4
    def __getitem__(self, i: int) -> f32: return pick(self, i)
    def __setitem__(self, i: int, v): self.x, self.y, self.z, self.w = placed((self.x, self.y, self.z, self.w), i, scalar(self.x, v))
    def __iter__(self):
        yield self.x
        yield self.y
        yield self.z
        yield self.w
    def __repr__(self) -> str: return shown("vec4", self.to_list(), 0)
    def __str__(self) -> str: return shown("vec4", self.to_list(), 12)
    def to_list(self) -> list[f32]: return [self.x, self.y, self.z, self.w]
    def to_tuple(self) -> (f32, f32, f32, f32): return (self.x, self.y, self.z, self.w)
    def to_bytes(self) -> bytes: return to_bytes(self.to_list())

struct dvec2:
    x: float
    y: float
    def __init__(self, x=None, y=None):
        if y is not None: self.x, self.y = float(x), float(y)
        elif x is not None: self.x, self.y = two(float(0), x)
        else: self.x, self.y = float(0), float(0)
    @property
    def yx(self) -> dvec2: return dvec2(self.y, self.x)
    def _new(self, x, y) -> dvec2: return dvec2(x, y)
    @inline
    def __add__(self, o) -> dvec2:
        b = same(self, o)
        return dvec2(self.x + b.x, self.y + b.y)
    @inline
    def __sub__(self, o) -> dvec2:
        b = same(self, o)
        return dvec2(self.x - b.x, self.y - b.y)
    @inline
    def __mul__(self, o) -> dvec2:
        b = same(self, o)
        return dvec2(self.x * b.x, self.y * b.y)
    @inline
    def __truediv__(self, o) -> dvec2:
        b = same(self, o)
        return dvec2(self.x / b.x, self.y / b.y)
    def __floordiv__(self, o) -> dvec2: return both(FloorDiv(), self, same(self, o))
    def __mod__(self, o) -> dvec2: return both(Mod(), self, same(self, o))
    def __pow__(self, o) -> dvec2: return both(Pow(), self, same(self, o))
    def __radd__(self, o) -> dvec2: return same(self, o) + self
    def __rsub__(self, o) -> dvec2: return same(self, o) - self
    def __rmul__(self, o) -> dvec2: return same(self, o) * self
    def __rtruediv__(self, o) -> dvec2: return same(self, o) / self
    def __neg__(self) -> dvec2: return dvec2(-self.x, -self.y)
    def __pos__(self) -> dvec2: return self
    def __abs__(self) -> dvec2: return abs(self)
    def __len__(self) -> int: return 2
    def __getitem__(self, i: int) -> float: return pick(self, i)
    def __setitem__(self, i: int, v): self.x, self.y = placed((self.x, self.y), i, scalar(self.x, v))
    def __iter__(self):
        yield self.x
        yield self.y
    def __repr__(self) -> str: return shown("dvec2", self.to_list(), 0)
    def __str__(self) -> str: return shown("dvec2", self.to_list(), 12)
    def to_list(self) -> list[float]: return [self.x, self.y]
    def to_tuple(self) -> (float, float): return (self.x, self.y)
    def to_bytes(self) -> bytes: return to_bytes(self.to_list())

struct dvec3:
    x: float
    y: float
    z: float
    def __init__(self, x=None, y=None, z=None):
        if z is not None: self.x, self.y, self.z = float(x), float(y), float(z)
        elif y is not None: self.x, self.y, self.z = three_of_two(float(0), x, y)
        elif x is not None: self.x, self.y, self.z = three(float(0), x)
        else: self.x, self.y, self.z = float(0), float(0), float(0)
    @property
    def xy(self) -> dvec2: return dvec2(self.x, self.y)
    @property
    def xz(self) -> dvec2: return dvec2(self.x, self.z)
    @property
    def yz(self) -> dvec2: return dvec2(self.y, self.z)
    @property
    def zyx(self) -> dvec3: return dvec3(self.z, self.y, self.x)
    def _new(self, x, y, z) -> dvec3: return dvec3(x, y, z)
    @inline
    def __add__(self, o) -> dvec3:
        b = same(self, o)
        return dvec3(self.x + b.x, self.y + b.y, self.z + b.z)
    @inline
    def __sub__(self, o) -> dvec3:
        b = same(self, o)
        return dvec3(self.x - b.x, self.y - b.y, self.z - b.z)
    @inline
    def __mul__(self, o) -> dvec3:
        b = same(self, o)
        return dvec3(self.x * b.x, self.y * b.y, self.z * b.z)
    @inline
    def __truediv__(self, o) -> dvec3:
        b = same(self, o)
        return dvec3(self.x / b.x, self.y / b.y, self.z / b.z)
    def __floordiv__(self, o) -> dvec3: return both(FloorDiv(), self, same(self, o))
    def __mod__(self, o) -> dvec3: return both(Mod(), self, same(self, o))
    def __pow__(self, o) -> dvec3: return both(Pow(), self, same(self, o))
    def __radd__(self, o) -> dvec3: return same(self, o) + self
    def __rsub__(self, o) -> dvec3: return same(self, o) - self
    def __rmul__(self, o) -> dvec3: return same(self, o) * self
    def __rtruediv__(self, o) -> dvec3: return same(self, o) / self
    def __neg__(self) -> dvec3: return dvec3(-self.x, -self.y, -self.z)
    def __pos__(self) -> dvec3: return self
    def __abs__(self) -> dvec3: return abs(self)
    def __len__(self) -> int: return 3
    def __getitem__(self, i: int) -> float: return pick(self, i)
    def __setitem__(self, i: int, v): self.x, self.y, self.z = placed((self.x, self.y, self.z), i, scalar(self.x, v))
    def __iter__(self):
        yield self.x
        yield self.y
        yield self.z
    def __repr__(self) -> str: return shown("dvec3", self.to_list(), 0)
    def __str__(self) -> str: return shown("dvec3", self.to_list(), 12)
    def to_list(self) -> list[float]: return [self.x, self.y, self.z]
    def to_tuple(self) -> (float, float, float): return (self.x, self.y, self.z)
    def to_bytes(self) -> bytes: return to_bytes(self.to_list())

struct dvec4:
    x: float
    y: float
    z: float
    w: float
    def __init__(self, x=None, y=None, z=None, w=None):
        if w is not None: self.x, self.y, self.z, self.w = float(x), float(y), float(z), float(w)
        elif z is not None: self.x, self.y, self.z, self.w = four_of_three(float(0), x, y, z)
        elif y is not None: self.x, self.y, self.z, self.w = four_of_two(float(0), x, y)
        elif x is not None: self.x, self.y, self.z, self.w = four(float(0), x)
        else: self.x, self.y, self.z, self.w = float(0), float(0), float(0), float(0)
    @property
    def xy(self) -> dvec2: return dvec2(self.x, self.y)
    @property
    def xz(self) -> dvec2: return dvec2(self.x, self.z)
    @property
    def zw(self) -> dvec2: return dvec2(self.z, self.w)
    @property
    def xyz(self) -> dvec3: return dvec3(self.x, self.y, self.z)
    def _new(self, x, y, z, w) -> dvec4: return dvec4(x, y, z, w)
    @inline
    def __add__(self, o) -> dvec4:
        b = same(self, o)
        return dvec4(self.x + b.x, self.y + b.y, self.z + b.z, self.w + b.w)
    @inline
    def __sub__(self, o) -> dvec4:
        b = same(self, o)
        return dvec4(self.x - b.x, self.y - b.y, self.z - b.z, self.w - b.w)
    @inline
    def __mul__(self, o) -> dvec4:
        b = same(self, o)
        return dvec4(self.x * b.x, self.y * b.y, self.z * b.z, self.w * b.w)
    @inline
    def __truediv__(self, o) -> dvec4:
        b = same(self, o)
        return dvec4(self.x / b.x, self.y / b.y, self.z / b.z, self.w / b.w)
    def __floordiv__(self, o) -> dvec4: return both(FloorDiv(), self, same(self, o))
    def __mod__(self, o) -> dvec4: return both(Mod(), self, same(self, o))
    def __pow__(self, o) -> dvec4: return both(Pow(), self, same(self, o))
    def __radd__(self, o) -> dvec4: return same(self, o) + self
    def __rsub__(self, o) -> dvec4: return same(self, o) - self
    def __rmul__(self, o) -> dvec4: return same(self, o) * self
    def __rtruediv__(self, o) -> dvec4: return same(self, o) / self
    def __neg__(self) -> dvec4: return dvec4(-self.x, -self.y, -self.z, -self.w)
    def __pos__(self) -> dvec4: return self
    def __abs__(self) -> dvec4: return abs(self)
    def __len__(self) -> int: return 4
    def __getitem__(self, i: int) -> float: return pick(self, i)
    def __setitem__(self, i: int, v): self.x, self.y, self.z, self.w = placed((self.x, self.y, self.z, self.w), i, scalar(self.x, v))
    def __iter__(self):
        yield self.x
        yield self.y
        yield self.z
        yield self.w
    def __repr__(self) -> str: return shown("dvec4", self.to_list(), 0)
    def __str__(self) -> str: return shown("dvec4", self.to_list(), 12)
    def to_list(self) -> list[float]: return [self.x, self.y, self.z, self.w]
    def to_tuple(self) -> (float, float, float, float): return (self.x, self.y, self.z, self.w)
    def to_bytes(self) -> bytes: return to_bytes(self.to_list())

struct ivec2:
    x: i32
    y: i32
    def __init__(self, x=None, y=None):
        if y is not None: self.x, self.y = i32(x), i32(y)
        elif x is not None: self.x, self.y = two(i32(0), x)
        else: self.x, self.y = i32(0), i32(0)
    @property
    def yx(self) -> ivec2: return ivec2(self.y, self.x)
    def _new(self, x, y) -> ivec2: return ivec2(x, y)
    @inline
    def __add__(self, o) -> ivec2:
        b = same(self, o)
        return ivec2(self.x + b.x, self.y + b.y)
    @inline
    def __sub__(self, o) -> ivec2:
        b = same(self, o)
        return ivec2(self.x - b.x, self.y - b.y)
    @inline
    def __mul__(self, o) -> ivec2:
        b = same(self, o)
        return ivec2(self.x * b.x, self.y * b.y)
    @inline
    def __truediv__(self, o) -> ivec2:
        b = same(self, o)
        return ivec2(cut(self.x, b.x), cut(self.y, b.y))
    def __floordiv__(self, o) -> ivec2: return both(FloorDiv(), self, same(self, o))
    def __mod__(self, o) -> ivec2: return both(Mod(), self, same(self, o))
    def __and__(self, o) -> ivec2: return both(And(), self, same(self, o))
    def __or__(self, o) -> ivec2: return both(Or(), self, same(self, o))
    def __xor__(self, o) -> ivec2: return both(Xor(), self, same(self, o))
    def __lshift__(self, o) -> ivec2: return both(Shl(), self, same(self, o))
    def __rshift__(self, o) -> ivec2: return both(Shr(), self, same(self, o))
    def __radd__(self, o) -> ivec2: return same(self, o) + self
    def __rsub__(self, o) -> ivec2: return same(self, o) - self
    def __rmul__(self, o) -> ivec2: return same(self, o) * self
    def __rtruediv__(self, o) -> ivec2: return same(self, o) / self
    def __neg__(self) -> ivec2: return ivec2(-self.x, -self.y)
    def __invert__(self) -> ivec2: return ivec2(~self.x, ~self.y)
    def __pos__(self) -> ivec2: return self
    def __abs__(self) -> ivec2: return abs(self)
    def __len__(self) -> int: return 2
    def __getitem__(self, i: int) -> i32: return pick(self, i)
    def __setitem__(self, i: int, v): self.x, self.y = placed((self.x, self.y), i, scalar(self.x, v))
    def __iter__(self):
        yield self.x
        yield self.y
    def __repr__(self) -> str: return shown("ivec2", self.to_list(), 0)
    def __str__(self) -> str: return shown("ivec2", self.to_list(), 12)
    def to_list(self) -> list[i32]: return [self.x, self.y]
    def to_tuple(self) -> (i32, i32): return (self.x, self.y)
    def to_bytes(self) -> bytes: return to_bytes(self.to_list())

struct ivec3:
    x: i32
    y: i32
    z: i32
    def __init__(self, x=None, y=None, z=None):
        if z is not None: self.x, self.y, self.z = i32(x), i32(y), i32(z)
        elif y is not None: self.x, self.y, self.z = three_of_two(i32(0), x, y)
        elif x is not None: self.x, self.y, self.z = three(i32(0), x)
        else: self.x, self.y, self.z = i32(0), i32(0), i32(0)
    @property
    def xy(self) -> ivec2: return ivec2(self.x, self.y)
    @property
    def xz(self) -> ivec2: return ivec2(self.x, self.z)
    @property
    def yz(self) -> ivec2: return ivec2(self.y, self.z)
    @property
    def zyx(self) -> ivec3: return ivec3(self.z, self.y, self.x)
    def _new(self, x, y, z) -> ivec3: return ivec3(x, y, z)
    @inline
    def __add__(self, o) -> ivec3:
        b = same(self, o)
        return ivec3(self.x + b.x, self.y + b.y, self.z + b.z)
    @inline
    def __sub__(self, o) -> ivec3:
        b = same(self, o)
        return ivec3(self.x - b.x, self.y - b.y, self.z - b.z)
    @inline
    def __mul__(self, o) -> ivec3:
        b = same(self, o)
        return ivec3(self.x * b.x, self.y * b.y, self.z * b.z)
    @inline
    def __truediv__(self, o) -> ivec3:
        b = same(self, o)
        return ivec3(cut(self.x, b.x), cut(self.y, b.y), cut(self.z, b.z))
    def __floordiv__(self, o) -> ivec3: return both(FloorDiv(), self, same(self, o))
    def __mod__(self, o) -> ivec3: return both(Mod(), self, same(self, o))
    def __and__(self, o) -> ivec3: return both(And(), self, same(self, o))
    def __or__(self, o) -> ivec3: return both(Or(), self, same(self, o))
    def __xor__(self, o) -> ivec3: return both(Xor(), self, same(self, o))
    def __lshift__(self, o) -> ivec3: return both(Shl(), self, same(self, o))
    def __rshift__(self, o) -> ivec3: return both(Shr(), self, same(self, o))
    def __radd__(self, o) -> ivec3: return same(self, o) + self
    def __rsub__(self, o) -> ivec3: return same(self, o) - self
    def __rmul__(self, o) -> ivec3: return same(self, o) * self
    def __rtruediv__(self, o) -> ivec3: return same(self, o) / self
    def __neg__(self) -> ivec3: return ivec3(-self.x, -self.y, -self.z)
    def __invert__(self) -> ivec3: return ivec3(~self.x, ~self.y, ~self.z)
    def __pos__(self) -> ivec3: return self
    def __abs__(self) -> ivec3: return abs(self)
    def __len__(self) -> int: return 3
    def __getitem__(self, i: int) -> i32: return pick(self, i)
    def __setitem__(self, i: int, v): self.x, self.y, self.z = placed((self.x, self.y, self.z), i, scalar(self.x, v))
    def __iter__(self):
        yield self.x
        yield self.y
        yield self.z
    def __repr__(self) -> str: return shown("ivec3", self.to_list(), 0)
    def __str__(self) -> str: return shown("ivec3", self.to_list(), 12)
    def to_list(self) -> list[i32]: return [self.x, self.y, self.z]
    def to_tuple(self) -> (i32, i32, i32): return (self.x, self.y, self.z)
    def to_bytes(self) -> bytes: return to_bytes(self.to_list())

struct ivec4:
    x: i32
    y: i32
    z: i32
    w: i32
    def __init__(self, x=None, y=None, z=None, w=None):
        if w is not None: self.x, self.y, self.z, self.w = i32(x), i32(y), i32(z), i32(w)
        elif z is not None: self.x, self.y, self.z, self.w = four_of_three(i32(0), x, y, z)
        elif y is not None: self.x, self.y, self.z, self.w = four_of_two(i32(0), x, y)
        elif x is not None: self.x, self.y, self.z, self.w = four(i32(0), x)
        else: self.x, self.y, self.z, self.w = i32(0), i32(0), i32(0), i32(0)
    @property
    def xy(self) -> ivec2: return ivec2(self.x, self.y)
    @property
    def xz(self) -> ivec2: return ivec2(self.x, self.z)
    @property
    def zw(self) -> ivec2: return ivec2(self.z, self.w)
    @property
    def xyz(self) -> ivec3: return ivec3(self.x, self.y, self.z)
    def _new(self, x, y, z, w) -> ivec4: return ivec4(x, y, z, w)
    @inline
    def __add__(self, o) -> ivec4:
        b = same(self, o)
        return ivec4(self.x + b.x, self.y + b.y, self.z + b.z, self.w + b.w)
    @inline
    def __sub__(self, o) -> ivec4:
        b = same(self, o)
        return ivec4(self.x - b.x, self.y - b.y, self.z - b.z, self.w - b.w)
    @inline
    def __mul__(self, o) -> ivec4:
        b = same(self, o)
        return ivec4(self.x * b.x, self.y * b.y, self.z * b.z, self.w * b.w)
    @inline
    def __truediv__(self, o) -> ivec4:
        b = same(self, o)
        return ivec4(cut(self.x, b.x), cut(self.y, b.y), cut(self.z, b.z), cut(self.w, b.w))
    def __floordiv__(self, o) -> ivec4: return both(FloorDiv(), self, same(self, o))
    def __mod__(self, o) -> ivec4: return both(Mod(), self, same(self, o))
    def __and__(self, o) -> ivec4: return both(And(), self, same(self, o))
    def __or__(self, o) -> ivec4: return both(Or(), self, same(self, o))
    def __xor__(self, o) -> ivec4: return both(Xor(), self, same(self, o))
    def __lshift__(self, o) -> ivec4: return both(Shl(), self, same(self, o))
    def __rshift__(self, o) -> ivec4: return both(Shr(), self, same(self, o))
    def __radd__(self, o) -> ivec4: return same(self, o) + self
    def __rsub__(self, o) -> ivec4: return same(self, o) - self
    def __rmul__(self, o) -> ivec4: return same(self, o) * self
    def __rtruediv__(self, o) -> ivec4: return same(self, o) / self
    def __neg__(self) -> ivec4: return ivec4(-self.x, -self.y, -self.z, -self.w)
    def __invert__(self) -> ivec4: return ivec4(~self.x, ~self.y, ~self.z, ~self.w)
    def __pos__(self) -> ivec4: return self
    def __abs__(self) -> ivec4: return abs(self)
    def __len__(self) -> int: return 4
    def __getitem__(self, i: int) -> i32: return pick(self, i)
    def __setitem__(self, i: int, v): self.x, self.y, self.z, self.w = placed((self.x, self.y, self.z, self.w), i, scalar(self.x, v))
    def __iter__(self):
        yield self.x
        yield self.y
        yield self.z
        yield self.w
    def __repr__(self) -> str: return shown("ivec4", self.to_list(), 0)
    def __str__(self) -> str: return shown("ivec4", self.to_list(), 12)
    def to_list(self) -> list[i32]: return [self.x, self.y, self.z, self.w]
    def to_tuple(self) -> (i32, i32, i32, i32): return (self.x, self.y, self.z, self.w)
    def to_bytes(self) -> bytes: return to_bytes(self.to_list())

struct uvec2:
    x: u32
    y: u32
    def __init__(self, x=None, y=None):
        if y is not None: self.x, self.y = u32(x), u32(y)
        elif x is not None: self.x, self.y = two(u32(0), x)
        else: self.x, self.y = u32(0), u32(0)
    @property
    def yx(self) -> uvec2: return uvec2(self.y, self.x)
    def _new(self, x, y) -> uvec2: return uvec2(x, y)
    @inline
    def __add__(self, o) -> uvec2:
        b = same(self, o)
        return uvec2(self.x + b.x, self.y + b.y)
    @inline
    def __sub__(self, o) -> uvec2:
        b = same(self, o)
        return uvec2(self.x - b.x, self.y - b.y)
    @inline
    def __mul__(self, o) -> uvec2:
        b = same(self, o)
        return uvec2(self.x * b.x, self.y * b.y)
    @inline
    def __truediv__(self, o) -> uvec2:
        b = same(self, o)
        return uvec2(cut(self.x, b.x), cut(self.y, b.y))
    def __floordiv__(self, o) -> uvec2: return both(FloorDiv(), self, same(self, o))
    def __mod__(self, o) -> uvec2: return both(Mod(), self, same(self, o))
    def __and__(self, o) -> uvec2: return both(And(), self, same(self, o))
    def __or__(self, o) -> uvec2: return both(Or(), self, same(self, o))
    def __xor__(self, o) -> uvec2: return both(Xor(), self, same(self, o))
    def __lshift__(self, o) -> uvec2: return both(Shl(), self, same(self, o))
    def __rshift__(self, o) -> uvec2: return both(Shr(), self, same(self, o))
    def __radd__(self, o) -> uvec2: return same(self, o) + self
    def __rsub__(self, o) -> uvec2: return same(self, o) - self
    def __rmul__(self, o) -> uvec2: return same(self, o) * self
    def __rtruediv__(self, o) -> uvec2: return same(self, o) / self
    def __invert__(self) -> uvec2: return uvec2(~self.x, ~self.y)
    def __pos__(self) -> uvec2: return self
    def __abs__(self) -> uvec2: return abs(self)
    def __len__(self) -> int: return 2
    def __getitem__(self, i: int) -> u32: return pick(self, i)
    def __setitem__(self, i: int, v): self.x, self.y = placed((self.x, self.y), i, scalar(self.x, v))
    def __iter__(self):
        yield self.x
        yield self.y
    def __repr__(self) -> str: return shown("uvec2", self.to_list(), 0)
    def __str__(self) -> str: return shown("uvec2", self.to_list(), 12)
    def to_list(self) -> list[u32]: return [self.x, self.y]
    def to_tuple(self) -> (u32, u32): return (self.x, self.y)
    def to_bytes(self) -> bytes: return to_bytes(self.to_list())

struct uvec3:
    x: u32
    y: u32
    z: u32
    def __init__(self, x=None, y=None, z=None):
        if z is not None: self.x, self.y, self.z = u32(x), u32(y), u32(z)
        elif y is not None: self.x, self.y, self.z = three_of_two(u32(0), x, y)
        elif x is not None: self.x, self.y, self.z = three(u32(0), x)
        else: self.x, self.y, self.z = u32(0), u32(0), u32(0)
    @property
    def xy(self) -> uvec2: return uvec2(self.x, self.y)
    @property
    def xz(self) -> uvec2: return uvec2(self.x, self.z)
    @property
    def yz(self) -> uvec2: return uvec2(self.y, self.z)
    @property
    def zyx(self) -> uvec3: return uvec3(self.z, self.y, self.x)
    def _new(self, x, y, z) -> uvec3: return uvec3(x, y, z)
    @inline
    def __add__(self, o) -> uvec3:
        b = same(self, o)
        return uvec3(self.x + b.x, self.y + b.y, self.z + b.z)
    @inline
    def __sub__(self, o) -> uvec3:
        b = same(self, o)
        return uvec3(self.x - b.x, self.y - b.y, self.z - b.z)
    @inline
    def __mul__(self, o) -> uvec3:
        b = same(self, o)
        return uvec3(self.x * b.x, self.y * b.y, self.z * b.z)
    @inline
    def __truediv__(self, o) -> uvec3:
        b = same(self, o)
        return uvec3(cut(self.x, b.x), cut(self.y, b.y), cut(self.z, b.z))
    def __floordiv__(self, o) -> uvec3: return both(FloorDiv(), self, same(self, o))
    def __mod__(self, o) -> uvec3: return both(Mod(), self, same(self, o))
    def __and__(self, o) -> uvec3: return both(And(), self, same(self, o))
    def __or__(self, o) -> uvec3: return both(Or(), self, same(self, o))
    def __xor__(self, o) -> uvec3: return both(Xor(), self, same(self, o))
    def __lshift__(self, o) -> uvec3: return both(Shl(), self, same(self, o))
    def __rshift__(self, o) -> uvec3: return both(Shr(), self, same(self, o))
    def __radd__(self, o) -> uvec3: return same(self, o) + self
    def __rsub__(self, o) -> uvec3: return same(self, o) - self
    def __rmul__(self, o) -> uvec3: return same(self, o) * self
    def __rtruediv__(self, o) -> uvec3: return same(self, o) / self
    def __invert__(self) -> uvec3: return uvec3(~self.x, ~self.y, ~self.z)
    def __pos__(self) -> uvec3: return self
    def __abs__(self) -> uvec3: return abs(self)
    def __len__(self) -> int: return 3
    def __getitem__(self, i: int) -> u32: return pick(self, i)
    def __setitem__(self, i: int, v): self.x, self.y, self.z = placed((self.x, self.y, self.z), i, scalar(self.x, v))
    def __iter__(self):
        yield self.x
        yield self.y
        yield self.z
    def __repr__(self) -> str: return shown("uvec3", self.to_list(), 0)
    def __str__(self) -> str: return shown("uvec3", self.to_list(), 12)
    def to_list(self) -> list[u32]: return [self.x, self.y, self.z]
    def to_tuple(self) -> (u32, u32, u32): return (self.x, self.y, self.z)
    def to_bytes(self) -> bytes: return to_bytes(self.to_list())

struct uvec4:
    x: u32
    y: u32
    z: u32
    w: u32
    def __init__(self, x=None, y=None, z=None, w=None):
        if w is not None: self.x, self.y, self.z, self.w = u32(x), u32(y), u32(z), u32(w)
        elif z is not None: self.x, self.y, self.z, self.w = four_of_three(u32(0), x, y, z)
        elif y is not None: self.x, self.y, self.z, self.w = four_of_two(u32(0), x, y)
        elif x is not None: self.x, self.y, self.z, self.w = four(u32(0), x)
        else: self.x, self.y, self.z, self.w = u32(0), u32(0), u32(0), u32(0)
    @property
    def xy(self) -> uvec2: return uvec2(self.x, self.y)
    @property
    def xz(self) -> uvec2: return uvec2(self.x, self.z)
    @property
    def zw(self) -> uvec2: return uvec2(self.z, self.w)
    @property
    def xyz(self) -> uvec3: return uvec3(self.x, self.y, self.z)
    def _new(self, x, y, z, w) -> uvec4: return uvec4(x, y, z, w)
    @inline
    def __add__(self, o) -> uvec4:
        b = same(self, o)
        return uvec4(self.x + b.x, self.y + b.y, self.z + b.z, self.w + b.w)
    @inline
    def __sub__(self, o) -> uvec4:
        b = same(self, o)
        return uvec4(self.x - b.x, self.y - b.y, self.z - b.z, self.w - b.w)
    @inline
    def __mul__(self, o) -> uvec4:
        b = same(self, o)
        return uvec4(self.x * b.x, self.y * b.y, self.z * b.z, self.w * b.w)
    @inline
    def __truediv__(self, o) -> uvec4:
        b = same(self, o)
        return uvec4(cut(self.x, b.x), cut(self.y, b.y), cut(self.z, b.z), cut(self.w, b.w))
    def __floordiv__(self, o) -> uvec4: return both(FloorDiv(), self, same(self, o))
    def __mod__(self, o) -> uvec4: return both(Mod(), self, same(self, o))
    def __and__(self, o) -> uvec4: return both(And(), self, same(self, o))
    def __or__(self, o) -> uvec4: return both(Or(), self, same(self, o))
    def __xor__(self, o) -> uvec4: return both(Xor(), self, same(self, o))
    def __lshift__(self, o) -> uvec4: return both(Shl(), self, same(self, o))
    def __rshift__(self, o) -> uvec4: return both(Shr(), self, same(self, o))
    def __radd__(self, o) -> uvec4: return same(self, o) + self
    def __rsub__(self, o) -> uvec4: return same(self, o) - self
    def __rmul__(self, o) -> uvec4: return same(self, o) * self
    def __rtruediv__(self, o) -> uvec4: return same(self, o) / self
    def __invert__(self) -> uvec4: return uvec4(~self.x, ~self.y, ~self.z, ~self.w)
    def __pos__(self) -> uvec4: return self
    def __abs__(self) -> uvec4: return abs(self)
    def __len__(self) -> int: return 4
    def __getitem__(self, i: int) -> u32: return pick(self, i)
    def __setitem__(self, i: int, v): self.x, self.y, self.z, self.w = placed((self.x, self.y, self.z, self.w), i, scalar(self.x, v))
    def __iter__(self):
        yield self.x
        yield self.y
        yield self.z
        yield self.w
    def __repr__(self) -> str: return shown("uvec4", self.to_list(), 0)
    def __str__(self) -> str: return shown("uvec4", self.to_list(), 12)
    def to_list(self) -> list[u32]: return [self.x, self.y, self.z, self.w]
    def to_tuple(self) -> (u32, u32, u32, u32): return (self.x, self.y, self.z, self.w)
    def to_bytes(self) -> bytes: return to_bytes(self.to_list())

struct bvec2:
    x: bool
    y: bool
    def __init__(self, x=None, y=None):
        if y is not None: self.x, self.y = bool(x), bool(y)
        elif x is not None: self.x, self.y = two(bool(0), x)
        else: self.x, self.y = bool(0), bool(0)
    def _new(self, x, y) -> bvec2: return bvec2(x, y)
    def __len__(self) -> int: return 2
    def __getitem__(self, i: int) -> bool: return pick(self, i)
    def __setitem__(self, i: int, v): self.x, self.y = placed((self.x, self.y), i, v)
    def __iter__(self):
        yield self.x
        yield self.y
    def __repr__(self) -> str: return shown("bvec2", self.to_list(), 0)
    def __str__(self) -> str: return shown("bvec2", self.to_list(), 12)
    def to_list(self) -> list[bool]: return [self.x, self.y]
    def to_tuple(self) -> (bool, bool): return (self.x, self.y)
    def to_bytes(self) -> bytes: return to_bytes(self.to_list())

struct bvec3:
    x: bool
    y: bool
    z: bool
    def __init__(self, x=None, y=None, z=None):
        if z is not None: self.x, self.y, self.z = bool(x), bool(y), bool(z)
        elif y is not None: self.x, self.y, self.z = three_of_two(bool(0), x, y)
        elif x is not None: self.x, self.y, self.z = three(bool(0), x)
        else: self.x, self.y, self.z = bool(0), bool(0), bool(0)
    def _new(self, x, y, z) -> bvec3: return bvec3(x, y, z)
    def __len__(self) -> int: return 3
    def __getitem__(self, i: int) -> bool: return pick(self, i)
    def __setitem__(self, i: int, v): self.x, self.y, self.z = placed((self.x, self.y, self.z), i, v)
    def __iter__(self):
        yield self.x
        yield self.y
        yield self.z
    def __repr__(self) -> str: return shown("bvec3", self.to_list(), 0)
    def __str__(self) -> str: return shown("bvec3", self.to_list(), 12)
    def to_list(self) -> list[bool]: return [self.x, self.y, self.z]
    def to_tuple(self) -> (bool, bool, bool): return (self.x, self.y, self.z)
    def to_bytes(self) -> bytes: return to_bytes(self.to_list())

struct bvec4:
    x: bool
    y: bool
    z: bool
    w: bool
    def __init__(self, x=None, y=None, z=None, w=None):
        if w is not None: self.x, self.y, self.z, self.w = bool(x), bool(y), bool(z), bool(w)
        elif z is not None: self.x, self.y, self.z, self.w = four_of_three(bool(0), x, y, z)
        elif y is not None: self.x, self.y, self.z, self.w = four_of_two(bool(0), x, y)
        elif x is not None: self.x, self.y, self.z, self.w = four(bool(0), x)
        else: self.x, self.y, self.z, self.w = bool(0), bool(0), bool(0), bool(0)
    def _new(self, x, y, z, w) -> bvec4: return bvec4(x, y, z, w)
    def __len__(self) -> int: return 4
    def __getitem__(self, i: int) -> bool: return pick(self, i)
    def __setitem__(self, i: int, v): self.x, self.y, self.z, self.w = placed((self.x, self.y, self.z, self.w), i, v)
    def __iter__(self):
        yield self.x
        yield self.y
        yield self.z
        yield self.w
    def __repr__(self) -> str: return shown("bvec4", self.to_list(), 0)
    def __str__(self) -> str: return shown("bvec4", self.to_list(), 12)
    def to_list(self) -> list[bool]: return [self.x, self.y, self.z, self.w]
    def to_tuple(self) -> (bool, bool, bool, bool): return (self.x, self.y, self.z, self.w)
    def to_bytes(self) -> bytes: return to_bytes(self.to_list())

struct u8vec4:
    x: u8
    y: u8
    z: u8
    w: u8
    def __init__(self, x=None, y=None, z=None, w=None):
        if w is not None: self.x, self.y, self.z, self.w = u8(x), u8(y), u8(z), u8(w)
        elif z is not None: self.x, self.y, self.z, self.w = four_of_three(u8(0), x, y, z)
        elif y is not None: self.x, self.y, self.z, self.w = four_of_two(u8(0), x, y)
        elif x is not None: self.x, self.y, self.z, self.w = four(u8(0), x)
        else: self.x, self.y, self.z, self.w = u8(0), u8(0), u8(0), u8(0)
    @property
    def r(self) -> u8: return self.x
    @property
    def g(self) -> u8: return self.y
    @property
    def b(self) -> u8: return self.z
    @property
    def a(self) -> u8: return self.w
    def _new(self, x, y, z, w) -> u8vec4: return u8vec4(x, y, z, w)
    @inline
    def __add__(self, o) -> u8vec4:
        b = same(self, o)
        return u8vec4(self.x + b.x, self.y + b.y, self.z + b.z, self.w + b.w)
    @inline
    def __sub__(self, o) -> u8vec4:
        b = same(self, o)
        return u8vec4(self.x - b.x, self.y - b.y, self.z - b.z, self.w - b.w)
    @inline
    def __mul__(self, o) -> u8vec4:
        b = same(self, o)
        return u8vec4(self.x * b.x, self.y * b.y, self.z * b.z, self.w * b.w)
    @inline
    def __truediv__(self, o) -> u8vec4:
        b = same(self, o)
        return u8vec4(cut(self.x, b.x), cut(self.y, b.y), cut(self.z, b.z), cut(self.w, b.w))
    def __floordiv__(self, o) -> u8vec4: return both(FloorDiv(), self, same(self, o))
    def __mod__(self, o) -> u8vec4: return both(Mod(), self, same(self, o))
    def __and__(self, o) -> u8vec4: return both(And(), self, same(self, o))
    def __or__(self, o) -> u8vec4: return both(Or(), self, same(self, o))
    def __xor__(self, o) -> u8vec4: return both(Xor(), self, same(self, o))
    def __lshift__(self, o) -> u8vec4: return both(Shl(), self, same(self, o))
    def __rshift__(self, o) -> u8vec4: return both(Shr(), self, same(self, o))
    def __radd__(self, o) -> u8vec4: return same(self, o) + self
    def __rsub__(self, o) -> u8vec4: return same(self, o) - self
    def __rmul__(self, o) -> u8vec4: return same(self, o) * self
    def __rtruediv__(self, o) -> u8vec4: return same(self, o) / self
    def __invert__(self) -> u8vec4: return u8vec4(~self.x, ~self.y, ~self.z, ~self.w)
    def __pos__(self) -> u8vec4: return self
    def __abs__(self) -> u8vec4: return abs(self)
    def __len__(self) -> int: return 4
    def __getitem__(self, i: int) -> u8: return pick(self, i)
    def __setitem__(self, i: int, v): self.x, self.y, self.z, self.w = placed((self.x, self.y, self.z, self.w), i, scalar(self.x, v))
    def __iter__(self):
        yield self.x
        yield self.y
        yield self.z
        yield self.w
    def __repr__(self) -> str: return shown("u8vec4", self.to_list(), 0)
    def __str__(self) -> str: return shown("u8vec4", self.to_list(), 12)
    def to_list(self) -> list[u8]: return [self.x, self.y, self.z, self.w]
    def to_tuple(self) -> (u8, u8, u8, u8): return (self.x, self.y, self.z, self.w)
    def to_bytes(self) -> bytes: return to_bytes(self.to_list())
# ---- end of the vectors

# ---------------------------------------------------------------- making vectors
# What one argument, or two, or three give; `zero` stands for the type of the components

@inline
def two[T](zero: T, a) -> (T, T):
    if hasattr(a, "y"): return (T(a.x), T(a.y))
    elif isinstance(a, (int, float, f32, bool, i8, u8, i16, u16, i32, u32, u64)): return (T(a), T(a))
    else:
        need(len(a), 2)
        return (T(a[0]), T(a[1]))
@inline
def three[T](zero: T, a) -> (T, T, T):
    if hasattr(a, "z"): return (T(a.x), T(a.y), T(a.z))
    elif hasattr(a, "y"): static_error(f"three numbers are needed, but {type(a)} has two: write vec3(v, 0)")
    elif isinstance(a, (int, float, f32, bool, i8, u8, i16, u16, i32, u32, u64)): return (T(a), T(a), T(a))
    else:
        need(len(a), 3)
        return (T(a[0]), T(a[1]), T(a[2]))
@inline
def four[T](zero: T, a) -> (T, T, T, T):
    if hasattr(a, "w"): return (T(a.x), T(a.y), T(a.z), T(a.w))
    elif hasattr(a, "y"): static_error(f"four numbers are needed, but {type(a)} has fewer: vec4(v, 1) makes a point of a vec3, vec4(v, 0) a direction")
    elif isinstance(a, (int, float, f32, bool, i8, u8, i16, u16, i32, u32, u64)): return (T(a), T(a), T(a), T(a))
    else:
        need(len(a), 4)
        return (T(a[0]), T(a[1]), T(a[2]), T(a[3]))
@inline
def three_of_two[T](zero: T, a, b) -> (T, T, T):
    if hasattr(a, "z") or hasattr(b, "z"): static_error("too many numbers for a vector of three")
    elif hasattr(a, "y"): return (T(a.x), T(a.y), T(b))
    elif hasattr(b, "y"): return (T(a), T(b.x), T(b.y))
    else: static_error("a vector of three needs one or three numbers, not two")
@inline
def four_of_two[T](zero: T, a, b) -> (T, T, T, T):
    if hasattr(a, "w") or hasattr(b, "w"): static_error("too many numbers for a vector of four")
    elif hasattr(a, "z"): return (T(a.x), T(a.y), T(a.z), T(b))
    elif hasattr(b, "z"): return (T(a), T(b.x), T(b.y), T(b.z))
    elif hasattr(a, "y"): return (T(a.x), T(a.y), T(b.x), T(b.y))
    else: static_error("a vector of four needs one or four numbers, not two")
@inline
def four_of_three[T](zero: T, a, b, c) -> (T, T, T, T):
    if hasattr(a, "y"): return (T(a.x), T(a.y), T(b), T(c))
    elif hasattr(b, "y"): return (T(a), T(b.x), T(b.y), T(c))
    elif hasattr(c, "y"): return (T(a), T(b), T(c.x), T(c.y))
    else: static_error("a vector of four needs one or four numbers, not three")
def need(n: int, want: int):
    if n != want: raise ValueError(f"{want} numbers are needed, not {n}")

# A number of the program in the type of a vector's components
@inline
def scalar[T](like: T, a) -> T:
    if isinstance(a, T): return a
    elif isinstance(a, (float, f32)):
        if isinstance(like, (float, f32)): return T(a)
        else: static_error("a vector of integers and a fraction do not mix: convert the vector first, for example with vec3(v)")
    elif isinstance(a, (int, float, f32, bool, i8, u8, i16, u16, i32, u32, u64)): return T(a)
    else: static_error(f"a vector of {type(like)} and {type(a)} do not mix: convert one of them first, for example with vec3(v)")
def outside(i: int, n: int) -> Never: raise IndexError(f"index out of range: {i} of {n} components")
# The other operand of an operator: a vector of the same type, or a number for all components
@inline
def same[V](a: V, b) -> V:
    if isinstance(b, V): return b
    else: return filled(a, scalar(a.x, b))
# v[i], and the components with v[i] = x
@inline
def pick(v, i: int):
    k = i + len(v) if i < 0 else i
    if k == 0: return v.x
    if k == 1: return v.y
    if hasattr(v, "z"):
        if k == 2: return v.z
    if hasattr(v, "w"):
        if k == 3: return v.w
    outside(i, len(v))
@inline
def placed(v, i: int, x):
    k = i + len(v) if i < 0 else i
    if k < 0 or k >= len(v): outside(i, len(v))
    if len(v) == 2: return (x if k == 0 else v[0], x if k == 1 else v[1])
    elif len(v) == 3: return (x if k == 0 else v[0], x if k == 1 else v[1], x if k == 2 else v[2])
    else: return (x if k == 0 else v[0], x if k == 1 else v[1], x if k == 2 else v[2], x if k == 3 else v[3])
def shown(name: str, xs, width: int) -> str: return f"{name}( " + ", ".join([text(x).rjust(width) for x in xs]) + " )"
# a / b as in C: without the fraction, towards zero
@inline
def cut(a, b) -> int:
    x, y = int(a), int(b)
    q = x // y
    return q + 1 if q < 0 and q * y != x else q
def text(a) -> str:
    if isinstance(a, (float, f32)): return f"{a:.6g}"
    elif isinstance(a, bool): return "1" if a else "0"
    else: return str(a)

# ---------------------------------------------------------------- component by component
# An operation is an empty struct whose method `of` works on numbers. each, both and test apply it to numbers, vectors and quaternions;
# nothing of that is left in the compiled program.

@inline
def each(op, v):
    if hasattr(v, "w"): return v._new(op.of(v.x), op.of(v.y), op.of(v.z), op.of(v.w))
    elif hasattr(v, "z"): return v._new(op.of(v.x), op.of(v.y), op.of(v.z))
    elif hasattr(v, "y"): return v._new(op.of(v.x), op.of(v.y))
    elif isinstance(v, (float, f32)): return op.of(v)
    else: return op.of(float(v))
# b may be a number when a is a vector
@inline
def both(op, a, b):
    if hasattr(a, "y"):
        if hasattr(b, "y"):
            if hasattr(a, "w"): return a._new(op.of(a.x, b.x), op.of(a.y, b.y), op.of(a.z, b.z), op.of(a.w, b.w))
            elif hasattr(a, "z"): return a._new(op.of(a.x, b.x), op.of(a.y, b.y), op.of(a.z, b.z))
            else: return a._new(op.of(a.x, b.x), op.of(a.y, b.y))
        else:
            k = scalar(a.x, b)
            if hasattr(a, "w"): return a._new(op.of(a.x, k), op.of(a.y, k), op.of(a.z, k), op.of(a.w, k))
            elif hasattr(a, "z"): return a._new(op.of(a.x, k), op.of(a.y, k), op.of(a.z, k))
            else: return a._new(op.of(a.x, k), op.of(a.y, k))
    elif isinstance(a, f32): return op.of(a, f32(b))
    elif isinstance(b, (float, f32)): return op.of(float(a), float(b))
    elif isinstance(a, float): return op.of(a, float(b))
    else: return op.of(a, b)
# The same with a result of bools
@inline
def test(op, a, b):
    if hasattr(a, "w"): return bvec4(op.of(a.x, b.x), op.of(a.y, b.y), op.of(a.z, b.z), op.of(a.w, b.w))
    elif hasattr(a, "z"): return bvec3(op.of(a.x, b.x), op.of(a.y, b.y), op.of(a.z, b.z))
    elif hasattr(a, "y"): return bvec2(op.of(a.x, b.x), op.of(a.y, b.y))
    else: return op.of(a, b)
@inline
def filled(a, k):
    if hasattr(a, "w"): return a._new(k, k, k, k)
    elif hasattr(a, "z"): return a._new(k, k, k)
    else: return a._new(k, k)

struct Abs:
    def of(self, a): return a if a > 0 else -a if a < 0 else a * a      # (a * a: 0 instead of -0)
struct Sign:
    def of(self, a): return a * 0 + 1 if a > 0 else a * 0 - 1 if a < 0 else a * 0
struct Floor:
    def of(self, a):
        if isinstance(a, f32): return glb_floorf(a)
        else: return __builtin_floor(a)
struct Ceil:
    def of(self, a): return -Floor().of(-a)
struct Trunc:
    def of(self, a): return Floor().of(a) if a > 0 else -Floor().of(-a)
struct Fract:
    def of(self, a): return a - Floor().of(a)
struct Round:
    def of(self, a):
        if isinstance(a, f32): return glb_roundf(a)
        else: return __builtin_round(a)
struct RoundEven:
    def of(self, a):
        if isinstance(a, f32): return glb_evenf(a)
        else: return __builtin_rint(a)
struct InverseSqrt:
    def of(self, a): return 1 / Sqrt().of(a)
struct Sqrt:
    def of(self, a):
        if isinstance(a, f32): return sqrtf(a)
        else: return __builtin_sqrt(a)
struct Sin:
    def of(self, a):
        if isinstance(a, f32): return sinf(a)
        else: return __builtin_sin(a)
struct Cos:
    def of(self, a):
        if isinstance(a, f32): return cosf(a)
        else: return __builtin_cos(a)
struct Tan:
    def of(self, a):
        if isinstance(a, f32): return tanf(a)
        else: return __builtin_tan(a)
struct Asin:
    def of(self, a):
        if isinstance(a, f32): return asinf(a)
        else: return __builtin_asin(a)
struct Acos:
    def of(self, a):
        if isinstance(a, f32): return acosf(a)
        else: return __builtin_acos(a)
struct Atan:
    def of(self, a):
        if isinstance(a, f32): return atanf(a)
        else: return __builtin_atan(a)
struct Sinh:
    def of(self, a):
        if isinstance(a, f32): return sinhf(a)
        else: return __builtin_sinh(a)
struct Cosh:
    def of(self, a):
        if isinstance(a, f32): return coshf(a)
        else: return __builtin_cosh(a)
struct Tanh:
    def of(self, a):
        if isinstance(a, f32): return tanhf(a)
        else: return __builtin_tanh(a)
struct Exp:
    def of(self, a):
        if isinstance(a, f32): return expf(a)
        else: return __builtin_exp(a)
struct Exp2:
    def of(self, a):
        if isinstance(a, f32): return exp2f(a)
        else: return __builtin_exp2(a)
struct Log:
    def of(self, a):
        if isinstance(a, f32): return logf(a)
        else: return __builtin_log(a)
struct Log2:
    def of(self, a):
        if isinstance(a, f32): return log2f(a)
        else: return __builtin_log2(a)
struct And:
    def of(self, a, b): return a & b
struct Or:
    def of(self, a, b): return a | b
struct Xor:
    def of(self, a, b): return a ^ b
struct Shl:
    def of(self, a, b): return a << b
struct Shr:
    def of(self, a, b): return a >> b
struct FloorDiv:
    def of(self, a, b): return a // b
struct Radians:
    def of(self, a): return a * 0.017453292519943295
struct Degrees:
    def of(self, a): return a * 57.29577951308232
struct Pow:
    def of(self, a, b):
        if isinstance(a, f32): return powf(a, f32(b))
        else: return __builtin_pow(float(a), float(b))
struct Atan2:
    def of(self, a, b):
        if isinstance(a, f32): return atan2f(a, f32(b))
        else: return __builtin_atan2(float(a), float(b))
struct Mod:
    def of(self, a, b): return a % b
struct Min:
    def of(self, a, b): return b if b < a else a
struct Max:
    def of(self, a, b): return b if a < b else a
struct Step:
    def of(self, a, edge): return a * 0 if a < edge else a * 0 + 1
struct Less:
    def of(self, a, b) -> bool: return a < b
struct LessEqual:
    def of(self, a, b) -> bool: return a <= b
struct Equal:
    def of(self, a, b) -> bool: return a == b
struct Not:
    def of(self, a) -> bool: return not a
struct LinearToSRGB:
    def of(self, a):
        c = Min().of(Max().of(a, a * 0), a * 0 + 1)
        return c * 12.92 if c < 0.0031308 else Pow().of(c, 0.4166666666666667) * 1.055 - 0.055
struct SRGBToLinear:
    def of(self, a): return a * 0.07739938080495357 if a <= 0.04045 else Pow().of((a + 0.055) * 0.9478672985781991, 2.4)

def abs(x):
    if isinstance(x, (int, i8, i16, i32)): return -x if x < 0 else x
    else: return each(Abs(), x)
def sign(x): return each(Sign(), x)
def floor(x): return each(Floor(), x)
def ceil(x): return each(Ceil(), x)
def trunc(x): return each(Trunc(), x)
def fract(x): return each(Fract(), x)
def round(x): return each(Round(), x)             # halves away from zero, unlike Python's round()
def roundEven(x): return each(RoundEven(), x)
def sqrt(x): return each(Sqrt(), x)
def inversesqrt(x): return each(InverseSqrt(), x)
def exp(x): return each(Exp(), x)
def exp2(x): return each(Exp2(), x)
def log(x): return each(Log(), x)
def log2(x): return each(Log2(), x)
def radians(x): return each(Radians(), x)
def degrees(x): return each(Degrees(), x)
def sin(x): return each(Sin(), x)
def cos(x): return each(Cos(), x)
def tan(x): return each(Tan(), x)
def asin(x): return each(Asin(), x)
def acos(x): return each(Acos(), x)
# atan(a), or atan(y, x) for the angle of the point (x, y)
def atan(y, x=None):
    if x is None: return each(Atan(), y)
    else: return both(Atan2(), y, x)
def atan2(y, x): return both(Atan2(), y, x)
def sinh(x): return each(Sinh(), x)
def cosh(x): return each(Cosh(), x)
def tanh(x): return each(Tanh(), x)
def pow(x, y): return both(Pow(), x, y)
def mod(x, y): return both(Mod(), x, y)           # has the sign of y, like % in Python
def fmod(x, y): return x - y * trunc(x / y)
# With a vector the others may be numbers
@inline
def min(a, b, c=None):
    if c is None: return both(Min(), a, b)
    else: return both(Min(), both(Min(), a, b), c)
@inline
def max(a, b, c=None):
    if c is None: return both(Max(), a, b)
    else: return both(Max(), both(Max(), a, b), c)
@inline
def clamp(x, lo, hi): return min(max(x, lo), hi)
def step(edge, x): return both(Step(), x, edge)
def smoothstep(edge0, edge1, x):
    t = clamp((x - edge0) / (edge1 - edge0), 0, 1)
    return t * t * (3 - t * 2)
# a * (1 - t) + b * t; t may be a number, a vector, or a bool (vector) that chooses
@inline
def mix(a, b, t):
    if isinstance(t, bool): return b if t else a
    elif hasattr(t, "x"):
        if isinstance(t.x, bool): return choose(a, b, t)
        else: return a * (1 - t) + b * t
    elif hasattr(a, "x"):
        k = scalar(a.x, t)
        return a * (1 - k) + b * k
    else: return a * (1 - t) + b * t
@inline
def choose(a, b, t):
    if hasattr(a, "w"): return a._new(b.x if t.x else a.x, b.y if t.y else a.y, b.z if t.z else a.z, b.w if t.w else a.w)
    elif hasattr(a, "z"): return a._new(b.x if t.x else a.x, b.y if t.y else a.y, b.z if t.z else a.z)
    else: return a._new(b.x if t.x else a.x, b.y if t.y else a.y)
def lerp(a, b, t): return mix(a, b, t)
# Colours between what the screen shows (sRGB) and light that can be added up (linear); a fourth component stays as it is
def convertLinearToSRGB(c):
    if hasattr(c, "w"): return c._new(LinearToSRGB().of(c.x), LinearToSRGB().of(c.y), LinearToSRGB().of(c.z), c.w)
    else: return each(LinearToSRGB(), c)
def convertSRGBToLinear(c):
    if hasattr(c, "w"): return c._new(SRGBToLinear().of(c.x), SRGBToLinear().of(c.y), SRGBToLinear().of(c.z), c.w)
    else: return each(SRGBToLinear(), c)

# ---------------------------------------------------------------- comparisons: vectors of bools

def lessThan(a, b): return test(Less(), a, b)
def lessThanEqual(a, b): return test(LessEqual(), a, b)
def greaterThan(a, b): return test(Less(), b, a)
def greaterThanEqual(a, b): return test(LessEqual(), b, a)
# With an epsilon: whether the difference is smaller. Matrices are compared column by column
def equal(a, b, epsilon=None):
    if hasattr(a, "c3"): return bvec4(_near(a.c0, b.c0, epsilon), _near(a.c1, b.c1, epsilon), _near(a.c2, b.c2, epsilon), _near(a.c3, b.c3, epsilon))
    elif hasattr(a, "c2"): return bvec3(_near(a.c0, b.c0, epsilon), _near(a.c1, b.c1, epsilon), _near(a.c2, b.c2, epsilon))
    elif hasattr(a, "c0"): return bvec2(_near(a.c0, b.c0, epsilon), _near(a.c1, b.c1, epsilon))
    elif epsilon is None: return test(Equal(), a, b)
    elif hasattr(a, "x"): return test(LessEqual(), abs(a - b), filled(a, scalar(a.x, epsilon)))
    else: return abs(a - b) <= epsilon
def _near(a, b, epsilon=None) -> bool: return all(equal(a, b, epsilon))
def notEqual(a, b, epsilon=None):
    if isinstance(a, (int, float, f32)): return not equal(a, b, epsilon)
    else: return not_(equal(a, b, epsilon))
def epsilonEqual(a, b, epsilon): return equal(a, b, epsilon)
def epsilonNotEqual(a, b, epsilon): return notEqual(a, b, epsilon)
def not_(v): return each(Not(), v)
def any(v) -> bool:
    if isinstance(v, bvec4): return v.x or v.y or v.z or v.w
    elif isinstance(v, bvec3): return v.x or v.y or v.z
    elif isinstance(v, bvec2): return v.x or v.y
    else: return v
def all(v) -> bool:
    if isinstance(v, bvec4): return v.x and v.y and v.z and v.w
    elif isinstance(v, bvec3): return v.x and v.y and v.z
    elif isinstance(v, bvec2): return v.x and v.y
    else: return v

# The bytes of a list of numbers, or of one of the types above, as they are in memory
def to_bytes(xs) -> bytes:
    if isinstance(xs, list):
        out: bytes = []
        for x in xs:
            if isinstance(x, f32): bits.append_f32(out, x)
            elif isinstance(x, float): bits.append_f64(out, x)
            elif isinstance(x, (i32, u32)): bits.append_u32(out, u32(int(x) & 0xFFFFFFFF))
            elif isinstance(x, (i16, u16)): bits.append_u16(out, u16(int(x) & 0xFFFF))
            elif isinstance(x, (i8, u8, bool)): out.append(u8(int(x) & 0xFF))
            elif isinstance(x, int): bits.append_u64(out, bits.cyb_word(x))
            else: static_error(f"to_bytes() does not work with a list of {type(x)}")
        return out
    else: return xs.to_bytes()
