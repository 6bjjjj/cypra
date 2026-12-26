# error: both functions of a program share their uniforms
import gpu
from glm import vec2, vec3, vec4
struct A:
    position: vec4
    uv: vec2
@vertex
def corners(p: vec2, size: f32) -> A: return A(vec4(p * size, 0, 1), p)
@fragment
def paint(a: A, size: vec3) -> vec4: return vec4(size, a.uv.x)
class Context:
    def program(self, vertex_shader: str, fragment_shader: str) -> int: return 0
print(gpu.program(Context(), corners, paint))
