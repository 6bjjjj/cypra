# glm: vectors, matrices and quaternions for graphics, with the names of GLM (C++) and PyGLM (Python). Written in Cypra.
#
#   import glm
#   model = glm.rotate(glm.translate(glm.vec3(0, 1, 0)), glm.radians(45), glm.vec3(0, 1, 0))
#   view = glm.lookAt(glm.vec3(0, 2, 5), glm.vec3(0), glm.vec3(0, 1, 0))
#   mvp = glm.perspective(glm.radians(70), 16 / 9, 0.1, 1000) * view * model
#   p = mvp * glm.vec4(1, 2, 3, 1)
#   print(p.xyz / p.w, glm.normalize(glm.vec3(3, 0, 4)), glm.dot(glm.vec2(1, 2), glm.vec2(3, 4)))
#
# Types: vec2 vec3 vec4 (f32), dvec2 ... (float), ivec2 ... (i32), uvec2 ... (u32), bvec2 ... (bool), u8vec4 for colours in vertices,
# mat2 mat3 mat4 and quat (f32).
#
# They are structs, that is values: `b = a` copies, `v.x = 5` and `v[0] = 5` change v. Lists hold them without gaps, in the layout
# that OpenGL expects: 12 bytes for a vec3, 64 for a mat4, column after column; a quat is stored as x, y, z, w. to_bytes() gives the bytes.
# m[3] is the fourth column (a copy), m[3, 0] an element of it, also for writing.
#
# As in GLM, angles are radians, matrices act on columns (m * v), and depth goes from -1 to 1; the functions with ZO in their name make
# matrices for a depth from 0 to 1. Numbers of the program convert to the type of a vector; vectors of different types do not mix.
#
# Differences from PyGLM:
# * What gives nan there raises an exception: ZeroDivisionError for normalize(vec3(0)), and for the inverse of a singular matrix.
# * `/` on integer vectors cuts the fraction off as in C, `//` and `%` round down as in Python: -1 // 16 is -1, the way to find a chunk.
# * m[3][0] = 5 would change a copy of the column: write m[3, 0] = 5. Of the swizzles only the usual ones exist, and only for reading.
# * There are no matrices that are not square, no arrays (use lists) and no references.

import _glm_vec as _v
from _glm_vec import vec2, vec3, vec4, dvec2, dvec3, dvec4, ivec2, ivec3, ivec4, uvec2, uvec3, uvec4, bvec2, bvec3, bvec4, u8vec4
from _glm_vec import abs, sign, floor, ceil, trunc, fract, round, roundEven, sqrt, inversesqrt, exp, exp2, log, log2, radians, degrees, sin, cos
from _glm_vec import tan, asin, acos, atan, atan2, sinh, cosh, tanh, pow, mod, fmod, min, max, clamp, step, smoothstep, mix, lerp
from _glm_vec import convertLinearToSRGB, convertSRGBToLinear, lessThan, lessThanEqual, greaterThan, greaterThanEqual, equal, notEqual, epsilonEqual
from _glm_vec import epsilonNotEqual, not_, any, all, to_bytes

# ---------------------------------------------------------------- lengths and directions

@inline
def dot(a, b):
    if hasattr(a, "w"): return a.x * b.x + a.y * b.y + (a.z * b.z + a.w * b.w)
    elif hasattr(a, "z"): return a.x * b.x + a.y * b.y + a.z * b.z
    elif hasattr(a, "y"): return a.x * b.x + a.y * b.y
    else: return a * b
# Of two vec2: the number x of (0, 0, x), twice the area of the triangle
@inline
def cross(a, b):
    if hasattr(a, "z"): return a._new(a.y * b.z - b.y * a.z, a.z * b.x - b.z * a.x, a.x * b.y - b.x * a.y)
    else: return a.x * b.y - b.x * a.y
@inline
def length2(v): return dot(v, v)
@inline
def length(v): return _v.Sqrt().of(dot(v, v))
@inline
def distance2(a, b): return length2(b - a)
@inline
def distance(a, b): return length(b - a)
@inline
def normalize(v): return v * (1 / length(v))
def reflect(i, n): return i - n * (dot(n, i) * 2)
# eta: the refractive index outside divided by the one inside; the zero vector when all light is reflected
def refract(i, n, eta):
    e = _v.scalar(i.x, eta)
    d = dot(n, i)
    k = 1 - e * e * (1 - d * d)
    return i * e - n * (e * d + _v.Sqrt().of(k)) if k >= 0 else i * 0
def faceforward(n, i, nref): return n if dot(nref, i) < 0 else -n

# ---------------------------------------------------------------- matrices

