# Broken and extreme input for the modules of games: pictures of 0 or 1 pixels, places outside, negative sizes, lists that are too short, pictures onto themselves, sounds
# of 0 samples, numbers that are not finite. Every case has a result or raises an exception that belongs to the caller; an IndexError would come from inside.
import random, math, io, pygame, synth
from pygame.surface import Surface
from pygame.rect import Rect
from PIL import Image
import pygame.draw as draw, pygame.transform as tr, pygame.mask as mask, pygame.image as image, pygame.mixer as mixer

SIZES = [0, 0, 1, 1, 1, 2, 3, 7, 8, 9, 15, 16, 17, 31, 33]
PLACES = [-1000, -33, -17, -8, -1, 0, 0, 0, 1, 2, 5, 8, 16, 1000]
WILD = [1 << 40, -(1 << 40), 1 << 62, -(1 << 62), 9223372036854775807, -9223372036854775807]
rnd = random.Random(77)
def size() -> int: return rnd.choice(SIZES)
def place() -> int: return rnd.choice(WILD) if rnd.random() < 0.03 else rnd.choice(PLACES)
def extent() -> int: return rnd.choice([-1000, -5, -1]) if rnd.random() < 0.15 else rnd.choice(WILD) if rnd.random() < 0.03 else size()
def real() -> float: return rnd.choice([1e300, -1e300, 1e18, -1e18, math.inf, -math.inf, math.nan, 0.0, -0.0, 1e-320]) if rnd.random() < 0.08 else rnd.random() * 60 - 15
def area() -> (int, int, int, int): return (place(), place(), extent(), extent())
def colour() -> (int, int, int, int): return (rnd.randrange(256), rnd.randrange(256), rnd.randrange(256), rnd.choice([0, 1, 255, 255, rnd.randrange(256)]))
def picture(w: int, h: int) -> Surface:
    alpha = rnd.random() < 0.5
    s = Surface((w, h), pygame.SRCALPHA if alpha else 0)
    for i in range(w * h): s._px[i] = u32((rnd.choice([0, 255, rnd.randrange(256)]) if alpha else 255) << 24 | rnd.choice([0, 0xFFFFFF, rnd.randrange(1 << 24)]))
    if rnd.random() < 0.2: s.set_colorkey((0, 0, 0))
    if rnd.random() < 0.2: s.set_alpha(rnd.choice([0, 1, 128, 255]))
    if rnd.random() < 0.2: s.set_clip(Rect(area()))
    return s
def a_picture() -> Surface:
    s = picture(size(), size())
    if rnd.random() < 0.25 and s.width > 2 and s.height > 2: return s.subsurface((1, 1, rnd.randrange(s.width - 1), rnd.randrange(s.height - 1)))
    return s
def show(s: Surface) -> str: return f"{s.width}x{s.height} {len(s._px)}"
def data(n: int) -> bytes: return [u8(rnd.randrange(256)) for _ in range(max(n, 0))]

def surfaces() -> str:
    a, b = a_picture(), a_picture()
    f = rnd.choice([0, 0, 0, 1, 2, 3, 4, 5, 6, 7, 8, 9, 16, 17, 18, 99])
    what = rnd.randrange(12)
    out = f"surface {what} "
    if what < 3: out += str(a.blit(b, (place(), place()), special_flags=f))
    elif what < 5: out += str(a.blit(b, (place(), place()), area(), f))
    elif what == 5: out += str(a.blit(a, (place(), place()), None if rnd.random() < 0.5 else area(), f))
    elif what == 6 and a.width > 1 and a.height > 1:      # parts of one picture that overlap
        p, q = a.subsurface((0, 0, a.width - 1, a.height - 1)), a.subsurface((1, 1, a.width - 1, a.height - 1))
        out += str(p.blit(q, (place(), place()), None, f)) if rnd.random() < 0.5 else str(q.blit(p, (place(), place()), None, f))
    elif what == 7: out += str(a.fill(colour(), None, f))
    elif what == 8: out += str(a.fill(colour(), area(), f))
    elif what == 9: a.scroll(place(), place())
    elif what == 10: a = a.convert() if rnd.random() < 0.5 else a.convert_alpha()
    else: a = a.subsurface(area())
    return out + " " + show(a)
