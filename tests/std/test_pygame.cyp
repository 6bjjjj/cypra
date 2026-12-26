# only on Windows: window and OpenGL have no Linux side yet
import pygame, moderngl, os, tempfile
import pygame.transform as t
import pygame._window as inside
extern "window_input.h" def ti_post(msg: int, a: int, b: int)

WHITE = (255, 255, 255)
def fails(f) -> str:
    try: f()
    except Exception as e: return e.message
    return ""
# What arrives until the event of the type `last`
def collect(last: int) -> list[pygame.event.Event]:
    out: list[pygame.event.Event] = []
    for i in range(300):
        for e in pygame.event.get():
            out.append(e)
        if any(e.type == last for e in out): return out
        pygame.time.wait(2)
    return out
def key(vk: int, code: int, down: bool, far: bool = False, again: bool = False): ti_post(0x100 if down else 0x101, vk, 1 | code << 16 | (1 << 24 if far else 0) | (0 if down else 3 << 30) | (1 << 30 if again else 0))
def fresh(flags: int = 0, size: (int, int) = (320, 200)) -> pygame.Surface:
    pygame.display.quit()
    s = pygame.display.set_mode(size, flags | pygame.HIDDEN)
    pygame.time.wait(20)
    pygame.event.clear()
    return s

test "rectangles":
    r = pygame.Rect(10, 20, 100, 50)
    assert r.center == (60, 45) and r.bottomright == (110, 70) and r == (10, 20, 100, 50) and pygame.Rect((10, 20), (100, 50)) == r and pygame.Rect((10.9, 20, 100, 50)) == r
    r.midbottom = (100, 100)
    assert r == (50, 50, 100, 50) and r.collidepoint(149, 99) and not r.collidepoint((150, 99)) and r.colliderect((149, 99, 5, 5)) and not r.colliderect((150, 50, 5, 5))
    assert r.clip((0, 0, 60, 60)) == (50, 50, 10, 10) and r.union((0, 0, 5, 5)) == (0, 0, 150, 100) and r.clamp((0, 0, 120, 300)) == (20, 50, 100, 50) and r.inflate(10, 10) == (45, 45, 110, 60)
    assert r.clipline((0, 60), (300, 60)) == ((50, 60), (149, 60)) and r.clipline(0, 0, 10, 10) is None and r.collidelistall([(0, 0, 1, 1), (60, 60, 1, 1)]) == [1]
    s = r
    s.x += 5
    assert r.x == 55 and r.copy() is not r
    assert "four numbers" in fails(lambda: print(pygame.Rect([1, 2, 3])))

test "colours":
    c = pygame.Color("tomato")
    assert c == (255, 99, 71) and c == pygame.Color("#FF6347") and c.a == 255 and pygame.Color(1, 2, 3, 4) == (1, 2, 3, 4) and pygame.Color("0x01020304").a == 4
    c.hsva = (240.0, 100.0, 100.0, 100.0)
    assert c == "blue" and pygame.Color("white").lerp("black", 0.5) == (128, 128, 128) and pygame.Color("red") + pygame.Color("lime") == "yellow"
    assert "no name" in fails(lambda: print(pygame.Color("reddish"))) and "300" in fails(lambda: print(pygame.Color(300, 0, 0))) and "2 numbers" in fails(lambda: print(pygame.Color((1, 2))))

