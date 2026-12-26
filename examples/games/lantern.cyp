# Lantern: a scene in the manner of moderngl. A turning box of carved stone and a ring of pillars, lit by a sun with shadows and by a lamp that flies around.
#
#     cypra run lantern.cyp                    Esc ends, the mouse button turns the view, F11 full screen, V switches vsync
#     cypra run lantern.cyp --shot out.png     draws one picture without a window
#
# Shown here: textures made by the program with mipmaps and anisotropic filtering, a normal map, a shadow map with a comparing sampler, instances, a target
# with floating point colours and several samples, tone mapping, timer queries.
import math, random, sys
import pygame, moderngl, glm

SIZE = 256                                  # of the textures
def smooth_noise(seed: int, cells: int) -> list[float]:    # repeats at the edges
    r = random.Random(seed)
    grid = [r.random() for i in range(cells * cells)]
    out: list[float] = []
    for y in range(SIZE):
        for x in range(SIZE):
            u, v = x * cells / SIZE, y * cells / SIZE
            i, j = int(u), int(v)
            a, b = u - i, v - j
            a, b = a * a * (3 - 2 * a), b * b * (3 - 2 * b)
            k = (i + 1) % cells
            l = (j + 1) % cells
            top = grid[j * cells + i] * (1 - a) + grid[j * cells + k] * a
            low = grid[l * cells + i] * (1 - a) + grid[l * cells + k] * a
            out.append(top * (1 - b) + low * b)
    return out
# Stone tiles: the colour with the height in the alpha, and the normals that follow from the height
def make_stone() -> (bytes, bytes):
    fine, mid, wide = smooth_noise(1, 64), smooth_noise(2, 16), smooth_noise(3, 4)
    height: list[float] = []
    for y in range(SIZE):
        for x in range(SIZE):
            edge = min(x % 128, 127 - x % 128, y % 128, 127 - y % 128)       # four tiles
            ring = abs(math.hypot(x % 128 - 63.5, y % 128 - 63.5) - 40)      # with a carved circle
            groove = min(edge / 6, 1.0) * (0.55 + 0.45 * min(ring / 5, 1.0))
            i = y * SIZE + x
            height.append(groove * (0.75 + 0.15 * mid[i] + 0.1 * fine[i]))
    color: bytes = []
    normal: bytes = []
    for y in range(SIZE):
        for x in range(SIZE):
            i = y * SIZE + x
            h = height[i]
            shade = (0.45 + 0.55 * h) * (0.75 + 0.3 * wide[i])
            for c in (200, 186, 164): color.append(u8(min(int(c * shade), 255)))
            color.append(u8(int(h * 255)))
            dx = height[y * SIZE + (x + 1) % SIZE] - height[y * SIZE + (x - 1) % SIZE]
            dy = height[(y + 1) % SIZE * SIZE + x] - height[(y - 1) % SIZE * SIZE + x]
            n = glm.normalize(glm.vec3(-dx * 3, -dy * 3, 1))
            for c in (n.x, n.y, n.z, f32(1)): normal.append(u8(int((float(c) * 0.5 + 0.5) * 255)))
    return color, normal

# A box from -1 to 1: place, normal, direction of u, texture coordinates
def make_box() -> list[f32]:
    out: list[f32] = []
    for axis in range(3):
        for side in (-1, 1):
            n, t = [0, 0, 0], [0, 0, 0]
            n[axis] = side
            t[(axis + 1) % 3] = side
            b = [n[1] * t[2] - n[2] * t[1], n[2] * t[0] - n[0] * t[2], n[0] * t[1] - n[1] * t[0]]
            for u, v in [(-1, -1), (1, -1), (1, 1), (-1, -1), (1, 1), (-1, 1)]:
                for k in range(3): out.append(f32(n[k] + u * t[k] + v * b[k]))
                for k in range(3): out.append(f32(n[k]))
                for k in range(3): out.append(f32(t[k]))
                out.extend([f32(u * 0.5 + 0.5), f32(v * 0.5 + 0.5)])
    return out