# The columns are c0, c1 ...; mat4() is the unit matrix, mat4(2) has 2 on the diagonal
struct mat2:
    c0: vec2
    c1: vec2
    def __init__(self, a=None, b=None, c=None, d=None):
        if d is not None:
            self.c0 = vec2(a, b)
            self.c1 = vec2(c, d)
        elif b is not None:
            self.c0 = vec2(a)
            self.c1 = vec2(b)
        elif a is None:
            self.c0 = vec2(1, 0)
            self.c1 = vec2(0, 1)
        elif hasattr(a, "c0"):
            self.c0 = vec2(a.c0)
            self.c1 = vec2(a.c1)
        elif isinstance(a, (int, float, f32, i32, u32, u8)):
            self.c0 = vec2(a, 0)
            self.c1 = vec2(0, a)
        else:
            v = _flat(a, 4)
            self.c0 = vec2(v[0], v[1])
            self.c1 = vec2(v[2], v[3])
    @inline
    def _at(self, v: vec2) -> vec2: return vec2(self.c0.x * v.x + self.c1.x * v.y, self.c0.y * v.x + self.c1.y * v.y)
    def _left(self, v: vec2) -> vec2: return vec2(dot(v, self.c0), dot(v, self.c1))
    @inline
    def __mul__(self, o):
        if isinstance(o, vec2): return self._at(o)
        elif isinstance(o, mat2): return mat2(self._at(o.c0), self._at(o.c1))
        else: return mat2(self.c0 * _factor(o), self.c1 * _factor(o))
    def __rmul__(self, o) -> mat2: return self * _factor(o)
    def __matmul__(self, o): return self * o
    def __truediv__(self, o) -> mat2: return self * (1 / _factor(o))
    def __add__(self, o: mat2) -> mat2: return mat2(self.c0 + o.c0, self.c1 + o.c1)
    def __sub__(self, o: mat2) -> mat2: return mat2(self.c0 - o.c0, self.c1 - o.c1)
    def __neg__(self) -> mat2: return mat2(-self.c0, -self.c1)
    def __len__(self) -> int: return 2
    def __iter__(self):
        yield self.c0
        yield self.c1
    @inline
    def __getitem__(self, i):
        if isinstance(i, tuple): return self[i[0]][i[1]]
        elif i == 0 or i == -2: return self.c0
        elif i == 1 or i == -1: return self.c1
        else: _v.outside(i, 2)
    @inline
    def __setitem__(self, i, v):
        if isinstance(i, tuple):
            c = self[i[0]]
            c[i[1]] = v
            self[i[0]] = c
        elif i == 0 or i == -2: self.c0 = vec2(v)
        elif i == 1 or i == -1: self.c1 = vec2(v)
        else: _v.outside(i, 2)
    def __repr__(self) -> str: return f"mat2x2({_column(self.c0)}, {_column(self.c1)})"
    def __str__(self) -> str: return "\n".join([f"[ {_v.text(self.c0[r]):>12} ][ {_v.text(self.c1[r]):>12} ]" for r in range(2)])
    def to_list(self) -> list[list[f32]]: return [self.c0.to_list(), self.c1.to_list()]
    def to_bytes(self) -> bytes: return to_bytes(value_ptr(self))

struct mat3:
    c0: vec3
    c1: vec3
    c2: vec3
    def __init__(self, a=None, b=None, c=None, d=None, e=None, f=None, g=None, h=None, i=None):
        if i is not None:
            self.c0 = vec3(a, b, c)
            self.c1 = vec3(d, e, f)
            self.c2 = vec3(g, h, i)
        elif c is not None:
            self.c0 = vec3(a)
            self.c1 = vec3(b)
            self.c2 = vec3(c)
        elif a is None:
            self.c0 = vec3(1, 0, 0)
            self.c1 = vec3(0, 1, 0)
            self.c2 = vec3(0, 0, 1)
        elif hasattr(a, "c2"):
            self.c0 = vec3(a.c0)
            self.c1 = vec3(a.c1)
            self.c2 = vec3(a.c2)
        elif hasattr(a, "c0"):
            self.c0 = vec3(a.c0, 0)
            self.c1 = vec3(a.c1, 0)
            self.c2 = vec3(0, 0, 1)
        elif isinstance(a, (int, float, f32, i32, u32, u8)):
            self.c0 = vec3(a, 0, 0)
            self.c1 = vec3(0, a, 0)
            self.c2 = vec3(0, 0, a)
        elif isinstance(a, quat):
            xx, yy, zz = 2 * a.x * a.x, 2 * a.y * a.y, 2 * a.z * a.z
            xy, xz, yz = 2 * a.x * a.y, 2 * a.x * a.z, 2 * a.y * a.z
            wx, wy, wz = 2 * a.w * a.x, 2 * a.w * a.y, 2 * a.w * a.z
            self.c0 = vec3(1 - yy - zz, xy + wz, xz - wy)
            self.c1 = vec3(xy - wz, 1 - xx - zz, yz + wx)
            self.c2 = vec3(xz + wy, yz - wx, 1 - xx - yy)
        else:
            v = _flat(a, 9)
            self.c0 = vec3(v[0], v[1], v[2])
            self.c1 = vec3(v[3], v[4], v[5])
            self.c2 = vec3(v[6], v[7], v[8])
    @inline
    def _at(self, v: vec3) -> vec3:
        a, b, c = self.c0, self.c1, self.c2
        return vec3(a.x * v.x + b.x * v.y + c.x * v.z, a.y * v.x + b.y * v.y + c.y * v.z, a.z * v.x + b.z * v.y + c.z * v.z)
    def _left(self, v: vec3) -> vec3: return vec3(dot(v, self.c0), dot(v, self.c1), dot(v, self.c2))
    @inline
    def __mul__(self, o):
        if isinstance(o, vec3): return self._at(o)
        elif isinstance(o, mat3): return mat3(self._at(o.c0), self._at(o.c1), self._at(o.c2))
        else:
            k = _factor(o)
            return mat3(self.c0 * k, self.c1 * k, self.c2 * k)
    def __rmul__(self, o) -> mat3: return self * _factor(o)
    def __matmul__(self, o): return self * o
    def __truediv__(self, o) -> mat3: return self * (1 / _factor(o))
    def __add__(self, o: mat3) -> mat3: return mat3(self.c0 + o.c0, self.c1 + o.c1, self.c2 + o.c2)
    def __sub__(self, o: mat3) -> mat3: return mat3(self.c0 - o.c0, self.c1 - o.c1, self.c2 - o.c2)
    def __neg__(self) -> mat3: return mat3(-self.c0, -self.c1, -self.c2)
    def __len__(self) -> int: return 3
    def __iter__(self):
        yield self.c0
        yield self.c1
        yield self.c2
    @inline
    def __getitem__(self, i):
        if isinstance(i, tuple): return self[i[0]][i[1]]
        elif i == 0 or i == -3: return self.c0
        elif i == 1 or i == -2: return self.c1
        elif i == 2 or i == -1: return self.c2
        else: _v.outside(i, 3)
    @inline
    def __setitem__(self, i, v):
        if isinstance(i, tuple):
            c = self[i[0]]
            c[i[1]] = v
            self[i[0]] = c
        elif i == 0 or i == -3: self.c0 = vec3(v)
        elif i == 1 or i == -2: self.c1 = vec3(v)
        elif i == 2 or i == -1: self.c2 = vec3(v)
        else: _v.outside(i, 3)
    def __repr__(self) -> str: return f"mat3x3({_column(self.c0)}, {_column(self.c1)}, {_column(self.c2)})"
    def __str__(self) -> str:
        return "\n".join([f"[ {_v.text(self.c0[r]):>12} ][ {_v.text(self.c1[r]):>12} ][ {_v.text(self.c2[r]):>12} ]" for r in range(3)])
    def to_list(self) -> list[list[f32]]: return [self.c0.to_list(), self.c1.to_list(), self.c2.to_list()]
    def to_bytes(self) -> bytes: return to_bytes(value_ptr(self))