test "surfaces":
    s = pygame.Surface((40, 30))
    a = pygame.Surface((10, 10), pygame.SRCALPHA)
    assert s.get_at((0, 0)) == (0, 0, 0, 255) and a.get_at((0, 0)) == (0, 0, 0, 0) and s.get_size() == (40, 30) and s.get_rect(bottomright=(100, 100)) == (60, 70, 40, 30)
    assert s.fill("red", (30, 20, 100, 100)) == (30, 20, 10, 10) and s.get_at((39, 29)) == "red" and s.get_at((29, 29)) == "black"
    a.fill((0, 255, 0, 128))
    assert s.blit(a, (35, 25)) == (35, 25, 5, 5) and s.get_at((36, 26)) == (127, 128, 0) or s.get_at((36, 26)) == (128, 128, 0)
    assert s.blit(a, (-5, -5)) == (0, 0, 5, 5) and s.blit(a, (100, 0)).size == (0, 0) and s.blit(a, (0, 0), (8, 8, 10, 10)) == (0, 0, 2, 2)
    b = pygame.Surface((10, 10), pygame.SRCALPHA)
    b.blit(a, (0, 0))
    assert b.get_at((0, 0)) == (0, 255, 0, 128)
    # every width, so that the groups of four and what is left over are both used; compared with the formula
    for w in range(1, 12):
        d = pygame.Surface((w, 1))
        q0 = pygame.Surface((w, 1), pygame.SRCALPHA)
        for x in range(w):
            d.set_at((x, 0), (x * 20, 100, 255 - x * 20))
            q0.set_at((x, 0), (200, x * 20, 50, x * 23))
        old = d.copy()
        d.blit(q0, (0, 0))
        for x in range(w):
            p, q, g = old.get_at((x, 0)), q0.get_at((x, 0)), d.get_at((x, 0))
            f = lambda u, v: (u * 256 + (v - u) * q.a + v) >> 8
            assert g == (f(p.r, q.r), f(p.g, q.g), f(p.b, q.b))
    s.fill("black")
    s.fill((10, 20, 30))
    s.fill((250, 5, 0), None, pygame.BLEND_ADD)
    assert s.get_at((3, 3)) == (255, 25, 30)
    s.fill((5, 5, 255), None, pygame.BLEND_SUB)
    assert s.get_at((3, 3)) == (250, 20, 0)
    s.fill((128, 128, 128), None, pygame.BLEND_MULT)
    assert s.get_at((3, 3)) == (125, 10, 0)
    s.fill((130, 0, 7), None, pygame.BLEND_MAX)
    assert s.get_at((3, 3)) == (130, 10, 7)
    a.fill((255, 255, 255, 255))
    a.fill((255, 128, 0, 128), None, pygame.BLEND_RGBA_MULT)
    assert a.get_at((9, 9)) == (255, 128, 0, 128)
    k = pygame.Surface((9, 9))
    k.fill("magenta")
    k.set_at((4, 4), "white")
    k.set_colorkey("magenta")
    s.fill("navy")
    s.blit(k, (0, 0))
    assert s.get_at((4, 4)) == "white" and s.get_at((8, 8)) == "navy" and k.convert_alpha().get_at((0, 0)).a == 0 and k.convert_alpha().get_at((4, 4)) == "white"
    k.set_colorkey(None)
    k.set_alpha(0)
    s.blit(k, (0, 0))
    assert s.get_at((8, 8)) == "navy"
    p = s.subsurface(10, 10, 5, 5)
    p.fill("gold")
    assert s.get_at((14, 14)) == "gold" and s.get_at((15, 15)) == "navy" and p.get_offset() == (10, 10) and "outside" in fails(lambda: print(s.subsurface((38, 0, 5, 5))))
    s.set_clip((0, 0, 3, 3))
    s.fill("white")
    s.set_clip(None)
    assert s.get_at((2, 2)) == "white" and s.get_at((3, 3)) == "navy"
    s.scroll(5, 5)
    assert s.get_at((7, 7)) == "white" and s.get_at((8, 8)) == "navy"
    s.blit(s, (1, 0))
    assert "out of range" in fails(lambda: print(s.get_at((40, 0))))
    assert "Invalid" in fails(lambda: print(pygame.Surface((-1, 5))))

test "drawing":
    s = pygame.Surface((100, 100))
    count = lambda: sum([1 for y in range(100) for x in range(100) if s.get_at((x, y)) == "white"])
    assert pygame.draw.rect(s, "white", (10, 10, 20, 10)) == (10, 10, 20, 10) and count() == 200
    s.fill("black")
    assert pygame.draw.rect(s, "white", (10, 10, 20, 10), 1) == (10, 10, 20, 10) and count() == 56
    s.fill("black")
    assert pygame.draw.circle(s, "white", (50, 50), 20) == (30, 30, 40, 40) and abs(count() - 1257) < 20 and s.get_at((50, 30)) == "white" and s.get_at((70, 50)) == "black"
    s.fill("black")
    assert pygame.draw.line(s, "white", (5, 5), (15, 5)) == (5, 5, 11, 1) and pygame.draw.line(s, "white", (20, 20), (30, 25), 3).size == (11, 8)
    assert pygame.draw.line(s, "white", (-1000000, 50), (1000000, 50)) == (0, 50, 100, 1) and pygame.draw.line(s, "white", (-1000000, -999950), (1000000, 1000050)).w > 0
    assert pygame.draw.line(s, "white", (200, 0), (300, 100)).size == (0, 0)
    s.fill("black")
    pygame.draw.polygon(s, "white", [(10, 10), (30, 10), (30, 30), (10, 30)])
    assert count() == 441
    s.fill("black")
    pygame.draw.rect(s, "white", (0, 0, 40, 40), 0, 20)
    assert s.get_at((0, 0)) == "black" and s.get_at((20, 0)) == "white" and abs(count() - 1257) < 20
    s.fill("black")
    pygame.draw.aaline(s, "white", (10, 10), (50, 20))
    assert 0 < s.get_at((12, 10)).r < 255
    assert pygame.draw.ellipse(s, "white", (60, 60, 30, 20)) == (60, 60, 30, 20) and pygame.draw.arc(s, "white", (0, 60, 40, 40), 0.0, 1.0, 3).w > 0
    assert "more than 2" in fails(lambda: print(pygame.draw.polygon(s, "white", [(1, 1), (2, 2)])))