def transforms() -> str:
    a = a_picture()
    what = rnd.randrange(13)
    s = (extent(), extent())
    if abs(s[0]) > 1000 or abs(s[1]) > 1000: s = (3, 4)
    t = a
    if what == 0: t = tr.flip(a, rnd.random() < 0.5, rnd.random() < 0.5)
    elif what == 1: t = tr.scale(a, s)
    elif what < 4: t = tr.smoothscale(a, s)
    elif what == 4: t = tr.rotate(a, rnd.choice([0.0, 90.0, -270.0, 45.0, 1e-9, 1e7]))
    elif what == 5: t = tr.rotozoom(a, rnd.random() * 400, rnd.choice([0.0, 0.01, 1.0, 2.5, -1.0]))
    elif what == 6: t = tr.gaussian_blur(a, rnd.choice([-3, 0, 1, 5, 40]), rnd.random() < 0.5)
    elif what == 7: t = tr.box_blur(a, rnd.choice([-3, 0, 1, 5, 40]), rnd.random() < 0.5)
    elif what == 8: t = tr.scale2x(a)
    elif what == 9: t = tr.chop(a, area())
    elif what == 10: t = tr.grayscale(a)
    elif what == 11: t = tr.laplacian(a)
    else: return f"transform {what} {tr.average_color(a, None if rnd.random() < 0.5 else area())}"
    return f"transform {what} {show(t)}"
def shapes() -> str:
    a = a_picture()
    c, w = colour(), rnd.choice([-1, 0, 1, 1, 2, 5, 100])
    p = lambda: (real(), real())
    what = rnd.randrange(10)
    out = Rect(0, 0, 0, 0)
    if what == 0: out = draw.line(a, c, p(), p(), w)
    elif what == 1: out = draw.aaline(a, c, p(), p())
    elif what == 2: out = draw.lines(a, c, rnd.random() < 0.5, [p() for _ in range(rnd.randrange(5))], w)
    elif what == 3: out = draw.polygon(a, c, [p() for _ in range(rnd.randrange(6))], w)
    elif what == 4: out = draw.circle(a, c, p(), real(), w)
    elif what == 5: out = draw.ellipse(a, c, area(), w)
    elif what == 6: out = draw.rect(a, c, area(), w, rnd.choice([-1, 0, 3, 1000]))
    elif what == 7: out = draw.arc(a, c, area(), real(), real(), w)
    elif what == 8: out = draw.aacircle(a, c, p(), real(), w)
    else: out = draw.aalines(a, c, rnd.random() < 0.5, [p() for _ in range(rnd.randrange(5))])
    return f"draw {what} {out} {show(a)}"
def masks() -> str:
    a, b = mask.from_surface(a_picture(), rnd.choice([-1, 0, 127, 254, 255, 300])), mask.from_surface(a_picture())
    o = (place(), place())
    c = a.overlap_mask(b, o)
    a.draw(b, (place(), place()))
    a.erase(b, (place(), place()))
    if rnd.random() < 0.3: a.invert()
    return f"mask {a.count()} {b.count()} {a.overlap(b, o)} {a.overlap_area(b, o)} {c.count()} {a.centroid()} {len(a.outline())} {show(a.to_surface())} {mask.Mask((extent() % 100, 3), True).count()}"
def bytes_of() -> str:
    f = rnd.choice(["RGB", "RGBA", "BGRA", "RGBX", "ARGB", "P", ""])
    n = 4 if len(f) == 4 else 3
    if rnd.random() < 0.4: return f"bytes {f} {len(x := image.tobytes(a_picture(), f, rnd.random() < 0.5))}"
    w, h = extent(), extent()
    if abs(w) > 1000 or abs(h) > 1000: w = 2
    if abs(h) > 1000: h = 2
    return f"bytes {f} {w}x{h} {show(image.frombytes(data(w * h * n + rnd.choice([0, 0, 0, -1, 1, -n])), (w, h), f, rnd.random() < 0.5))}"