struct mat4:
    c0: vec4
    c1: vec4
    c2: vec4
    c3: vec4
    def __init__(self, a=None, b=None, c=None, d=None, e=None, f=None, g=None, h=None, i=None, j=None, k=None, l=None, m=None, n=None, o=None, p=None):
        if p is not None:
            self.c0 = vec4(a, b, c, d)
            self.c1 = vec4(e, f, g, h)
            self.c2 = vec4(i, j, k, l)
            self.c3 = vec4(m, n, o, p)
        elif d is not None:
            self.c0 = vec4(a)
            self.c1 = vec4(b)
            self.c2 = vec4(c)
            self.c3 = vec4(d)
        elif a is None:
            self.c0 = vec4(1, 0, 0, 0)
            self.c1 = vec4(0, 1, 0, 0)
            self.c2 = vec4(0, 0, 1, 0)
            self.c3 = vec4(0, 0, 0, 1)
        elif hasattr(a, "c3"):
            self.c0 = a.c0
            self.c1 = a.c1
            self.c2 = a.c2
            self.c3 = a.c3
        elif hasattr(a, "c2"):
            self.c0 = vec4(a.c0, 0)
            self.c1 = vec4(a.c1, 0)
            self.c2 = vec4(a.c2, 0)
            self.c3 = vec4(0, 0, 0, 1)
        elif isinstance(a, (int, float, f32, i32, u32, u8)):
            self.c0 = vec4(a, 0, 0, 0)
            self.c1 = vec4(0, a, 0, 0)
            self.c2 = vec4(0, 0, a, 0)
            self.c3 = vec4(0, 0, 0, a)
        elif isinstance(a, quat):
            r = mat3(a)
            self.c0 = vec4(r.c0, 0)
            self.c1 = vec4(r.c1, 0)
            self.c2 = vec4(r.c2, 0)
            self.c3 = vec4(0, 0, 0, 1)
        else:
            v = _flat(a, 16)
            self.c0 = vec4(v[0], v[1], v[2], v[3])
            self.c1 = vec4(v[4], v[5], v[6], v[7])
            self.c2 = vec4(v[8], v[9], v[10], v[11])
            self.c3 = vec4(v[12], v[13], v[14], v[15])
    @inline
    def _at(self, v: vec4) -> vec4:
        a, b, c, d = self.c0, self.c1, self.c2, self.c3
        return vec4(a.x * v.x + b.x * v.y + (c.x * v.z + d.x * v.w), a.y * v.x + b.y * v.y + (c.y * v.z + d.y * v.w),
                    a.z * v.x + b.z * v.y + (c.z * v.z + d.z * v.w), a.w * v.x + b.w * v.y + (c.w * v.z + d.w * v.w))
    def _left(self, v: vec4) -> vec4: return vec4(dot(v, self.c0), dot(v, self.c1), dot(v, self.c2), dot(v, self.c3))
    @inline
    def __mul__(self, o):
        if isinstance(o, vec4): return self._at(o)
        elif isinstance(o, mat4): return _product(self, o)
        elif isinstance(o, vec3): static_error("mat4 * vec3 has no meaning: write m * vec4(v, 1) for a point, m * vec4(v, 0) for a direction")
        else:
            k = _factor(o)
            return mat4(self.c0 * k, self.c1 * k, self.c2 * k, self.c3 * k)
    def __rmul__(self, o) -> mat4: return self * _factor(o)
    def __matmul__(self, o): return self * o
    def __truediv__(self, o) -> mat4: return self * (1 / _factor(o))
    def __add__(self, o: mat4) -> mat4: return mat4(self.c0 + o.c0, self.c1 + o.c1, self.c2 + o.c2, self.c3 + o.c3)
    def __sub__(self, o: mat4) -> mat4: return mat4(self.c0 - o.c0, self.c1 - o.c1, self.c2 - o.c2, self.c3 - o.c3)
    def __neg__(self) -> mat4: return mat4(-self.c0, -self.c1, -self.c2, -self.c3)
    def __len__(self) -> int: return 4
    def __iter__(self):
        yield self.c0
        yield self.c1
        yield self.c2
        yield self.c3
    @inline
    def __getitem__(self, i):
        if isinstance(i, tuple): return self[i[0]][i[1]]
        elif i == 0 or i == -4: return self.c0
        elif i == 1 or i == -3: return self.c1
        elif i == 2 or i == -2: return self.c2
        elif i == 3 or i == -1: return self.c3
        else: _v.outside(i, 4)
    @inline
    def __setitem__(self, i, v):
        if isinstance(i, tuple):
            c = self[i[0]]
            c[i[1]] = v
            self[i[0]] = c
        elif i == 0 or i == -4: self.c0 = vec4(v)
        elif i == 1 or i == -3: self.c1 = vec4(v)
        elif i == 2 or i == -2: self.c2 = vec4(v)
        elif i == 3 or i == -1: self.c3 = vec4(v)
        else: _v.outside(i, 4)
    def __repr__(self) -> str: return f"mat4x4({_column(self.c0)}, {_column(self.c1)}, {_column(self.c2)}, {_column(self.c3)})"
    def __str__(self) -> str:
        return "\n".join([f"[ {_v.text(self.c0[r]):>12} ][ {_v.text(self.c1[r]):>12} ][ {_v.text(self.c2[r]):>12} ][ {_v.text(self.c3[r]):>12} ]" for r in range(4)])
    def to_list(self) -> list[list[f32]]: return [self.c0.to_list(), self.c1.to_list(), self.c2.to_list(), self.c3.to_list()]
    def to_bytes(self) -> bytes: return to_bytes(value_ptr(self))

