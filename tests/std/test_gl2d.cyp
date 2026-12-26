# needs OpenGL (3.3; without a window)
import moderngl, gl2d
ctx = moderngl.create_context(standalone=True, debug=True)
W, H = 200, 100
f = ctx.simple_framebuffer((W, H))
def at(x: int, y: int) -> list[int]: return [int(b) for b in f.read((x, H - 1 - y, 1, 1), 4)]
def lit(x0: int, y0: int, w: int, h: int) -> int:
    b = f.read((x0, H - y0 - h, w, h), 1)
    return sum([1 for v in b if v > 128])

test "boxes, pictures and text":
    ui = gl2d.Canvas(ctx)
    f.use()
    f.clear(0.0, 0.0, 0.0, 1.0)
    ctx.enable_only(moderngl.DEPTH_TEST)
    ui.begin((W, H))
    ui.rect((10, 20, 30, 10), "red")
    ui.rect((50, 20, 20, 20), (0, 255, 0, 128), radius=10)
    ui.rect((80, 20, 20, 20), "blue", border=2)
    t = ctx.texture((2, 1), 4, b"\xff\xff\x00\xff\x00\xff\xff\xff")
    t.filter = (moderngl.NEAREST, moderngl.NEAREST)
    ui.image(t, (110, 20, 10, 10), (1, 0, 1, 1))
    assert ui.text("HI", (10, 60), 16, font="pixel") == (18, 20) and ui.text_size("HI\nHI", 16, "pixel") == (18, 40)
    ui.text("سلام", (190, 50), 30, align="right")
    ui.end()
    assert ctx.fbo is f and ctx._flags == moderngl.DEPTH_TEST
    assert at(10, 20) == [255, 0, 0, 255] and at(39, 29) == [255, 0, 0, 255] and at(40, 29)[0] == 0 and at(9, 20)[0] == 0 and at(10, 30)[0] == 0
    assert abs(at(60, 30)[1] - 128) < 2 and at(50, 20)[1] == 0 and at(80, 20)[2] == 255 and at(90, 30)[2] == 0 and at(115, 25) == [0, 255, 255, 255]
    # the letters of dots: H has 5 x 7 dots of 2 x 2 pixels with 17 set, I has 11
    assert lit(10, 60, 18, 18) == (17 + 11) * 4
    assert lit(120, 50, 70, 40) > 80 and lit(191, 50, 9, 40) == 0
test "more boxes than fit into one draw":
    ui = gl2d.Canvas(ctx)
    f.use()
    for k in range(3):
        f.clear()
        ui.begin((W, H))
        for i in range(40000): ui.rect((i % W, i // W % H, 1, 1), "white")
        ui.end()
        assert lit(0, 0, W, H) == W * H
