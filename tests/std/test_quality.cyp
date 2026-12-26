# needs OpenGL (for the last test)
# The governor with cards that only exist here: how long a frame takes follows from level and scale
import math, moderngl, quality, random

class Card:
    power: float                    # milliseconds for level 0 with the full scale
    step: float = 1.7               # factor for a level
    lazy: bool = False              # lowers its clock when it has little to do
    def ms(self, level: int, scale: float) -> float:
        t = self.power * self.step ** level * (0.25 + 0.75 * scale * scale) * random.uniform(0.95, 1.05)
        if self.lazy and t < 12.0: t += (12.0 - t) * 0.6
        return t
def play(q: quality.Governor, c: Card, frames: int) -> float:       # the part of the frames that were too slow
    late = 0
    for i in range(frames):
        t = c.ms(q.level, q.scale)
        late += t > 1000 / q.target
        q.add(t, 2.0)
    return late / frames

test "a fast card gets everything, a slow one the least":
    random.seed(1)
    q = quality.Governor(None, 60, 4)
    assert q.probing and q.level == 2
    play(q, Card(0.5), 200)
    assert not q.probing and q.level == 3 and q.scale == 1.0 and q.slow == ""
    q = quality.Governor(None, 60, 4)
    play(q, Card(14.0), 300)
    assert not q.probing and q.level == 0 and q.scale > 0.9
    q = quality.Governor(None, 60, 4)
    play(q, Card(60.0), 300)
    assert q.level == 0 and q.scale == 0.5 and q.slow == "card"
test "the frame rate is held on cards of every speed":
    for lazy in (False, True):
        for k in range(24):
            random.seed(k)
            c = Card(0.7 * 1.17 ** k, lazy=lazy)
            q = quality.Governor(None, 60, 4)
            play(q, c, 400)
            assert not q.probing
            late = play(q, c, 3000)
            assert late < 0.02 or q.scale == 0.5, f"{k} {lazy}: {late} with level {q.level} and scale {q.scale}"
test "the scale follows the scene and comes back":
    random.seed(3)
    c = Card(5.0)
    q = quality.Governor(None, 60, 1)
    play(q, c, 100)
    assert q.scale == 1.0
    c.power = 25.0
    play(q, c, 60)
    small = q.scale
    assert small < 0.75
    assert play(q, c, 600) < 0.03
    c.power = 5.0
    play(q, c, 900)
    assert q.scale == 1.0
test "a card with a low clock is not taken for a slow one":
    random.seed(4)
    c = Card(30.0, lazy=True)
    q = quality.Governor(None, 60, 1)
    play(q, c, 100)
    assert q.scale < 0.8
    c.power = 9.0                           # looks like 12 of 14 ms, but is much less
    play(q, c, 6000)
    assert q.scale > 0.95
test "no change without a need":
    random.seed(5)
    q = quality.Governor(None, 60, 1)
    n = 0
    for i in range(5000):
        q.add(13.0 * random.uniform(0.97, 1.03))
        n += q.changed
    assert n == 0
test "a level follows only when it may":
    random.seed(6)
    c = Card(4.0)
    q = quality.Governor(None, 60, 4)
    r = quality.Governor(None, 60, 4, free=True)
    play(q, c, 300)
    play(r, c, 300)
    a, b = q.level, r.level
    c.power = 40.0
    play(q, c, 3000)
    play(r, c, 3000)
    assert q.level == a and q.scale == 0.5
    assert r.level < b
test "what the player has chosen stays":
    random.seed(8)
    q = quality.Governor(None, 60, 4, level=3, free=True)
    play(q, Card(40.0), 3000)
    assert q.level == 3 and q.scale == 0.5
    q.restart()
    assert not q.probing and q.level == 3
    q = quality.Governor(None, 60, 4, level=1, least=0.8, most=0.8, free=True)
    play(q, Card(0.1), 3000)
    assert q.level == 1 and q.scale == 0.8
test "remembered without a context":
    random.seed(9)
    def make() -> quality.Governor: return quality.Governor(None, 60, 4, first=1, name="test without context", card="Card 1, driver 2", size=(640, 480))
    make().forget()
    q = make()
    assert q.probing and q.level == 1
    play(q, Card(3.0), 300)
    r = make()
    assert not q.probing and not r.probing and r.level == q.level
    r.forget()
    assert make().probing
test "limits, wrong numbers":
    q = quality.Governor(None, 120, 2, least=0.7, most=1.5, level=1)
    assert not q.probing and q.scale == 1.5
    q.limits(0.6, 1.0, 1)
    assert q.scale == 1.0
    q.add(math.nan, 1.0)
    q.add(-1.0, 1.0)
    assert q.card_ms == 0.0
    for f in (lambda: quality.Governor(None, 0), lambda: quality.Governor(None, 60, 0), lambda: quality.Governor(None, 60, 3, least=2.0, most=1.0)):
        try:
            f()
            assert False
        except ValueError: pass
test "with a card":
    ctx = moderngl.create_context(standalone=True)
    f = ctx.simple_framebuffer((64, 64))
    q = quality.Governor(ctx, 30, 3, name="test of quality", size=(64, 64))
    q.forget()
    q.restart()
    for i in range(400):
        with q:
            f.use()
            f.clear()
        ctx.finish()
    assert not q.probing and q.cpu_ms > 0 and q.card_ms >= 0
    r = quality.Governor(ctx, 30, 3, name="test of quality", size=(64, 64))       # remembered
    assert not r.probing and r.level == q.level
    r.forget()
    assert quality.Governor(ctx, 30, 3, name="test of quality", size=(64, 64)).probing