MODES = ["1", "L", "LA", "RGB", "RGBA", "I;16"]
def pil() -> str:
    m = rnd.choice(MODES)
    n = {"1": 1, "L": 1, "LA": 2, "I;16": 2, "RGB": 3, "RGBA": 4}[m]
    w, h = size(), size()
    a = Image.new(m, (w, h)) if m == "1" else Image.frombytes(m, (w, h), data(w * h * n + rnd.choice([0, 0, 0, 0, 0, 0, -1, 1])))
    what = rnd.randrange(8)
    sum_of = lambda im: f"{im.mode} {im.size} {len(x := im.tobytes())}"
    s = (rnd.choice([-1, 0, 1, 2, 9, 40]), rnd.choice([-1, 0, 1, 2, 9, 40]))
    if what < 2: return f"PIL resize {sum_of(a.resize(s, rnd.randrange(6)))}"
    if what == 2: return f"PIL box {sum_of(a.resize(s, rnd.randrange(6), (real(), real(), real(), real())))}"
    if what == 3: return f"PIL convert {sum_of(a.convert(rnd.choice(MODES)))}"
    if what == 4: return f"PIL crop {sum_of(a.crop((rnd.choice(PLACES) % 50, rnd.choice(PLACES) % 50, rnd.choice(PLACES) % 50, rnd.choice(PLACES) % 50)))}"
    if what == 5:
        a.paste(a, (place(), place()))
        return f"PIL onto itself {sum_of(a)}"
    if what == 6:
        f = a.encoded("PNG", 1)
        if rnd.random() < 0.5 and len(f) > 0:
            for _ in range(3): f[rnd.randrange(len(f))] = u8(rnd.randrange(256))
            f = f[:rnd.randrange(len(f) + 1)]
        return f"PIL png {sum_of(Image.open(io.BytesIO(f)))}"
    return f"PIL blend {sum_of(Image.blend(a, a.resize(s), 0.3))}"
# Every kind of order with every kind of number, in any order. The rule: only the line that gives the number may raise, never the mixing itself; a call that raised has
# changed nothing; and a proper sound can be heard afterwards
beep: list[float] = [0.5 * math.sin(i * 0.1) for i in range(900)]
def millis() -> int: return rnd.choice([0, 0, -1, 1, 3, 20, 1000, 1 << 40, 1 << 62, -(1 << 62)])
def level() -> float: return rnd.choice([0.0, 0.5, 1.0, -1.0, 7.0, 1e300, math.inf, -math.inf, math.nan, 1e-320])
def order(c: mixer.Channel, s: mixer.Sound):
    m = mixer.music
    match rnd.randrange(18):
        case 0 | 1 | 2: c.play(s, rnd.choice([0, 1, -1, -7, 1 << 62]), millis(), millis(), rnd.choice([1.0, 1.0, 0.05, 0.1, 1.37, 16.0, 0.0, math.nan]))
        case 3: s.play(rnd.choice([0, -1]), millis(), 0, level(), 1.0, (real(), real(), real()), real())
        case 4: c.queue(s)
        case 5: c.stop()
        case 6: c.pause()
        case 7: c.unpause()
        case 8: c.fadeout(millis())
        case 9: c.set_volume(level())
        case 10: c.set_volume(level(), level())
        case 11: c.set_pitch(rnd.choice([0.05, 0.1, 1.0, 16.0, 17.0, -1.0, math.nan, math.inf]))
        case 12: c.set_place((real(), real(), real()), real())
        case 13: c.set_source_location(real(), real())
        case 14: s.set_volume(level())
        case 15:
            m._sound = s
            m.play(rnd.choice([0, -1, 5]), rnd.choice([0.0, 0.001, 1e300, math.inf, math.nan, -3.0]), millis())
        case 16: m.set_pos(real())
        case _: m.set_volume(level())