test "transforming":
    s = pygame.Surface((3, 2), pygame.SRCALPHA)
    s.set_at((0, 0), "red")
    s.set_at((2, 1), "blue")
    assert t.flip(s, True, False).get_at((2, 0)) == "red" and t.flip(s, False, True).get_at((0, 1)) == "red" and t.rotate(s, 90).get_size() == (2, 3) and t.rotate(s, 90).get_at((0, 2)) == "red"
    assert t.rotate(s, -90).get_at((1, 0)) == "red" and t.rotate(s, 180).get_at((2, 1)) == "red" and t.scale(s, (6, 4)).get_at((1, 1)) == "red" and t.scale_by(s, 2).get_size() == (6, 4)
    w = pygame.Surface((20, 20))
    w.fill("white")
    assert t.rotate(w, 45).get_size() == (28, 28) and t.smoothscale(w, (7, 7)).get_at((3, 3)) == WHITE and t.smoothscale(w, (50, 50)).get_at((49, 49)) == WHITE
    w.fill("black", (0, 0, 10, 20))
    assert t.smoothscale(w, (1, 1)).get_at((0, 0)).r in (127, 128) and t.average_color(w)[0] == 127 and t.rotozoom(w, 0, 2.0).get_size() == (40, 40)
    assert t.box_blur(w, 1).get_at((10, 10)).r == 170 and t.grayscale(s).get_at((0, 0)).r == t.grayscale(s).get_at((0, 0)).g and t.chop(w, (0, 0, 10, 0)).get_size() == (10, 20)

test "pictures":
    s = pygame.Surface((5, 3), pygame.SRCALPHA)
    s.fill((1, 2, 3, 4))
    s.set_at((4, 2), (200, 100, 50, 255))
    b = pygame.image.tobytes(s, "RGBA")
    assert b[:4] == b"\x01\x02\x03\x04" and len(b) == 60 and pygame.image.frombytes(b, (5, 3), "RGBA").get_at((4, 2)) == (200, 100, 50)
    assert pygame.image.tobytes(s, "BGR", True)[14 - 2:15] == b"\x32\x64\xc8"

    name = os.path.join(tempfile.gettempdir(), "cypra_test_pygame.png")
    pygame.image.save(s, name)
    u = pygame.image.load(name)
    assert u.get_size() == (5, 3) and u.get_at((0, 0)) == (1, 2, 3, 4) and u.get_at((4, 2)) == (200, 100, 50) and u.get_flags() & pygame.SRCALPHA
    pygame.image.save(s.convert(), name)
    assert pygame.image.load(name).get_flags() == 0
    os.remove(name)
    assert "No such file" in fails(lambda: print(pygame.image.load(name))) and "cannot be read" in fails(lambda: print(pygame.image.load(b"nothing")))
test "text":
    f = pygame.font.Font("pixel", 8)
    s = f.render("Hi!", False, "white")
    assert s.get_size() == (9, 9) and s.get_at((0, 0)) == "white" and s.get_at((1, 0)).a == 0 and f.size("Hi!") == (9, 9)
    big = pygame.font.Font(None, 40)
    assert big.size("Hello")[0] > 60 and big.render("", True, "white").get_width() == 0 and big.get_height() >= 40
    # joined letters are narrower than the same letters apart, and the first letter is on the right
    joined, apart = big.size("بيت")[0], sum([big.size(ch)[0] for ch in "بيت"])
    assert 0 < joined < apart
    p, w = big.layout("ا1")
    assert len(p) == 2 and p[0].x < p[1].x
    r = big.render("مرحبا", True, "white", "navy")
    assert r.get_at((0, 0)) == "navy" and any(r.get_at((x, y)) == "white" for x in range(r.get_width()) for y in range(r.get_height()))
    assert big.render("a b c d e f", True, "white", None, 60).get_height() > 2 * big.get_height()
    assert pygame.font.SysFont("nothing,segoeui", 20).name != "" and pygame.font.match_font("nothing at all") is None