SCENE_VS = """#version 450
in vec3 in_pos; in vec3 in_normal; in vec3 in_tangent; in vec2 in_uv;
in mat4 in_model; in vec4 in_color;
uniform mat4 view; uniform mat4 sun_view;
out vec3 pos; out vec3 normal; out vec3 tangent; out vec2 uv; out vec4 color; out vec4 in_sun;
void main() {
    vec4 p = in_model * vec4(in_pos, 1.0);
    vec3 size = vec3(length(in_model[0]), length(in_model[1]), length(in_model[2]));
    pos = p.xyz;
    normal = normalize(mat3(in_model) * (in_normal / size));
    tangent = normalize(mat3(in_model) * (in_tangent / size));
    vec3 b = cross(in_normal, in_tangent);
    uv = in_uv * vec2(dot(abs(in_tangent), size), dot(abs(b), size));        // tiles keep their size
    color = in_color;
    in_sun = sun_view * vec4(p.xyz + normal * 0.03, 1.0);
    gl_Position = view * p;
}"""
SCENE_FS = """#version 450
in vec3 pos; in vec3 normal; in vec3 tangent; in vec2 uv; in vec4 color; in vec4 in_sun;
uniform sampler2D stone; uniform sampler2D bumps; uniform sampler2DShadow shadow;
uniform vec3 eye; uniform vec3 sun; uniform vec3 lamp;
out vec4 f_color;
float sunlight() {
    vec3 p = in_sun.xyz * 0.5 + 0.5;
    if (any(greaterThan(abs(p - 0.5), vec3(0.5)))) return 1.0;
    float s = 0.0;
    vec2 step = 1.0 / vec2(textureSize(shadow, 0));
    for (int y = -2; y <= 2; y++) for (int x = -2; x <= 2; x++) s += texture(shadow, vec3(p.xy + vec2(x, y) * step * 1.3, p.z));
    return s / 25.0;
}
vec3 light(vec3 to, vec3 power, vec3 n, vec3 v, vec3 base) {
    float d = max(dot(n, to), 0.0);
    float shine = pow(max(dot(n, normalize(to + v)), 0.0), 48.0) * 0.35;
    return power * d * (base + shine);
}
void main() {
    if (color.a > 1.5) { f_color = vec4(color.rgb * 6.0, 1.0); return; }     // the lamp itself
    vec4 tex = texture(stone, uv);
    vec3 n = normalize(normal), t = normalize(tangent - n * dot(n, tangent)), m = texture(bumps, uv).xyz * 2.0 - 1.0;
    n = normalize(mat3(t, cross(n, t), n) * m);
    vec3 base = pow(tex.rgb * color.rgb, vec3(2.2)), v = normalize(eye - pos), l = lamp - pos;
    vec3 c = base * mix(vec3(0.05, 0.045, 0.06), vec3(0.16, 0.2, 0.3), n.y * 0.5 + 0.5);
    c += light(sun, vec3(2.6, 2.2, 1.7) * sunlight(), n, v, base);
    c += light(normalize(l), vec3(5.0, 2.0, 0.6) / (0.25 + dot(l, l)), n, v, base);
    float far = 1.0 - exp(-max(length(eye - pos) - 9.0, 0.0) * 0.045);
    f_color = vec4(mix(c, vec3(0.16, 0.2, 0.32), far), 1.0);
}"""
SHADOW_VS = """#version 450
in vec3 in_pos; in mat4 in_model; uniform mat4 view;
void main() { gl_Position = view * in_model * vec4(in_pos, 1.0); }"""
FINAL_VS = """#version 450
out vec2 uv;
void main() { uv = vec2((gl_VertexID << 1) & 2, gl_VertexID & 2); gl_Position = vec4(uv * 2.0 - 1.0, 0.0, 1.0); }"""
FINAL_FS = """#version 450
in vec2 uv; uniform sampler2D hdr; out vec4 f_color;
void main() {
    vec3 c = texture(hdr, uv).rgb, glow = vec3(0.0);
    for (int i = 1; i <= 5; i++) glow += textureLod(hdr, uv, float(i) + 1.0).rgb * 0.04;     // smaller copies of the picture: a soft glow
    c += glow;
    c *= 1.0 - 0.35 * dot(uv - 0.5, uv - 0.5) * 2.0;
    c = (c * (2.51 * c + 0.03)) / (c * (2.43 * c + 0.59) + 0.14);
    f_color = vec4(pow(clamp(c, 0.0, 1.0), vec3(1.0 / 2.2)), 1.0);
}"""