def sounds() -> str:
    mixer.quit()
    mixer.init(devicename="memory")
    all_ = [mixer.Sound(buffer=data(rnd.choice([0, 1, 3, 4, 5, 8, 400, 1024]))) for _ in range(3)]
    for _ in range(12):
        c = mixer.Channel(rnd.randrange(3))
        was = c.get_busy()
        try: order(c, rnd.choice(all_))
        except (ValueError, OverflowError) as e: assert str(e) != "" and c.get_busy() == was, "a refused order has changed the channel"
        try: x = mixer.render(rnd.choice([0.0, 0.001, 0.01]))
        except Exception as e: raise AssertionError(f"the mixing itself raised {e!r}")
    mixer.stop()
    mixer.music.stop()
    mixer.render(0.01)
    s = mixer.Sound(array=beep)
    mixer.Channel(1).play(s)
    y = mixer.render(900 / 44100)
    assert y == s.get_raw(), "a proper sound is not heard as it is any more"
    return "mixer"
def samples() -> str:
    x = synth.noise(rnd.choice([0.0, 0.0, 0.00003, 0.001, 0.01]), seed=rnd.randrange(9))
    y = synth.noise(rnd.choice([0.0, 0.00003, 0.02]))
    show_x = lambda v: f"{len(v)} {len(v)}"
    what = rnd.randrange(12)
    if what == 0: return f"synth tone {show_x(synth.tone(rnd.choice(['sine', 'triangle', 'square', 'saw', 'none']), rnd.choice([0.0, -5.0, 440.0, 30000.0, 1e9]), rnd.choice([0.0, -1.0, 0.0005, 0.01])))}"
    if what == 1: return f"synth reverb {show_x(synth.reverb(x, rnd.choice([0.0, -1.0, 0.0001, 0.05]), 0.4))}"
    if what == 2: return f"synth normalize {show_x(synth.normalize(x if rnd.random() < 0.7 else synth.silence(0.001)))}"
    if what == 3: return f"synth mix {show_x(synth.mix(x, y))} {show_x(synth.mix())}"
    if what == 4: return f"synth add {show_x(synth.add(x, y, rnd.choice([0.0, 0.001, 5.0, -1.0]), 0.5, rnd.random() < 0.5))}"
    if what == 5: return f"synth loop {show_x(synth.loop(x, rnd.choice([0.0, 0.001, 5.0])))}"
    if what == 6: return f"synth speed {show_x(synth.speed(x, rnd.choice([0.0, -1.0, 0.01, 1.0, 1e9])))}"
    if what == 7: return f"synth echo {show_x(synth.echo(x, rnd.choice([0.0, 0.001, -0.1]), 0.4, rnd.choice([0, 1, 4, -1])))}"
    if what == 8: return f"synth fade {show_x(synth.fade(x, rnd.choice([0.0, 0.1, 5.0]), rnd.choice([0.0, 0.1])))}"
    if what == 9: return f"synth lowpass {show_x(synth.lowpass(x, rnd.choice([0.0, 100.0, 1e6, -1.0])))}"
    if what == 10: return f"synth join {show_x(synth.join(x, y))} {show_x(synth.envelope(x))}"
    w = synth.to_wav(x, y) if rnd.random() < 0.5 else synth.to_wav([f32(math.nan), f32(math.inf), f32(-3), f32(3)] + x)
    return f"synth wav {len(w)} {len(w)}"

test "broken input":
    for k in range(3600):
        rnd.seed(k)
        what = k % 9
        try: out = surfaces() if what < 2 else transforms() if what == 2 else shapes() if what == 3 else masks() if what == 4 else bytes_of() if what == 5 else pil() if what == 6 else sounds() if what == 7 else samples()
        except (ValueError, OverflowError, OSError, pygame.error) as e: assert str(e) != "", f"case {k}"
        except Exception as e: raise AssertionError(f"case {k}: {e!r}")
    mixer.quit()