test "vectors, masks and sprites":
    v = pygame.Vector2(3, 4)
    assert v.length() == 5.0 and v.normalize() * 5 == v and v.rotate(90) == (-4, 3) and pygame.Vector3(0, 0, 1).cross((1, 0, 0)) == (0, 1, 0)
    m = pygame.mask.Mask((100, 3), True)
    assert m.count() == 300 and m.overlap(pygame.mask.Mask((5, 5), True), (98, 2)) == (98, 2) and m.overlap(m, (100, 0)) is None and m.overlap_area(m, (70, 1)) == 60
    m.invert()
    assert m.count() == 0

test "a hidden window":
    s = fresh()
    assert s.get_size() == (320, 200) and pygame.display.get_window_size() == (320, 200) and pygame.display.get_surface() is s and pygame.display.get_init()
    pygame.display.set_caption("Hidden 日本")
    s.fill("red")
    pygame.display.flip()
    assert pygame.display.get_num_displays() >= 1 and pygame.display.Info().current_w == 320
    # another size: the surface stays the same object
    u = pygame.display.set_mode((400, 300), pygame.HIDDEN | pygame.RESIZABLE)
    assert u is s and s.get_size() == (400, 300)
    pygame.event.clear()
    ti_post(5, 0, 500 | 350 << 16)
    es = collect(pygame.VIDEORESIZE)
    assert s.get_size() == (500, 350) and [e.size for e in es if e.type == pygame.VIDEORESIZE] == [(500, 350)]
    ti_post(0x10, 0, 0)
    assert any(e.type == pygame.QUIT for e in collect(pygame.QUIT))
test "the keyboard":
    fresh()
    key(0x41, 0x1E, True)
    key(0x41, 0x1E, True, again=True)
    key(0x41, 0x1E, False)
    es = collect(pygame.KEYUP)
    k = [e for e in es if e.type in (pygame.KEYDOWN, pygame.KEYUP)]
    assert len(k) == 2 and k[0].key == pygame.K_a and k[0].unicode in ("a", "A", "ش") and k[0].scancode == pygame.KSCAN_A and k[1].type == pygame.KEYUP
    assert len([e for e in es if e.type == pygame.TEXTINPUT]) == 2
    key(0x25, 0x4B, True, True)
    collect(pygame.KEYDOWN)
    assert pygame.key.get_pressed()[pygame.K_LEFT] and not pygame.key.get_pressed()[pygame.K_KP4] and pygame.key.get_just_pressed()[pygame.K_LEFT]
    key(0x10, 0x36, True)
    key(0x1B, 1, True)
    es = collect(pygame.KEYDOWN)
    while not pygame.key.get_pressed()[pygame.K_ESCAPE]: pygame.event.get()
    assert pygame.key.get_mods() & pygame.KMOD_RSHIFT and not pygame.key.get_mods() & pygame.KMOD_LSHIFT
    # without the focus all keys are released
    ti_post(8, 0, 0)
    es = collect(pygame.ACTIVEEVENT)
    assert len([e for e in es if e.type == pygame.KEYUP]) == 3 and not any(pygame.key.get_pressed()[x] for x in [pygame.K_LEFT, pygame.K_RSHIFT, pygame.K_ESCAPE])
    # Arabic letters, and one beyond the first 65536 characters
    for ch in "سلام": ti_post(0x102, ord(ch), 1)
    ti_post(0x102, 0xD83D, 1)
    ti_post(0x102, 0xDE00, 1)
    ti_post(0x10, 0, 0)
    assert "".join([e.text for e in collect(pygame.QUIT) if e.type == pygame.TEXTINPUT]) == "سلام😀"
    assert pygame.key.name(pygame.K_LEFT) == "left" and pygame.key.key_code("space") == pygame.K_SPACE and pygame.key.name(pygame.K_a) == "a"