# Inline: as a call it costs three to seven times as much, because the numbers go through the stack in pieces of 32 bytes that were written in pieces
# of 16, and the processor waits for each of them
@inline
def _product(m: mat4, o: mat4) -> mat4: return mat4(m._at(o.c0), m._at(o.c1), m._at(o.c2), m._at(o.c3))
@inline
def _factor(x) -> f32:
    if isinstance(x, (int, float, f32, i8, u8, i16, u16, i32, u32, u64)): return f32(x)
    else: static_error(f"a matrix and {type(x)} cannot be multiplied")
def _column(v) -> str: return "( " + ", ".join([_v.text(x) for x in v]) + " )"
# The numbers of a list of numbers or of a list of columns
def _flat(a, n: int) -> list[float]:
    out: list[float] = []
    for x in a:
        if isinstance(x, (int, float, f32)): out.append(float(x))
        else:
            for y in x: out.append(float(y))
    _v.need(len(out), n)
    return out

def transpose(m):
    if isinstance(m, mat4):
        a, b, c, d = m.c0, m.c1, m.c2, m.c3
        return mat4(a.x, b.x, c.x, d.x, a.y, b.y, c.y, d.y, a.z, b.z, c.z, d.z, a.w, b.w, c.w, d.w)
    elif isinstance(m, mat3): return mat3(m.c0.x, m.c1.x, m.c2.x, m.c0.y, m.c1.y, m.c2.y, m.c0.z, m.c1.z, m.c2.z)
    else: return mat2(m.c0.x, m.c1.x, m.c0.y, m.c1.y)
def determinant(m) -> f32:
    if isinstance(m, mat4):
        a, b, c, d = m.c0, m.c1, m.c2, m.c3
        s0, s1, s2 = a.x * b.y - b.x * a.y, a.x * b.z - b.x * a.z, a.x * b.w - b.x * a.w
        s3, s4, s5 = a.y * b.z - b.y * a.z, a.y * b.w - b.y * a.w, a.z * b.w - b.z * a.w
        t0, t1, t2 = c.x * d.y - d.x * c.y, c.x * d.z - d.x * c.z, c.x * d.w - d.x * c.w
        t3, t4, t5 = c.y * d.z - d.y * c.z, c.y * d.w - d.y * c.w, c.z * d.w - d.z * c.w
        return s0 * t5 - s1 * t4 + s2 * t3 + s3 * t2 - s4 * t1 + s5 * t0
    elif isinstance(m, mat3): return dot(m.c0, cross(m.c1, m.c2))
    else: return m.c0.x * m.c1.y - m.c1.x * m.c0.y
# Of a matrix or quaternion. The determinants of the upper and the lower half give all the parts of a 4 x 4 inverse
# (Not inline, unlike the products: inside of a loop gcc 13 needs a third more instructions for it.)
@noinline
def inverse(m):
    if isinstance(m, mat4):
        a, b, c, d = m.c0, m.c1, m.c2, m.c3
        s0, s1, s2 = a.x * b.y - b.x * a.y, a.x * b.z - b.x * a.z, a.x * b.w - b.x * a.w
        s3, s4, s5 = a.y * b.z - b.y * a.z, a.y * b.w - b.y * a.w, a.z * b.w - b.z * a.w
        t0, t1, t2 = c.x * d.y - d.x * c.y, c.x * d.z - d.x * c.z, c.x * d.w - d.x * c.w
        t3, t4, t5 = c.y * d.z - d.y * c.z, c.y * d.w - d.y * c.w, c.z * d.w - d.z * c.w
        k = _one_over(s0 * t5 - s1 * t4 + s2 * t3 + s3 * t2 - s4 * t1 + s5 * t0)
        return mat4(vec4(b.y * t5 - b.z * t4 + b.w * t3, a.z * t4 - a.y * t5 - a.w * t3, d.y * s5 - d.z * s4 + d.w * s3, c.z * s4 - c.y * s5 - c.w * s3) * k,
                    vec4(b.z * t2 - b.x * t5 - b.w * t1, a.x * t5 - a.z * t2 + a.w * t1, d.z * s2 - d.x * s5 - d.w * s1, c.x * s5 - c.z * s2 + c.w * s1) * k,
                    vec4(b.x * t4 - b.y * t2 + b.w * t0, a.y * t2 - a.x * t4 - a.w * t0, d.x * s4 - d.y * s2 + d.w * s0, c.y * s2 - c.x * s4 - c.w * s0) * k,
                    vec4(b.y * t1 - b.x * t3 - b.z * t0, a.x * t3 - a.y * t1 + a.z * t0, d.y * s1 - d.x * s3 - d.z * s0, c.x * s3 - c.y * s1 + c.z * s0) * k)
    elif isinstance(m, mat3):
        x, y, z = cross(m.c1, m.c2), cross(m.c2, m.c0), cross(m.c0, m.c1)
        return transpose(mat3(x, y, z)) * _one_over(dot(m.c0, x))
    elif isinstance(m, mat2): return mat2(m.c1.y, -m.c0.y, -m.c1.x, m.c0.x) * _one_over(determinant(m))
    else: return conjugate(m) / dot(m, m)
@inline
def _one_over(d: f32) -> f32:
    if d == 0: raise ZeroDivisionError("a matrix whose determinant is 0 has no inverse")
    return 1 / d
# For normals: transpose(inverse(m))
def inverseTranspose(m): return transpose(inverse(m))
# The inverse of a matrix that turns, scales and moves (its last row is 0 0 0 1); faster
def affineInverse(m: mat4) -> mat4:
    r = inverse(mat3(m))
    return mat4(vec4(r.c0, 0), vec4(r.c1, 0), vec4(r.c2, 0), vec4(-(r * m.c3.xyz), 1))
