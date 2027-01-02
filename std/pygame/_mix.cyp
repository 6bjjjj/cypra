# The mixing itself, for pygame.mixer: voices, volumes, fades, pitch, loops and queues. The Engine runs on a thread of its own (run) or, for tests and for making
# files, in the thread of the program. Orders come through a channel, and what has ended is told through another one. The samples of a sound are sent once, before it
# is played for the first time; a voice holds the list that it plays, so that a sound can be forgotten at any time.
#
# All changes happen over one block of 128 frames (3 ms) instead of at once: a jump in the volume would be heard as a click.

import _libm as _m

# (only the way to the loudspeakers is not Cypra)
extern "sound.h" link "ole32" def cym_open(rate: int, size: int, how: int) -> bool threadsafe
extern "sound.h" def cym_shut() threadsafe
extern "sound.h" def cym_wait() -> int threadsafe
extern "sound.h" def cym_put(x: list[f32], start: int, n: int) threadsafe
extern "sound.h" def cym_done() threadsafe

VOICES = 257            # the channels 0 ... 255 and one for the music
MUSIC = 256
BLOCK = 128
FOREVER = 1 << 60

# What an order does
PLAY = 0                # sound, number, loops: repetitions (-1: without end), frames: at most (-1: all); x, y: volume left and right, z: pitch, w: frames of fading in
QUEUE = 1               # sound, number; x, y, z
GAIN = 2                # x, y
PITCH = 3               # x
STOP = 4
FADE = 5                # frames: until silence
PAUSE = 6               # frames: 1 or 0
SEEK = 7                # frames: the place
LEARN = 8               # samples, left and right in turn, under the name `sound`
FORGET = 9              # sound
QUIT = 10
class Order:
    kind: int
    ch: int = 0
    sound: int = 0
    number: int = 0     # every play() has its own
    loops: int = 0
    frames: int = 0
    x: f32 = 0.0
    y: f32 = 0.0
    z: f32 = 0.0
    w: f32 = 0.0
    samples: list[i16] = []
# On the channel ch the sound `number` is over (or was only replaced or stopped), and `next` plays now, 0 for none. ch -1: the thread is ready, or with number 1 it
# could not open the device
struct Report:
    ch: int
    number: int
    next: int
    over: bool
# (the names are for mixer.cyp, where a Channel is something else)
type Orders = Channel[Order]
type News = Channel[Report]
def new_orders() -> Orders: return Channel[Order](4096)
def new_news() -> News: return Channel[Report](4096)

class Voice:
    sound: int = 0              # 0: nothing plays
    samples: list[i16] = []     # left and right in turn
    size: int = 0               # frames
    number: int = 0
    at: int = 0                 # the next frame, counted through all repetitions, and the fraction behind it
    part: float = 0.0
    end: int = 0
    left: int = FOREVER         # so many frames until the time is over
    step: float = 1.0
    l: f32 = 0.0                # volumes now, and where they are going
    r: f32 = 0.0
    to_l: f32 = 0.0
    to_r: f32 = 0.0
    fade: f32 = 1.0
    fade_step: f32 = 0.0        # per frame
    closing: bool = False       # the voice ends when the fade has reached 0
    hold: int = 0               # 1: pause from the next block on, 2: paused, 3: go on from the next block on
    played: int = 0
    next: int = 0               # what follows
    next_samples: list[i16] = []
    next_number: int = 0
    next_l: f32 = 0.0
    next_r: f32 = 0.0
    next_step: float = 1.0