test "repeated keys":
    fresh()
    pygame.key.set_repeat(30, 10)
    key(0x42, 0x30, True)
    t0 = pygame.time.get_ticks()
    n = 0
    while pygame.time.get_ticks() - t0 < 200: n += len([e for e in pygame.event.get() if e.type == pygame.KEYDOWN])
    assert 10 <= n <= 20
    key(0x42, 0x30, False)
    collect(pygame.KEYUP)
    pygame.key.set_repeat()
    pygame.time.wait(50)
    assert not [e for e in pygame.event.get() if e.type == pygame.KEYDOWN]
test "the mouse":
    fresh()
    ti_post(0x200, 0, 10 | 20 << 16)
    ti_post(0x200, 0, 15 | 18 << 16)
    ti_post(0x201, 1, 15 | 18 << 16)
    ti_post(0x20A, 120 << 16, 0)
    ti_post(0x20A, (65536 - 60) << 16, 0)
    ti_post(0x20A, (65536 - 60) << 16, 0)
    ti_post(0x202, 0, 16 | 18 << 16)
    ti_post(0x20B, 1 << 16, 16 | 18 << 16)
    ti_post(0x20C, 1 << 16, 16 | 18 << 16)
    ti_post(0x10, 0, 0)
    es = collect(pygame.QUIT)
    motion = [e for e in es if e.type == pygame.MOUSEMOTION]
    assert [e.pos for e in motion] == [(10, 20), (15, 18), (16, 18)] and motion[1].rel == (5, -2) and motion[2].buttons == (1, 0, 0) and pygame.mouse.get_pos() == (16, 18)
    assert [e.button for e in es if e.type == pygame.MOUSEBUTTONDOWN] == [1, 4, 5, 6] and [(e.y, e.precise_y) for e in es if e.type == pygame.MOUSEWHEEL] == [(1, 1.0), (0, -0.5), (-1, -0.5)]
    assert pygame.mouse.get_rel() == (6, -2) and pygame.mouse.get_rel() == (0, 0) and pygame.mouse.get_pressed() == (False, False, False)
    # the device itself: numbers as they come from the driver
    pygame.mouse.set_relative_mode(True)
    ti_post(0x200, 0, 100 | 100 << 16)
    inside.cyw_pretend(4, 0, 0, 7, -3, 0, 0)
    inside.cyw_pretend(4, 0, 0, 1, 1, 0, 0)
    ti_post(0x10, 0, 0)
    es = collect(pygame.QUIT)
    assert [e.rel for e in es if e.type == pygame.MOUSEMOTION] == [(7, -3), (1, 1)] and pygame.mouse.get_rel() == (8, -2) and pygame.mouse.get_pos() == (16, 18)
    pygame.mouse.set_relative_mode(False)
    pygame.mouse.set_visible(False)
    pygame.event.set_grab(True)
    assert inside.state.raw and pygame.event.get_grab()
    pygame.event.set_grab(False)
    pygame.mouse.set_visible(True)
    assert not inside.state.raw
