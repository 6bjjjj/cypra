# moderngl: drawing and computing with the graphics card

The names and the behaviour are those of the Python package [moderngl](https://moderngl.readthedocs.io). A program makes a `Context`, and everything else through it.

```python
import moderngl

ctx = moderngl.create_context(standalone=True)      # no window; for pictures, calculations and tests
prog = ctx.program(
    vertex_shader="""#version 330
        in vec2 in_pos; in vec3 in_color; out vec3 color; uniform float size;
        void main() { gl_Position = vec4(in_pos * size, 0.0, 1.0); color = in_color; }""",
    fragment_shader="""#version 330
        in vec3 color; out vec4 f_color;
        void main() { f_color = vec4(color, 1.0); }""")
corners = ctx.buffer([-1.0, -1.0, 1.0, 0.0, 0.0,    3.0, -1.0, 1.0, 0.0, 0.0,    -1.0, 3.0, 1.0, 0.0, 0.0])
vao = ctx.vertex_array(prog, [(corners, "2f 3f", "in_pos", "in_color")])
fbo = ctx.simple_framebuffer((64, 64))
fbo.use()
fbo.clear(0.0, 0.0, 0.0, 1.0)
prog["size"] = 1.0
vao.render(moderngl.TRIANGLES)
print(list(fbo.read((10, 10, 1, 1), components=3)), prog["size"].value, ctx.error)
```
```text
[255, 0, 0] (1.0,) GL_NO_ERROR
```

In a window: `pygame.display.set_mode((1280, 720), pygame.OPENGL | pygame.DOUBLEBUF, vsync=1)`, then `ctx = moderngl.create_context()`, draw into `ctx.screen`, and
`pygame.display.flip()` at the end of every frame. After a `VIDEORESIZE` event set `ctx.screen.viewport = (0, 0, event.w, event.h)`.

## What is there

| | |
|---|---|
| `ctx.buffer(data)`, `buffer(reserve=n, dynamic=True)` | `write read read_list read_to read_into write_part write_chunks read_chunks clear orphan bind_to_uniform_block bind_to_storage_buffer release`, `size glo` |
| `ctx.program(vertex_shader=, fragment_shader=, geometry_shader=, tess_..., varyings=)` | `prog["name"].value = ...` or `prog["name"] = ...`, `.write(bytes) .binding .location .dimension .array_length`; `prog.set(name, value)` skips names that are missing; `ctx.includes["x"]` for `#include "x"` |
| `ctx.vertex_array(prog, [(vbo, "3f 2f", "in_pos", "in_uv"), (inst, "16f/i", "in_model")], ibo)` | `render(mode, vertices, first=, instances=, base_vertex=, base_instance=)`, `render_indirect`, `transform`, `bind` |
| `ctx.texture(size, components, data, dtype="f1")`, `texture_array`, `texture3d`, `texture_cube`, `depth_texture`, `depth_texture_array`, `depth_texture_cube` | `use write read read_into build_mipmaps bind_to_image clear`, `filter repeat_x repeat_y anisotropy swizzle compare_func`, `.layer(i)`, `.level(i)`, `.face(i)` as targets |
| `ctx.framebuffer([colors...], depth)`, `simple_framebuffer`, `renderbuffer`, `depth_renderbuffer` | `use clear read read_into viewport scissor color_mask depth_mask discard`; `attachment=-1` reads the depth |
| `ctx.compute_shader(source)` | `run(x, y, z)`, `run_indirect(buffer)`, `local_size`; then `ctx.memory_barrier()` |
| `ctx.sampler`, `ctx.query(time=True)`, `ctx.timer()`, `ctx.fence()`, `ctx.scope(...)` | as `with query: ...` |
| settings | `enable disable enable_only blend_func blend_equation depth_func cull_face front_face wireframe polygon_offset line_width point_size viewport scissor` |

Types of formats: `f f1 f2 f8`, `i i1 i2`, `u u1 u2`, `ni1 ni2 nu1 nu2` (arrive as numbers from -1 or 0 to 1), `4x` leaves 4 bytes out; `/i` means one element per instance.

## For programs with much to draw

* **One buffer for many meshes**: `big = ctx.buffer_storage(reserve=256 << 20)`, `big.write_part(list, start, count, offset=bytes)` copies a piece of a list into it, and
  `vao.render_indirect(commands, count=n)` draws `n` pieces in one call. A command is five `u32`: indices, instances, first index, base vertex, base instance. With
  `#version 460` the shader knows `gl_DrawID` and `gl_BaseInstance`. `counts=buffer` takes the number of draws from a buffer that a compute shader has written.
* **Data of every frame**: `s = ctx.stream_buffer(bytes_per_frame)`; `s.begin()`, `at = s.write(list)`, draw with `first=` or `base_instance=at // stride`, `s.end()`. The memory is
  shared with the card, and a fence keeps the program from overwriting what is still being read. `ctx.mapped_buffer(size)` is the same without the ring.
* **Textures of blocks**: `t = ctx.texture_array((16, 16, n), 4, data)`, `t.build_mipmaps()`, `t.anisotropy = 16`. `levels=k` fixes the number of levels at once.
* **Far views**: `ctx.depth_texture(size, bits=32)` with `ctx.reversed_depth()`: near is 1, far is 0, cleared with `depth=0.0`; the matrix is `glm.perspectiveZO(fov, aspect, far, near)`.
* **Shadows**: `depth.compare_func = "<="` and a `sampler2DShadow`; `depth_texture_array` for several distances.
* **Time**: `t = ctx.timer()`, `with t: ...`, `t.ms` is the newest measurement that has arrived; it never waits.

## Every driver

A program gets the best context that the driver can make, from OpenGL 4.6 down to 3.3; `ctx.version_code` tells which. Nothing in this module needs more than 3.3 by itself, because what an older driver lacks is replaced:

| missing | instead |
|---|---|
| direct state access (4.5) | objects are bound first, and the module knows what it has changed |
| buffer storage (4.4): `mapped_buffer`, `stream_buffer` | ordinary memory; what has changed goes to the card before the next draw |
| `render_indirect` with `counts=` (4.6) | the number is fetched from the card, which waits for it |
| many draws from a buffer (4.3), `base_instance` (4.2) | one draw after the other; `gl_DrawID` stays 0 |
| copying, clearing and reading parts of textures (4.3 to 4.5) | through a framebuffer or through the memory of the program |
| a shader with a newer `#version` | it is translated as the version that the driver has, with everything that has become a part of OpenGL in between as extensions (`gl_BaseInstance` and `gl_DrawID` included). If that is not enough, the error says which version the shader wants and which one there is |

Compute shaders, storage buffers (4.3), tessellation, `reversed_depth()` (4.5) and texture handles cannot be replaced: they raise an error that names the version or the extension. Laptops with two cards use the fast one (see "Every card" in [gpu.md](gpu.md)). [quality.md](quality.md) is about holding the frame rate on all of them.
On Linux there is no window yet, but `create_context(standalone=True)` works, also without a screen (EGL).
`CYPRA_GL_MOST=330` makes a newer driver play an older one: this is how the replacements are tested (`tests/cards.py`).

## Mistakes

Sizes, ranges, names and types are checked before the driver sees them, and a shader that does not compile raises `moderngl.Error` with the log of the driver and the lines that it names.
Compile a program with `--debug` (or set the variable `CYPRA_GL_DEBUG=1`) and every call is checked by the driver itself; the call stack then shows the line of your program.
Reading outside of a buffer inside of a shader gives zeros. Objects are deleted when nothing refers to them any more; `release()` does it at once.

## Differences from Python

* Numbers have 4 bytes on the card: `list[float]` is sent as `f32`, `list[int]` as `i32`. `list[f32]`, `list[u8]`, `list[u16]` and lists of structs go as they are; so do the types of `glm`.
* `.value` reads a tuple of floats, also for one number (`prog["x"].value[0]`). `buffer.read_list(f32)` takes the place of `numpy.frombuffer`.
* Unknown attributes in `vertex_array` are an error; `skip_errors=True` ignores them (the driver removes attributes that a shader does not use).
* Objects switch to their own context by themselves; contexts made with `share=True` (and windows) use each other's buffers, textures and programs.

## Together with other modules

Every object has `glo`, its number in OpenGL. `ctx.external_buffer(glo)`, `external_texture(glo, size, components)`, `external_program(glo)` and `external_compute_shader(glo)` wrap what
somebody else has made, without owning it. After foreign OpenGL calls, `ctx.changed()` makes the module forget what it believes to be bound.