# Element by element
def matrixCompMult(a, b):
    if isinstance(a, mat4): return mat4(a.c0 * b.c0, a.c1 * b.c1, a.c2 * b.c2, a.c3 * b.c3)
    elif isinstance(a, mat3): return mat3(a.c0 * b.c0, a.c1 * b.c1, a.c2 * b.c2)
    else: return mat2(a.c0 * b.c0, a.c1 * b.c1)
# The matrix whose element [c, r] is a[r] * b[c]
def outerProduct(a, b):
    if isinstance(a, vec4): return mat4(a * b.x, a * b.y, a * b.z, a * b.w)
    elif isinstance(a, vec3): return mat3(a * b.x, a * b.y, a * b.z)
    else: return mat2(a * b.x, a * b.y)
# column(m, i) is m[i], column(m, i, v) is m with another one; row works in the same way
def column(m, i: int, v=None):
    if v is None: return m[i]
    else:
        m[i] = v
        return m
def row(m, i: int, v=None):
    if v is None: return transpose(m)[i]
    else:
        t = transpose(m)
        t[i] = v
        return transpose(t)

# ---------------------------------------------------------------- matrices that move, turn and scale
# With a matrix as the first argument the result is that matrix times the new one, so the new one acts first.

@inline
def translate(m, v=None) -> mat4:
    if v is None: return mat4(vec4(1, 0, 0, 0), vec4(0, 1, 0, 0), vec4(0, 0, 1, 0), vec4(vec3(m), 1))
    else: return mat4(m.c0, m.c1, m.c2, m._at(vec4(vec3(v), 1)))
@inline
def scale(m, v=None) -> mat4:
    if v is None:
        k = vec3(m)
        return mat4(vec4(k.x, 0, 0, 0), vec4(0, k.y, 0, 0), vec4(0, 0, k.z, 0), vec4(0, 0, 0, 1))
    else:
        k = vec3(v)
        return mat4(m.c0 * k.x, m.c1 * k.y, m.c2 * k.z, m.c3)
# rotate(angle, axis), rotate(mat4, angle, axis), rotate(quat, angle, axis), rotate(vec3, angle, axis), rotate(vec2, angle)
@inline
def rotate(m, angle, axis=None):
    if isinstance(m, mat4):
        r = _turn(float(angle), vec3(axis))
        return mat4(m._at(vec4(r.c0, 0)), m._at(vec4(r.c1, 0)), m._at(vec4(r.c2, 0)), m.c3)
    elif isinstance(m, quat): return m * angleAxis(angle, normalize(vec3(axis)))
    elif isinstance(m, vec3): return _turn(float(angle), vec3(axis)) * m
    elif isinstance(m, vec2):
        c, s = f32(_v.__builtin_cos(float(angle))), f32(_v.__builtin_sin(float(angle)))
        return vec2(m.x * c - m.y * s, m.x * s + m.y * c)
    else: return mat4(_turn(float(m), vec3(angle)))
@inline
def _turn(angle: float, axis: vec3) -> mat3:
    c, s = f32(_v.__builtin_cos(angle)), f32(_v.__builtin_sin(angle))
    a = normalize(axis)
    t = a * (1 - c)
    return mat3(c + t.x * a.x, t.x * a.y + s * a.z, t.x * a.z - s * a.y,
                t.y * a.x - s * a.z, c + t.y * a.y, t.y * a.z + s * a.x,
                t.z * a.x + s * a.y, t.z * a.y - s * a.x, c + t.z * a.z)

# The view from `eye` towards `center`; `up` is any direction that points upwards on the screen. The camera looks along -z, x is to the right
@inline
def lookAt(eye, center, up) -> mat4:
    e = vec3(eye)
    f = normalize(vec3(center) - e)
    s = normalize(cross(f, vec3(up)))
    u = cross(s, f)
    return mat4(s.x, u.x, -f.x, 0, s.y, u.y, -f.y, 0, s.z, u.z, -f.z, 0, -dot(s, e), -dot(u, e), dot(f, e), 1)
def lookAtRH(eye, center, up) -> mat4: return lookAt(eye, center, up)
def lookAtLH(eye, center, up) -> mat4:
    e = vec3(eye)
    f = normalize(vec3(center) - e)
    s = normalize(cross(vec3(up), f))
    u = cross(f, s)
    return mat4(s.x, u.x, f.x, 0, s.y, u.y, f.y, 0, s.z, u.z, f.z, 0, -dot(s, e), -dot(u, e), -dot(f, e), 1)

# fovy: the whole vertical angle; aspect: width / height
def perspective(fovy: float, aspect: float, near: float, far: float) -> mat4:
    t = _v.__builtin_tan(fovy / 2)
    return mat4(vec4(1 / (aspect * t), 0, 0, 0), vec4(0, 1 / t, 0, 0), vec4(0, 0, -(far + near) / (far - near), -1), vec4(0, 0, -2 * far * near / (far - near), 0))
def perspectiveNO(fovy: float, aspect: float, near: float, far: float) -> mat4: return perspective(fovy, aspect, near, far)
# Depth from 0 (near) to 1 (far). With near and far exchanged from 1 to 0, which is much more exact for things far away
def perspectiveZO(fovy: float, aspect: float, near: float, far: float) -> mat4:
    t = _v.__builtin_tan(fovy / 2)
    return mat4(vec4(1 / (aspect * t), 0, 0, 0), vec4(0, 1 / t, 0, 0), vec4(0, 0, far / (near - far), -1), vec4(0, 0, -(far * near) / (far - near), 0))