class Scene:
    def __init__(self, ctx: moderngl.Context, size: (int, int)):
        self.ctx = ctx
        self.prog = ctx.program(vertex_shader=SCENE_VS, fragment_shader=SCENE_FS)
        self.shadow_prog = ctx.program(vertex_shader=SHADOW_VS, fragment_shader="#version 450\nvoid main() {}")
        self.final_prog = ctx.program(vertex_shader=FINAL_VS, fragment_shader=FINAL_FS)
        color, normal = make_stone()
        self.stone = ctx.texture((SIZE, SIZE), 4, color)
        self.bumps = ctx.texture((SIZE, SIZE), 4, normal)
        for t in [self.stone, self.bumps]:
            t.build_mipmaps()
            t.anisotropy = 16.0
        self.shadow = ctx.depth_texture((2048, 2048))
        self.shadow.compare_func = "<="
        self.shadow_fbo = ctx.framebuffer(depth_attachment=self.shadow)
        box = ctx.buffer(make_box())
        self.count = 2 + 12 + 12
        self.boxes = ctx.buffer(reserve=self.count * 80, dynamic=True)
        self.vao = ctx.vertex_array(self.prog, [(box, "3f 3f 3f 2f", "in_pos", "in_normal", "in_tangent", "in_uv"), (self.boxes, "16f 4f/i", "in_model", "in_color")])
        self.shadow_vao = ctx.vertex_array(self.shadow_prog, [(box, "3f 32x", "in_pos"), (self.boxes, "16f 16x/i", "in_model")])
        self.final_vao = ctx.vertex_array(self.final_prog, [])
        for name, i in [("stone", 0), ("bumps", 1), ("shadow", 2)]: self.prog[name] = i
        self.timer = ctx.timer()
        self.resize(size)
    def resize(self, size: (int, int)):
        self.size = size
        self.many = self.ctx.framebuffer(self.ctx.renderbuffer(size, 4, samples=4, dtype="f2"), self.ctx.depth_renderbuffer(size, samples=4))
        self.hdr = self.ctx.texture(size, 4, dtype="f2")
        self.hdr.repeat_x = False
        self.hdr.repeat_y = False
        self.single = self.ctx.framebuffer(self.hdr)
    # The boxes of this moment: ground, the turning one, pillars with stones on top, and the lamp
    def place(self, time: float, lamp: glm.vec3):
        out: list[f32] = []
        def add(m: glm.mat4, r: float, g: float, b: float, a: float = 1.0):
            out.extend(glm.value_ptr(m))
            out.extend([f32(r), f32(g), f32(b), f32(a)])
        one = glm.mat4(1)
        add(glm.scale(glm.translate(one, glm.vec3(0, -1.2, 0)), glm.vec3(30, 0.2, 30)), 0.62, 0.66, 0.7)
        m = glm.translate(one, glm.vec3(0, 1.5 + 0.15 * math.sin(time * 1.3), 0))
        m = glm.rotate(glm.rotate(m, time * 0.6, glm.vec3(0, 1, 0)), 0.62, glm.normalize(glm.vec3(1, 0, 1)))
        add(m, 1.0, 0.92, 0.8)
        for i in range(12):
            a = i * math.tau / 12
            p = glm.vec3(5.2 * math.cos(a), 0, 5.2 * math.sin(a))
            h = 1.4 + 0.5 * math.sin(i * 2.4)
            t = glm.rotate(glm.translate(one, p), -a, glm.vec3(0, 1, 0))
            add(glm.scale(glm.translate(t, glm.vec3(0, h - 1, 0)), glm.vec3(0.32, h, 0.32)), 0.85, 0.8, 0.95)
            if i < 11: add(glm.scale(glm.rotate(glm.translate(t, glm.vec3(0, 2 * h - 1 + 0.25, 0)), time * 0.3 + i, glm.vec3(0, 1, 0)), glm.vec3(0.5, 0.18, 0.5)), 0.95, 0.75, 0.6)
        add(glm.scale(glm.translate(one, lamp), glm.vec3(0.09)), 1.0, 0.55, 0.2, 2.0)
        self.boxes.write(out)
    def draw(self, time: float, angle: float, height: float, target: moderngl.Framebuffer):
        lamp = glm.vec3(3 * math.cos(time * 0.9), 1.6 + 0.9 * math.sin(time * 1.7), 3 * math.sin(time * 0.9))
        sun = glm.normalize(glm.vec3(0.55, 0.75, 0.35))
        eye = glm.vec3(10.5 * math.cos(angle), height, 10.5 * math.sin(angle))
        view = glm.perspective(glm.radians(48), self.size[0] / self.size[1], 0.1, 100) * glm.lookAt(eye, glm.vec3(0, 1.1, 0), glm.vec3(0, 1, 0))
        sun_view = glm.ortho(-9, 9, -9, 9, 1, 40) * glm.lookAt(sun * 20, glm.vec3(0), glm.vec3(0, 1, 0))
        self.place(time, lamp)
        ctx = self.ctx
        with self.timer:
            ctx.enable_only(moderngl.DEPTH_TEST | moderngl.CULL_FACE)
            self.shadow_fbo.use()
            self.shadow_fbo.clear()
            self.shadow_prog["view"] = sun_view
            self.shadow_vao.render(instances=self.count - 1)
            self.many.use()
            self.many.clear(0.16, 0.2, 0.32, 1.0)
            self.stone.use(0)
            self.bumps.use(1)
            self.shadow.use(2)
            self.prog["view"] = view
            self.prog["sun_view"] = sun_view
            self.prog["eye"] = eye
            self.prog["sun"] = sun
            self.prog["lamp"] = lamp
            self.vao.render()
            ctx.copy_framebuffer(self.single, self.many)
            self.hdr.build_mipmaps()
            ctx.disable(moderngl.DEPTH_TEST | moderngl.CULL_FACE)
            target.use()
            self.hdr.use(0)
            self.final_vao.render(vertices=3)