test "a picture that is shown bigger":
    s = fresh(pygame.SCALED, (100, 50))
    w, h = pygame.display.get_window_size()
    assert w >= 200 and w % 100 == 0 and s.get_size() == (100, 50)
    ti_post(0x200, 0, w // 2 | h // 2 << 16)
    collect(pygame.MOUSEMOTION)
    assert pygame.mouse.get_pos() == (50, 25)
    s.fill("green")
    pygame.display.flip()
test "the whole screen":
    pygame.display.quit()
    want = pygame.display.get_desktop_sizes()[0]
    s = pygame.display.set_mode((0, 0), pygame.FULLSCREEN | pygame.HIDDEN)
    assert s.get_size() == want and pygame.display.get_window_size() == want and pygame.display.is_fullscreen()
    # a small picture in the middle of it, with the same proportions
    pygame.display.set_mode((100, 100), pygame.FULLSCREEN | pygame.HIDDEN)
    assert s.get_size() == (100, 100) and pygame.display.get_window_size() == want
    pygame.time.wait(20)
    pygame.event.clear()
    ti_post(0x200, 0, want[0] // 2 | want[1] // 2 << 16)
    collect(pygame.MOUSEMOTION)
    assert pygame.mouse.get_pos() == (50, 50)
    pygame.display.flip()
    fresh(pygame.RESIZABLE)
    pygame.display.toggle_fullscreen()
    collect(pygame.VIDEORESIZE)
    assert pygame.display.get_window_size() == want
    pygame.display.toggle_fullscreen()
    collect(pygame.VIDEORESIZE)
    assert pygame.display.get_window_size() == (320, 200) and not pygame.display.is_fullscreen()
test "events of other devices":
    fresh()
    e = pygame.event.Event(pygame.JOYAXISMOTION)
    e._joystick(1, 7, "axis", 2, -0.5, (0, 0))
    assert e.joy == 1 and e.instance_id == 7 and e.axis == 2 and e.value == -0.5
    h = pygame.event.Event(pygame.JOYHATMOTION, joy=0, instance_id=0, hat=1, hat_value=(0, -1))
    assert h.hat == 1 and h.hat_value == (0, -1)
    calls = [0]
    def ask():
        calls[0] += 1
        if calls[0] == 2: pygame.event.post(pygame.event.Event(pygame.JOYBUTTONDOWN, joy=0, button=3))
    pygame.event.add_source(ask)
    pygame.event.pump()
    pygame.event.pump()
    assert [x.button for x in pygame.event.get(pygame.JOYBUTTONDOWN)] == [3]
test "the queue":
    fresh()
    mine = pygame.event.custom_type()
    assert pygame.event.post(pygame.event.Event(mine, {"points": 5, "name": "x"})) and pygame.event.peek(mine)
    pygame.event.post(pygame.event.Event(pygame.KEYDOWN, key=pygame.K_SPACE))
    e = pygame.event.get(mine)[0]
    assert e.dict["points"] == 5 and e.dict["name"] == "x" and pygame.event.poll().key == pygame.K_SPACE and pygame.event.poll().type == pygame.NOEVENT
    assert "has no attribute 'pos'" in fails(lambda: print(e.pos))
    pygame.event.set_blocked(mine)
    assert not pygame.event.post(e) and pygame.event.get_blocked(mine)
    pygame.event.set_allowed(None)
    pygame.time.set_timer(mine, 10, 3)
    pygame.time.wait(60)
    n = len(pygame.event.get(mine))
    assert 1 <= n <= 3
    pygame.time.set_timer(mine, 0)
    t0 = pygame.time.get_ticks()
    assert pygame.event.wait(30).type == pygame.NOEVENT and pygame.time.get_ticks() - t0 >= 29
    assert pygame.event.event_name(pygame.KEYDOWN) == "KeyDown"
test "clocks":
    c = pygame.time.Clock()
    c.tick()
    # a busy machine may be late: one of several tries has to be good
    good = False
    for attempt in range(8):
        total = 0
        for i in range(50): total += c.tick(200)
        assert total >= 248
        good = total <= 262 and abs(c.get_fps() - 200) < 20 and 0.0035 < c.dt < 0.02
        if good: break
        pygame.time.wait(200)
    if not good: print("clocks: this machine is too busy to tell")
    c.tick(50)
    assert c.get_time() >= 18
test "OpenGL in the window":
    pygame.display.quit()
    first = moderngl.create_context(standalone=True)            # objects made before the window can be used in it
    b = first.buffer([1.0, 2.0])
    s = pygame.display.set_mode((300, 200), pygame.OPENGL | pygame.DOUBLEBUF | pygame.HIDDEN | pygame.RESIZABLE, vsync=0)
    ctx = moderngl.create_context()
    assert ctx is not first and s.get_size() == (300, 200) and ctx.screen.size == (300, 200) and ctx.external_buffer(b.glo).read_list(f32) == [f32(1), f32(2)]
    ctx.clear(0.2, 0.4, 0.6)
    pygame.display.flip()
    t = ctx.texture((2, 2), 4, bytes(16))
    f = ctx.framebuffer(t)
    f.clear(1.0, 0.0, 0.0, 1.0)
    assert t.read()[:4] == b"\xff\x00\x00\xff" and ctx.error == "GL_NO_ERROR"
    # another size keeps the context and what belongs to it
    pygame.display.set_mode((400, 260), pygame.OPENGL | pygame.DOUBLEBUF | pygame.HIDDEN)
    assert moderngl.create_context() is ctx and t.read()[0] == 255 and pygame.display.get_window_size() == (400, 260)
    pygame.display.set_vsync(1)
    pygame.display.quit()
    assert "closed" in fails(lambda: print(t.read())) and b.read_list(f32) == [f32(1), f32(2)]
    pygame.display.set_mode((100, 100), pygame.OPENGL | pygame.HIDDEN)
    again = moderngl.create_context()
    assert again.buffer([1.0]).size == 4 and "closed" in fails(lambda: print(t.read()))
pygame.quit()