def perspectiveFov(fov: float, width: float, height: float, near: float, far: float) -> mat4: return perspective(fov, width / height, near, far)
def infinitePerspective(fovy: float, aspect: float, near: float) -> mat4:
    t = _v.__builtin_tan(fovy / 2)
    return mat4(vec4(1 / (aspect * t), 0, 0, 0), vec4(0, 1 / t, 0, 0), vec4(0, 0, -1, -1), vec4(0, 0, -2 * near, 0))
def ortho(left: float, right: float, bottom: float, top: float, near: float = -1.0, far: float = 1.0) -> mat4:
    w, h, d = right - left, top - bottom, far - near
    return mat4(vec4(2 / w, 0, 0, 0), vec4(0, 2 / h, 0, 0), vec4(0, 0, -2 / d, 0), vec4(-(right + left) / w, -(top + bottom) / h, -(far + near) / d, 1))
def orthoNO(left: float, right: float, bottom: float, top: float, near: float, far: float) -> mat4: return ortho(left, right, bottom, top, near, far)
def orthoZO(left: float, right: float, bottom: float, top: float, near: float, far: float) -> mat4:
    w, h, d = right - left, top - bottom, far - near
    return mat4(vec4(2 / w, 0, 0, 0), vec4(0, 2 / h, 0, 0), vec4(0, 0, -1 / d, 0), vec4(-(right + left) / w, -(top + bottom) / h, -near / d, 1))
def frustum(left: float, right: float, bottom: float, top: float, near: float, far: float) -> mat4:
    w, h, d = right - left, top - bottom, far - near
    return mat4(vec4(2 * near / w, 0, 0, 0), vec4(0, 2 * near / h, 0, 0), vec4((right + left) / w, (top + bottom) / h, -(far + near) / d, -1), vec4(0, 0, -2 * far * near / d, 0))
# From the world to the window and back; viewport is (x, y, width, height), the depth in the window goes from 0 to 1
def project(obj, model: mat4, proj: mat4, viewport) -> vec3:
    p, v = proj * (model * vec4(vec3(obj), 1)), vec4(viewport)
    q = p.xyz / p.w * 0.5 + 0.5
    return vec3(q.x * v.z + v.x, q.y * v.w + v.y, q.z)
def unProject(win, model: mat4, proj: mat4, viewport) -> vec3:
    w, v = vec3(win), vec4(viewport)
    p = inverse(proj * model) * vec4((w.x - v.x) / v.z * 2 - 1, (w.y - v.y) / v.w * 2 - 1, w.z * 2 - 1, 1)
    return p.xyz / p.w
def pickMatrix(center, delta, viewport) -> mat4:
    c, d, v = vec2(center), vec2(delta), vec4(viewport)
    return scale(translate(vec3((v.z - 2 * (c.x - v.x)) / d.x, (v.w - 2 * (c.y - v.y)) / d.y, 0)), vec3(v.z / d.x, v.w / d.y, 1))

# ---------------------------------------------------------------- quaternions

struct quat:
    x: f32
    y: f32
    z: f32
    w: f32
    # quat(), quat(w, x, y, z), quat(w, a_vec3), quat(angles around x, y and z as a vec3), quat(matrix)
    def __init__(self, w=None, x=None, y=None, z=None):
        if w is None:
            self.x = 0
            self.y = 0
            self.z = 0
            self.w = 1
        elif z is not None:
            self.x = f32(x)
            self.y = f32(y)
            self.z = f32(z)
            self.w = f32(w)
        elif x is not None:
            self.x = x.x
            self.y = x.y
            self.z = x.z
            self.w = f32(w)
        elif isinstance(w, quat):
            self.x = w.x
            self.y = w.y
            self.z = w.z
            self.w = w.w
        elif hasattr(w, "c2"): self.w, self.x, self.y, self.z = _from_matrix(mat3(w))
        else:
            h = vec3(w) * 0.5
            c, s = cos(h), sin(h)
            self.w = c.x * c.y * c.z + s.x * s.y * s.z
            self.x = s.x * c.y * c.z - c.x * s.y * s.z
            self.y = c.x * s.y * c.z + s.x * c.y * s.z
            self.z = c.x * c.y * s.z - s.x * s.y * c.z
    @inline
    def _new(self, x, y, z, w) -> quat: return quat(w, x, y, z)
    def _left(self, v): return inverse(self) * v
    @inline
    def __mul__(self, o):
        if isinstance(o, quat):
            return quat(self.w * o.w - self.x * o.x - self.y * o.y - self.z * o.z, self.w * o.x + self.x * o.w + self.y * o.z - self.z * o.y,
                        self.w * o.y + self.y * o.w + self.z * o.x - self.x * o.z, self.w * o.z + self.z * o.w + self.x * o.y - self.y * o.x)
        elif isinstance(o, vec3):
            u = vec3(self.x, self.y, self.z)
            t = cross(u, o)
            return o + (t * self.w + cross(u, t)) * 2
        elif isinstance(o, vec4): return vec4(self * o.xyz, o.w)
        else:
            k = _factor(o)
            return quat(self.w * k, self.x * k, self.y * k, self.z * k)
    def __rmul__(self, o) -> quat: return self * _factor(o)
    def __matmul__(self, o): return self * o
    def __truediv__(self, o) -> quat: return self * (1 / _factor(o))
    @inline
    def __add__(self, o: quat) -> quat: return quat(self.w + o.w, self.x + o.x, self.y + o.y, self.z + o.z)
    @inline
    def __sub__(self, o: quat) -> quat: return quat(self.w - o.w, self.x - o.x, self.y - o.y, self.z - o.z)
    @inline
    def __neg__(self) -> quat: return quat(-self.w, -self.x, -self.y, -self.z)
    def __len__(self) -> int: return 4
    # As in memory: x, y, z, w
    def __getitem__(self, i: int) -> f32: return vec4(self.x, self.y, self.z, self.w)[i]
    def __iter__(self):
        yield self.x
        yield self.y
        yield self.z
        yield self.w
    def __repr__(self) -> str: return f"quat( {_v.text(self.w)}, {_v.text(self.x)}, {_v.text(self.y)}, {_v.text(self.z)} )"
    def __str__(self) -> str: return f"quat( {_v.text(self.w):>12}, {_v.text(self.x):>12}, {_v.text(self.y):>12}, {_v.text(self.z):>12} )"
    def to_list(self) -> list[f32]: return [self.w, self.x, self.y, self.z]
    def to_tuple(self) -> (f32, f32, f32, f32): return (self.w, self.x, self.y, self.z)
    def to_bytes(self) -> bytes: return to_bytes([self.x, self.y, self.z, self.w])