class Engine:
    voices: list[Voice]
    out: list[f32]              # the last block, left and right in turn
    _tails: list[Voice]         # what was stopped or replaced and still fades out
    _one: list[f32]
    _span: list[f32]
    _ramp: list[f32]            # 0, 1, 2 ...
    _near: list[list[f32]]      # for another pitch: the four samples around each new one, and how far it is behind the second
    _far: list[f32]
    _sounds: dict[int, list[i16]]
    _news: Channel[Report]
    done: bool = False
    def __init__(self, news: Channel[Report]):
        self._news = news
        self._sounds = {}
        self.voices = [Voice() for _ in range(VOICES)]
        self._tails = [Voice() for _ in range(32)]
        self.out = [f32(0)] * (2 * BLOCK)
        self._one = [f32(0)] * (2 * BLOCK)
        self._span = [f32(0)] * (2 * (BLOCK * 16 + 8))
        self._ramp = [f32(i) for i in range(BLOCK)]
        self._near = [[f32(0)] * (2 * BLOCK) for _ in range(4)]
        self._far = [f32(0)] * (2 * BLOCK)

    def obey(self, o: Order):
        ch = o.ch
        v = self.voices[ch]
        kind = o.kind
        if kind == LEARN: self._sounds[o.sound] = o.samples
        elif kind == FORGET: self._sounds.pop(o.sound, None)
        elif kind == QUIT: self.done = True
        elif kind == PLAY or kind == QUEUE and v.sound == 0:
            if v.sound != 0:
                number = v.number
                self._let_go(ch)
                self._tell(ch, number, o.number, True)
                v = self.voices[ch]
            v.samples = self._sounds.get(o.sound, [])
            v.size = len(v.samples) // 2
            v.sound, v.number, v.at, v.part = o.sound, o.number, 0, 0.0
            most = FOREVER // max(v.size, 1)        # times
            v.end = v.size if kind == QUEUE else v.size * (most if o.loops < 0 or o.loops >= most else o.loops + 1)
            v.left = FOREVER if kind == QUEUE or o.frames < 0 else o.frames
            v.l, v.r, v.to_l, v.to_r, v.step = o.x, o.y, o.x, o.y, float(o.z)
            v.fade, v.fade_step, v.closing, v.hold, v.played = f32(1), f32(0), False, 0, 0
            if kind == PLAY and o.w > 0:
                v.fade = 0
                v.fade_step = 1 / o.w
            v.next = 0
            if kind == QUEUE: self._tell(ch, 0, o.number, False)
        elif kind == QUEUE:
            v.next, v.next_samples = o.sound, self._sounds.get(o.sound, [])
            v.next_number, v.next_l, v.next_r, v.next_step = o.number, o.x, o.y, float(o.z)
        elif v.sound == 0: return
        elif kind == GAIN: v.to_l, v.to_r = o.x, o.y
        elif kind == PITCH: v.step = float(o.x)
        elif kind == STOP:
            number = v.number
            self._let_go(ch)
            self._tell(ch, number, 0, True)
        elif kind == FADE:
            v.closing = True
            v.fade_step = -v.fade / f32(max(o.frames, BLOCK))
        elif kind == PAUSE: v.hold = (1 if v.hold in [0, 3] else v.hold) if o.frames == 1 else (3 if v.hold in [2, 3] else 0)
        elif kind == SEEK: v.at, v.part = v.at - v.at % max(v.size, 1) + min(o.frames, v.size), 0.0
    def _tell(self, ch: int, number: int, next: int, over: bool): self._news.send(Report(ch, number, next, over))

    # The voice of a channel makes room: it fades out for itself
    def _let_go(self, ch: int):
        v = self.voices[ch]
        v.next = 0
        if v.hold != 2:
            for k in range(len(self._tails)):
                t = self._tails[k]
                if t.sound == 0:
                    v.closing, v.fade_step = True, -v.fade / f32(BLOCK)
                    self._tails[k], self.voices[ch] = v, t
                    return
        v.sound = 0

    # The next n <= BLOCK frames into `out`
    def mix(self, n: int):
        out = self.out
        for i in range(2 * n): out[i] = 0
        for ch in range(VOICES):
            v = self.voices[ch]
            if v.sound != 0 and v.hold != 2:
                over = self._add(v, ch, n)
                v.played += n
                if over:
                    self._tell(ch, v.number, 0, True)
                    v.sound, v.next, v.samples = 0, 0, []
        for t in self._tails:
            if t.sound != 0 and self._add(t, -1, n): t.sound, t.samples = 0, []
        # loud passages are bent below 1 instead of being cut off: up to 0.75 nothing changes
        for i in range(2 * n):
            x = out[i]
            a = x if x > 0 else -x
            t = (a - 0.75) * 4
            y = 0.75 + 0.25 * (t / (1 + (t if t > 0 else 0)))
            b = a if a <= 0.75 else y
            out[i] = b if x > 0 else -b

    # Adds one voice; True when it has come to its end
    def _add(self, v: Voice, ch: int, n: int) -> bool:
        # most voices only play on: their samples go into the sum directly
        plain = v.step == 1.0 and v.part == 0.0 and v.at + n < v.end
        over = False if plain else self._fill(v, ch, n)
        frames = f32(n)
        a, b = v.fade, v.fade + v.fade_step * frames
        if b >= 1:
            b = 1
            if v.fade_step > 0: v.fade_step = 0
        if b <= 1e-6 and v.fade_step < 0:
            b = 0
            over = over or v.closing
        v.fade = b
        if v.left <= n:         # the time is over
            b = 0
            over = True
        v.left -= n
        if v.hold == 1: v.hold, b = 2, f32(0)
        elif v.hold == 3: v.hold, a = 0, f32(0)
        l0, r0, l1, r1 = v.l * a, v.r * a, v.to_l * b, v.to_r * b
        v.l, v.r = v.to_l, v.to_r
        dl, dr = (l1 - l0) / frames, (r1 - r0) / frames
        if plain:
            _add_frames(v.samples, v.size, v.at, self.out, n, l0, r0, dl, dr, self._ramp)
            v.at += n
            return over
        out, one, ramp = self.out, self._one, self._ramp
        for i in range(n):
            k = ramp[i]
            out[2 * i] += one[2 * i] * (l0 + dl * k)
            out[2 * i + 1] += one[2 * i + 1] * (r0 + dr * k)
        return over

    # The samples of a voice into _one
    def _fill(self, v: Voice, ch: int, n: int) -> bool:
        one, span, done = self._one, self._span, 0
        while True:
            if v.step == 1.0 and v.part == 0.0:
                m = max(min(n - done, v.end - v.at), 0)
                _fetch(v.samples, v.size, v.at, v.end, one, done, m)
                v.at += m
            else:
                # between four frames runs a curve of third degree
                rest = (float(v.end - v.at) - v.part) / v.step          # (without end and very deep: more than an int can hold)
                m = n - done if rest >= n - done else max(int(-_m.floor(-rest)), 0)
                if m > 0:
                    _fetch(v.samples, v.size, v.at - 1, v.end, span, 0, int(v.part + m * v.step) + 4)
                    a, b, c, d, far = self._near[0], self._near[1], self._near[2], self._near[3], self._far
                    part, step = v.part, v.step
                    for i in range(m):
                        p = part + i * step
                        k = int(p)
                        q, f = 2 * k, f32(p - k)
                        a[2 * i], a[2 * i + 1], b[2 * i], b[2 * i + 1] = span[q], span[q + 1], span[q + 2], span[q + 3]
                        c[2 * i], c[2 * i + 1], d[2 * i], d[2 * i + 1] = span[q + 4], span[q + 5], span[q + 6], span[q + 7]
                        far[2 * i], far[2 * i + 1] = f, f
                    for i in range(2 * m):
                        s0, s1, s2, s3, f = a[i], b[i], c[i], d[i], far[i]
                        one[2 * done + i] = s1 + f * 0.5 * (s2 - s0 + f * (2 * s0 - 5 * s1 + 4 * s2 - s3 + f * (3 * (s1 - s2) + s3 - s0)))
                    p = v.part + m * v.step
                    v.at += int(p)
                    v.part = p - int(p)
            done += m
            if done == n and (v.at < v.end or v.next != 0): return False
            if v.next == 0:
                for i in range(2 * done, 2 * n): one[i] = 0
                return True
            # the next sound begins right here
            if ch >= 0: self._tell(ch, v.number, v.next_number, True)
            v.samples = v.next_samples
            v.size = len(v.samples) // 2
            v.sound, v.number, v.at, v.part, v.end, v.step = v.next, v.next_number, 0, 0.0, v.size, v.next_step
            v.l, v.r, v.to_l, v.to_r, v.next, v.played = v.next_l, v.next_r, v.next_l, v.next_r, 0, 0


