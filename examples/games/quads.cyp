# 100,000 small quads that all move in every frame: calculated by the processor, sent to the card, drawn in one call.
#     cypra run quads.cyp                    a window
#     cypra run quads.cyp --shot out.png     measures 300 frames without a window
import bits, random, sys
import pygame, moderngl
N = 100_000
VS = """#version 450
in vec2 in_at; in float in_size; in vec4 in_color; uniform vec2 screen; out vec4 color;
void main() {
    vec2 corner = vec2(gl_VertexID & 1, gl_VertexID >> 1);
    gl_Position = vec4((in_at + corner * in_size) / screen * 2.0 - 1.0, 0.0, 1.0);
    color = in_color;
}"""
FS = """#version 450
in vec4 color; out vec4 f_color;
void main() { f_color = color; }"""
def move(at: list[f32], speed: list[f32], w: f32, h: f32, dt: f32):
    parallel for i in range(N * 4):
        k = i & 3
        if k < 2:
            v = at[i] + speed[i] * dt
            edge = w if k == 0 else h
            at[i] = v - edge if v > edge else v + edge if v < 0 else v
def main():
    shot = sys.argv[sys.argv.index("--shot") + 1] if "--shot" in sys.argv else ""
    if shot: ctx = moderngl.create_context(standalone=True)
    else:
        pygame.display.set_mode((1280, 720), pygame.OPENGL | pygame.DOUBLEBUF, vsync=0)
        ctx = moderngl.create_context()
    out = ctx.simple_framebuffer((1280, 720)) if shot else ctx.screen
    prog = ctx.program(vertex_shader=VS, fragment_shader=FS)
    prog["screen"] = (1280, 720)
    stream = ctx.stream_buffer(N * 16)
    vao = ctx.vertex_array(prog, [(stream.buffer, "2f 1f 4f1/i", "in_at", "in_size", "in_color")], mode=moderngl.TRIANGLE_STRIP)
    random.seed(1)
    at: list[f32] = []                      # x, y, size, colour as the bits of a float
    speed: list[f32] = []
    for i in range(N):
        at.extend([f32(random.uniform(0, 1280)), f32(random.uniform(0, 720)), f32(random.uniform(1, 5)), f32(0)])
        speed.extend([f32(random.uniform(-60, 60)), f32(random.uniform(-60, 60)), f32(0), f32(0)])
    for i in range(N): at[i * 4 + 3] = bits.f32_from(u32(255 << 24 | random.randrange(80, 256) << 16 | random.randrange(80, 256) << 8 | random.randrange(80, 256)))
    clock, part = pygame.time.Clock(), pygame.time.Clock()
    timer = ctx.timer()
    frames, moved, sent, waited = 0, 0.0, 0.0, 0.0
    clock.tick()
    while True:
        if not shot:
            for e in pygame.event.get():
                if e.type == pygame.QUIT: return
        part.tick()
        move(at, speed, f32(1280), f32(720), f32(1 / 60))
        part.tick()
        moved += part.dt
        stream.begin()                      # waits when the card is behind
        part.tick()
        waited += part.dt
        first = stream.write(at) // 16
        out.use()
        out.clear(0.05, 0.06, 0.1)
        with timer: vao.render(vertices=4, instances=N, base_instance=first)
        stream.end()
        part.tick()
        sent += part.dt
        if not shot: pygame.display.flip()
        frames += 1
        if frames == 300 and shot:
            ctx.finish()
            clock.tick()
            print(f"{N} quads: {clock.dt / 300 * 1000:.2f} ms per frame; moving {moved / 300 * 1000:.2f} ms, sending and drawing {sent / 300 * 1000:.2f} ms, waiting for the card {waited / 300 * 1000:.2f} ms; the card needs {timer.ms:.2f} ms")
            pygame.image.save(pygame.image.frombytes(out.read(components=3), out.size, "RGB", True), shot)
            return
        if not shot and frames % 200 == 0:
            clock.tick()
            pygame.display.set_caption(f"{200 / clock.dt:.0f} frames per second, card {timer.ms:.2f} ms")
main()