def _from_matrix(m: mat3) -> (f32, f32, f32, f32):
    a, b, c = m.c0, m.c1, m.c2
    # the largest of the four components first, for the smallest error
    t = [a.x + b.y + c.z, a.x - b.y - c.z, b.y - a.x - c.z, c.z - a.x - b.y]
    k = 0
    for i in range(1, 4):
        if t[i] > t[k]: k = i
    big = _v.sqrtf(t[k] + 1) * 0.5
    f = 0.25 / big
    if k == 0: return (big, (b.z - c.y) * f, (c.x - a.z) * f, (a.y - b.x) * f)
    if k == 1: return ((b.z - c.y) * f, big, (a.y + b.x) * f, (c.x + a.z) * f)
    if k == 2: return ((c.x - a.z) * f, (a.y + b.x) * f, big, (b.z + c.y) * f)
    return ((a.y - b.x) * f, (c.x + a.z) * f, (b.z + c.y) * f, big)

def quat_cast(m) -> quat: return quat(m)
def mat3_cast(q: quat) -> mat3: return mat3(q)
def mat4_cast(q: quat) -> mat4: return mat4(q)
# The turn by `angle` around the axis, a vector of length 1
def angleAxis(angle, axis) -> quat:
    h = float(angle) / 2
    return quat(_v.__builtin_cos(h), vec3(axis) * _v.__builtin_sin(h))
def angle(q: quat) -> f32:
    n = _v.sqrtf(q.x * q.x + q.y * q.y + q.z * q.z)
    return 2 * _v.atan2f(n, q.w)
def axis(q: quat) -> vec3:
    n = 1 - q.w * q.w
    return vec3(0, 0, 1) if n <= 0 else vec3(q.x, q.y, q.z) / _v.sqrtf(n)
@inline
def conjugate(q: quat) -> quat: return quat(q.w, -q.x, -q.y, -q.z)
# The way from a to b at constant speed, on the shorter side
def slerp(a: quat, b: quat, t) -> quat:
    k = f32(t)
    c = dot(a, b)
    e = -b if c < 0 else b
    c = -c if c < 0 else c
    if c > 0.9999999: return a * (1 - k) + e * k
    w = _v.acosf(c)
    return (a * _v.sinf((1 - k) * w) + e * _v.sinf(k * w)) / _v.sinf(w)
# Angles around x, y and z: quat(eulerAngles(q)) is q again
def eulerAngles(q: quat) -> vec3: return vec3(pitch(q), yaw(q), roll(q))
def pitch(q: quat) -> f32:
    y, x = 2 * (q.y * q.z + q.w * q.x), q.w * q.w - q.x * q.x - q.y * q.y + q.z * q.z
    return 2 * _v.atan2f(q.x, q.w) if abs(x) < 1e-7 and abs(y) < 1e-7 else _v.atan2f(y, x)
def yaw(q: quat) -> f32: return _v.asinf(clamp(2 * (q.w * q.y - q.x * q.z), -1, 1))
def roll(q: quat) -> f32:
    y, x = 2 * (q.x * q.y + q.w * q.z), q.w * q.w + q.x * q.x - q.y * q.y - q.z * q.z
    return f32(0) if abs(x) < 1e-7 and abs(y) < 1e-7 else _v.atan2f(y, x)
# The shortest turn that brings the direction a to the direction b; both of length 1
def rotation(a: vec3, b: vec3) -> quat:
    c = dot(a, b)
    if c < -0.9999999:      # half a turn around any axis at a right angle
        n = cross(vec3(0, 0, 1), a)
        if length2(n) < 1e-7: n = cross(vec3(1, 0, 0), a)
        return angleAxis(3.141592653589793, normalize(n))
    s = _v.sqrtf((1 + c) * 2)
    return quat(s * 0.5, cross(a, b) / s)
def quatLookAt(direction: vec3, up: vec3) -> quat:
    z = -direction
    x = normalize(cross(up, z))
    return quat(mat3(x, cross(z, x), z))

# ---------------------------------------------------------------- packed into one int, for vertices

# The bytes of a u8vec4 (or i8vec4) with x in the lowest one; 1.0 is 255 (127)
def packUnorm4x8(v: vec4) -> int: return _pack(v, 8, 255, 0)
def packSnorm4x8(v: vec4) -> int: return _pack(v, 8, 127, -1)
def unpackUnorm4x8(p: int) -> vec4: return vec4(p & 255, p >> 8 & 255, p >> 16 & 255, p >> 24 & 255) / 255
def unpackSnorm4x8(p: int) -> vec4: return max(vec4(_signed(p, 8), _signed(p >> 8, 8), _signed(p >> 16, 8), _signed(p >> 24, 8)) / 127, -1)
def packUnorm2x16(v: vec2) -> int: return _pack(vec4(v, 0, 0), 16, 65535, 0)
def packSnorm2x16(v: vec2) -> int: return _pack(vec4(v, 0, 0), 16, 32767, -1)
def unpackUnorm2x16(p: int) -> vec2: return vec2(p & 65535, p >> 16 & 65535) / 65535
def unpackSnorm2x16(p: int) -> vec2: return max(vec2(_signed(p, 16), _signed(p >> 16, 16)) / 32767, -1)
# Three numbers of 10 bits and one of 2: the attribute type GL_INT_2_10_10_10_REV
def packSnorm3x10_1x2(v: vec4) -> int:
    return _pack(vec4(v.x, 0, 0, 0), 10, 511, -1) | _pack(vec4(v.y, 0, 0, 0), 10, 511, -1) << 10 | _pack(vec4(v.z, 0, 0, 0), 10, 511, -1) << 20 | _pack(vec4(v.w, 0, 0, 0), 2, 1, -1) << 30