def main():
    shot = sys.argv[sys.argv.index("--shot") + 1] if "--shot" in sys.argv else ""
    if shot:
        ctx = moderngl.create_context(standalone=True)
        scene = Scene(ctx, (1280, 720))
        out = ctx.simple_framebuffer((1280, 720))
        clock = pygame.time.Clock()
        clock.tick()
        for i in range(120): scene.draw(2.4 + i / 1200, 0.7, 5.0, out)
        ctx.finish()
        clock.tick()
        print(f"{clock.dt * 1000 / 120:.2f} ms per picture, on the card {scene.timer.ms:.2f} ms, {ctx.error}")
        pygame.image.save(pygame.image.frombytes(out.read(components=3), out.size, "RGB", True), shot)
        return
    pygame.init()
    pygame.display.set_caption("Lantern")
    pygame.display.gl_set_attribute(pygame.GL_DEPTH_SIZE, 0)
    screen = pygame.display.set_mode((1280, 720), pygame.OPENGL | pygame.DOUBLEBUF | pygame.RESIZABLE, vsync=1)
    ctx = moderngl.create_context()
    scene = Scene(ctx, screen.get_size())
    clock = pygame.time.Clock()
    time, angle, height, vsync, shown = 0.0, 0.7, 5.0, 1, 0.0
    while True:
        for e in pygame.event.get():
            if e.type == pygame.QUIT or (e.type == pygame.KEYDOWN and e.key == pygame.K_ESCAPE):
                pygame.quit()
                return
            if e.type == pygame.KEYDOWN and e.key == pygame.K_F11: pygame.display.toggle_fullscreen()
            if e.type == pygame.KEYDOWN and e.key == pygame.K_v:
                vsync = 1 - vsync
                pygame.display.set_vsync(vsync)
            if e.type == pygame.VIDEORESIZE and e.w > 0 and e.h > 0:
                ctx.screen.viewport = (0, 0, e.w, e.h)
                scene.resize((e.w, e.h))
            if e.type == pygame.MOUSEMOTION and e.buttons[0]:
                angle += e.rel[0] * 0.006
                height = pygame.math.clamp(height + e.rel[1] * 0.03, 0.5, 14)
        scene.draw(time, angle, height, ctx.screen)
        pygame.display.flip()
        clock.tick()
        time += clock.dt
        angle += clock.dt * 0.05
        shown += clock.dt
        if shown > 0.5:
            shown = 0.0
            pygame.display.set_caption(f"Lantern   {clock.get_fps():.0f} fps, card {scene.timer.ms:.2f} ms")
main()
