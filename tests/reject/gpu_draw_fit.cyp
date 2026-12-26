# error: reads the field 'color', which 'corners' does not hand on
import gpu
from glm import vec2, vec3, vec4
struct A:
    position: vec4
    uv: vec2
struct B:
    position: vec4
    color: vec3
@vertex
def corners(p: vec2) -> A: return A(vec4(p, 0, 1), p)
@fragment
def paint(b: B) -> vec4: return vec4(b.color, 1)
class Context:
    def program(self, vertex_shader: str, fragment_shader: str) -> int: return 0
print(gpu.program(Context(), corners, paint))
