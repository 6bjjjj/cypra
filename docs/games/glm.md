# glm: vectors, matrices, quaternions

The names are those of GLM (C++) and PyGLM (Python). Everything is a struct of `f32`: copying is assignment, a list of them has no gaps.

```python
import glm
from glm import vec3, vec4

model = glm.rotate(glm.translate(vec3(0, 1, 0)), glm.radians(45), vec3(0, 1, 0))
view = glm.lookAt(vec3(0, 2, 5), vec3(0), vec3(0, 1, 0))
mvp = glm.perspective(glm.radians(70), 16 / 9, 0.1, 1000) * view * model
p = mvp * vec4(1, 2, 3, 1)
print(repr(p.xyz / p.w))
print(glm.normalize(vec3(3, 0, 4)).to_list(), glm.dot(vec3(1, 2, 3), vec3(4, 5, 6)), glm.ivec3(-1, 17, 33) // 16 == glm.ivec3(-1, 1, 2))
```

* **Types**: `vec2 vec3 vec4` (f32), `dvec` (float), `ivec` (i32), `uvec` (u32), `bvec` (bool), `u8vec4`; `mat2 mat3 mat4 quat`.
  12 bytes for a `vec3`, 64 for a `mat4` (four columns `c0`..`c3`), a `quat` lies in memory as x, y, z, w.
* **Making**: `vec3()`, `vec3(1)`, `vec3(1, 2, 3)`, `vec3(a_vec2, 3)`, `vec3(a_vec4)`, `vec3([1, 2, 3])`; `mat4()` is the unit matrix, `mat4(quat)`, `mat4(mat3)`.
* **Operators** work component by component, with a vector of the same type or a number: `+ - * / // % **`, for integers also `& | ^ ~ << >>`.
  `mat * vec`, `mat * mat`, `quat * quat`, `quat * vec3`. Different types do not mix: convert with `vec3(v)`.
* **Elements**: `v.x`, `v[0]`, `v.xy`, `v.xz`, `v.xyz`, `v.zw`, `v.r` ... `v.a`; `m[3]` is a copy of a column, `m[3, 0] = 5` changes an element.
* **Moving**: `translate scale rotate` (alone, or with a matrix first), `lookAt perspective perspectiveZO infinitePerspective ortho orthoZO frustum project unProject pickMatrix`.
  Depth goes from -1 to 1; for depth from 0 to 1 take the functions with `ZO`. `perspectiveZO(fov, aspect, far, near)`, near and far exchanged, is the most exact choice for a far view.
* **Matrices**: `inverse affineInverse inverseTranspose transpose determinant row column outerProduct matrixCompMult`.
* **Quaternions**: `angleAxis angle axis slerp eulerAngles pitch yaw roll rotation quatLookAt quat_cast mat3_cast mat4_cast conjugate inverse`.
* **Components**: `abs sign floor ceil trunc fract round roundEven min max clamp mix step smoothstep mod sqrt inversesqrt pow exp log sin cos tan asin acos atan radians degrees`,
  `convertLinearToSRGB convertSRGBToLinear`; comparisons `lessThan ... equal notEqual` give a `bvec`, `any` and `all` a bool.
* **Bytes**: `v.to_bytes()`, `glm.to_bytes(list of numbers)`, `glm.value_ptr(m)` (a `list[f32]`), `packUnorm4x8 packSnorm4x8 packUnorm2x16 packSnorm2x16 packSnorm3x10_1x2`.

Differences from PyGLM: a division by zero, `normalize(vec3(0))` and the inverse of a singular matrix raise `ZeroDivisionError` instead of giving nan; `m[3][0] = 5` changes only a copy.

Speed (one core, against C++ with the same structs, gcc -O3): `mat4 * mat4` 5.9 ns (C++ 5.0); a point through a matrix with division 3.4 ns (1.5: C++ does four points
at once, Cypra tests every divisor for zero); `inverse(mat4)` 20 ns (8).