def _pack(v: vec4, bits: int, most: int, least: f32) -> int:
    out = 0
    for i in range(32 // bits if bits != 10 and bits != 2 else 1):
        if i < 4: out |= (int(_v.glb_roundf(clamp(v[i], least, f32(1)) * f32(most))) & (1 << bits) - 1) << i * bits
    return out
def _signed(x: int, bits: int) -> int:
    k = 1 << bits - 1
    return (x & 2 * k - 1 ^ k) - k

# ---------------------------------------------------------------- numbers and bytes

# ---------------------------------------------------------------- whole lists (not in GLM)
# The same numbers as the single functions, several times as fast: nothing that could stop is asked inside of the loops. With `out` the results go into that list, which
# may be the one they come from; it is the result, too. Where a divisor is 0 the exception comes after the whole list is done.

def _room[T](n: int, zero: T, out: list[T]?) -> list[T]:
    if out is None: return [zero] * n
    if len(out) != n: raise ValueError(f"{n} results do not fit into a list of {len(out)}")
    return out
def _points(m: mat4, p: list[vec3], r: list[vec3], w: f32):
    a, b, c = m.c0.x, m.c0.y, m.c0.z
    e, f, g = m.c1.x, m.c1.y, m.c1.z
    i, j, k = m.c2.x, m.c2.y, m.c2.z
    q, s, t = m.c3.x * w, m.c3.y * w, m.c3.z * w
    for n in range(len(p)):
        x = p[n].x
        y = p[n].y
        z = p[n].z
        r[n] = vec3(a * x + e * y + (i * z + q), b * x + f * y + (j * z + s), c * x + g * y + (k * z + t))
# (m * vec4(p, 1)).xyz for every point: for matrices that move, turn and scale
def transform_points(m: mat4, points: list[vec3], out: list[vec3]? = None) -> list[vec3]:
    r = _room(len(points), vec3(0), out)
    _points(m, points, r, 1)
    return r
# (m * vec4(v, 0)).xyz: directions, which are not moved
def transform_directions(m: mat4, directions: list[vec3], out: list[vec3]? = None) -> list[vec3]:
    r = _room(len(directions), vec3(0), out)
    _points(m, directions, r, 0)
    return r
# The same divided by the fourth number: from the world to the screen
def project_points(m: mat4, points: list[vec3], out: list[vec3]? = None) -> list[vec3]:
    r = _room(len(points), vec3(0), out)
    a, b, c, d = m.c0.x, m.c0.y, m.c0.z, m.c0.w
    e, f, g, h = m.c1.x, m.c1.y, m.c1.z, m.c1.w
    i, j, k, l = m.c2.x, m.c2.y, m.c2.z, m.c2.w
    q, s, t, u = m.c3.x, m.c3.y, m.c3.z, m.c3.w
    none = u32(0)
    for n in range(len(points)):
        x = points[n].x
        y = points[n].y
        z = points[n].z
        w = d * x + h * y + (l * z + u)
        none |= u32(w == 0)
        o = f32(1) if w == 0 else w
        r[n] = vec3((a * x + e * y + (i * z + q)) / o, (b * x + f * y + (j * z + s)) / o, (c * x + g * y + (k * z + t)) / o)
    if none: raise ZeroDivisionError("a point lies in the plane of the eye")
    return r
def normalize_all(vectors: list[vec3], out: list[vec3]? = None) -> list[vec3]:
    r = _room(len(vectors), vec3(0), out)
    none = u32(0)
    for n in range(len(vectors)):
        x = vectors[n].x
        y = vectors[n].y
        z = vectors[n].z
        l = _v.sqrtf(x * x + y * y + z * z)
        none |= u32(l == 0)
        k = 1 / (f32(1) if l == 0 else l)
        r[n] = vec3(x * k, y * k, z * k)
    if none: raise ZeroDivisionError("a vector without length has no direction")
    return r
# m * each of the matrices
@inline
def _column_of(a: vec4, b: vec4, c: vec4, d: vec4, v: vec4) -> vec4: return a * v.x + b * v.y + (c * v.z + d * v.w)
def multiply_all(m: mat4, matrices: list[mat4], out: list[mat4]? = None) -> list[mat4]:
    r = _room(len(matrices), mat4(0.0), out)
    a, b, c, d = m.c0, m.c1, m.c2, m.c3
    for n in range(len(matrices)):
        o = matrices[n]
        r[n] = mat4(_column_of(a, b, c, d, o.c0), _column_of(a, b, c, d, o.c1), _column_of(a, b, c, d, o.c2), _column_of(a, b, c, d, o.c3))
    return r

# All components one after another, for uniforms: list[f32] for the types without a letter in front
def value_ptr(v):
    if hasattr(v, "c3"): return [*v.c0.to_list(), *v.c1.to_list(), *v.c2.to_list(), *v.c3.to_list()]
    elif hasattr(v, "c2"): return [*v.c0.to_list(), *v.c1.to_list(), *v.c2.to_list()]
    elif hasattr(v, "c0"): return [*v.c0.to_list(), *v.c1.to_list()]
    elif isinstance(v, quat): return [v.x, v.y, v.z, v.w]
    else: return v.to_list()

def pi() -> float: return 3.141592653589793
def two_pi() -> float: return 6.283185307179586
def half_pi() -> float: return 1.5707963267948966
def quarter_pi() -> float: return 0.7853981633974483
def one_over_pi() -> float: return 0.3183098861837907
def root_two() -> float: return 1.4142135623730951
def root_three() -> float: return 1.7320508075688772
def golden_ratio() -> float: return 1.618033988749895
def e() -> float: return 2.718281828459045
def epsilon() -> float: return 1.1920928955078125e-07       # of f32