# n frames of a sound, repeated without end, into the sum, with volumes that go from l and r on by dl and dr per frame. ramp: 0, 1, 2 ...
def _add_frames(s: list[i16], size: int, at: int, out: list[f32], n: int, l: f32, r: f32, dl: f32, dr: f32, ramp: list[f32]):
    k = f32(1) / 32768
    i, to = at % size, 0
    while to < n:
        m = min(size - i, n - to)
        a, b = 2 * i, 2 * to
        if dl == 0 and dr == 0:
            for j in range(m):
                out[b + 2 * j] += f32(s[a + 2 * j]) * k * l
                out[b + 2 * j + 1] += f32(s[a + 2 * j + 1]) * k * r
        else:
            for j in range(m):
                out[b + 2 * j] += f32(s[a + 2 * j]) * k * (l + dl * ramp[to + j])
                out[b + 2 * j + 1] += f32(s[a + 2 * j + 1]) * k * (r + dr * ramp[to + j])
        i = 0
        to += m
# Frames at .. at + n - 1 as numbers between -1 and 1; the sound follows itself again and again up to frame `end`, everything outside is 0
def _fetch(s: list[i16], size: int, start: int, end: int, out: list[f32], to: int, n: int):
    k = f32(1) / 32768
    at, done = start, 0
    while done < n:
        rest = n - done
        b = 2 * (to + done)
        m = rest
        if size <= 0 or at >= end or at < 0:
            if at < 0 and size > 0 and -at < rest: m = -at
            for j in range(2 * m): out[b + j] = 0
        else:
            i = at % size
            m = min(size - i, rest, end - at)
            a = 2 * i
            for j in range(2 * m): out[b + j] = f32(s[a + j]) * k
        at += m
        done += m

# The thread. `size`: how many frames wait in the device at most; how: 0 loudspeakers, 1 silent, 2 no device
def run(rate: int, size: int, how: int, orders: Channel[Order], news: Channel[Report]):
    if not cym_open(rate, size, how):
        cym_shut()
        news.send(Report(-1, 1, 0, False))
        return
    try:
        news.send(Report(-1, 0, 0, False))
        e = Engine(news)
        at = BLOCK
        while not e.done:
            n = cym_wait()
            if n < 0: break
            while n > 0:
                if at == BLOCK:
                    while (o := orders.try_recv()) is not None: e.obey(o)
                    e.mix(BLOCK)
                    at = 0
                m = min(n, BLOCK - at)
                cym_put(e.out, at, m)
                at += m
                n -= m
            cym_done()
    finally: cym_shut()
