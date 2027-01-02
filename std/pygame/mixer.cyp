# pygame.mixer: sounds and music. Written in Cypra, output through WASAPI.
#
#     import pygame
#     pygame.mixer.init()                                     # pygame.init() is enough, too
#     hit = pygame.mixer.Sound("hit.wav")                     # or Sound(buffer=bytes), Sound(array=[0.0, 0.5, ...])
#     hit.play()
#     hit.play(volume=0.5, pitch=1.2)                         # not in pygame: volume, pitch (2: an octave higher) and place of this one
#     hit.play(at=(3, 0, -5), reach=16)                       # 3 to the right and 5 in front of the listener; silent from 16 on
#     pygame.mixer.music.load("song.wav");  pygame.mixer.music.play(-1, fade_ms=2000)
#
# A thread of its own mixes, so the sound does not stop or crackle while the program calculates. Volumes, stops and pauses change within 3 ms, not at once,
# which avoids clicks; loud mixtures are bent below the limit instead of cut.
#
# For tests: init(devicename="memory") uses no device, mixer.render(seconds) gives what would have been heard, as bytes (16 bits, stereo).
# init(devicename="off") plays into nothing in real time, "mute" uses the device but sends silence. The variable CYPRA_AUDIO=off does it for any program.
#
# Differences from pygame: WAV is the only file format; play() gives an optional channel, as in pygame, so test it before use; there are at most 256 channels;
# volumes are not rounded to 1/128; the functions work only on the main thread.

import _wave, bits, os, time
import _libm as _m
import pygame._mix as _x
import pygame._window as _w
from pygame.surface import error
from pygame.constants import NOEVENT

extern "sound.h" def cym_ask_stop(on: bool) threadsafe
extern "sound.h" def cym_late() -> int threadsafe
extern "sound.h" def cym_why() -> str threadsafe
extern "sound.h" def cym_nap(ms: i32) threadsafe

class _Channel:             # what the program has set for a channel, and what it knows of it
    playing: int = 0        # the number of the sound that plays, 0 for none
    began: float = 0.0      # for get_pos(): when it began, and since when it pauses (0: it plays)
    paused: float = 0.0
    sound: Sound? = None
    number: int = 0
    waiting: Sound? = None
    waiting_number: int = 0
    left: float = 1.0
    right: float = 1.0
    place_left: float = 1.0
    place_right: float = 1.0
    event: int = NOEVENT
class _State:
    rate: int = 0           # 0: not in use
    size: int = -16
    channels: int = 2
    ask: (int, int, int, int) = (44100, -16, 2, 512)
    auto: bool = False      # pygame.init() was called: the first use opens the device
    engine: _x.Engine? = None
    ch: list[_Channel] = []
    count: int = 8
    reserved: int = 0
    last: int = 0           # the number of the sound that began last
    watching: bool = False
    ended: list[int] = []   # channels whose sound is over, for the events
    orders: _x.Orders? = None               # to the mixing thread, and from it
    news: _x.News? = None
    task: Task[None]? = None
    names: int = 0          # the name of the sound that was made last
    known: dict[int, int] = {}                      # the sounds whose samples the thread has: bytes; those that were played last stand at the end
    bytes: int = 0
_s = _State()
_ROOM = 64 << 20            # so many bytes of samples stay with the thread; the sounds that were not played for the longest time are forgotten first

# ---------------------------------------------------------------- the device

# The defaults of init()
def pre_init(frequency: int = 44100, size: int = -16, channels: int = 2, buffer: int = 512, devicename: str? = None):
    _s.ask = (frequency if frequency > 0 else 44100, size if size != 0 else -16, channels if channels > 0 else 2, buffer if buffer > 0 else 512)
def init(frequency: int = 0, size: int = 0, channels: int = 0, buffer: int = 0, devicename: str? = None, allowedchanges: int = 5):
    if _s.rate != 0: return
    rate, bits_, chans, wait = frequency if frequency > 0 else _s.ask[0], size if size != 0 else _s.ask[1], channels if channels > 0 else _s.ask[2], buffer if buffer > 0 else _s.ask[3]
    if bits_ not in [-16, 16, 8, 32]: raise ValueError(f"unsupported size {bits_}")
    if chans != 1 and chans != 2: raise ValueError("'channels' must be 1 or 2")
    if rate < 4000 or rate > 192000: raise ValueError("'frequency' must be between 4000 and 192000")
    env = os.environ.get("CYPRA_AUDIO") ?? ("off" if (os.environ.get("SDL_AUDIODRIVER") ?? "") == "dummy" else "")
    name = devicename if devicename is not None else env
    if name not in ["", "off", "mute", "memory"]: raise error(f"unknown device {name!r}: leave it out for the loudspeakers, or give \"off\", \"mute\" or \"memory\"")
    news = _x.new_news()
    _s.news = news
    if name == "memory": _s.engine = _x.Engine(news)
    else:
        cym_ask_stop(False)
        orders = _x.new_orders()
        _s.orders = orders
        # at least 20 ms: Windows asks for new sound every 10 ms
        _s.task = spawn _x.run(rate, max(2 * wait, rate // 50), 2 if name == "off" else 1 if name == "mute" else 0, orders, news)
        first = news.recv()
        if first is None or first!.number != 0:
            _s.task = None
            raise error(cym_why())
    _s.rate, _s.size, _s.channels = rate, bits_, chans
    while len(_s.ch) < _x.VOICES: _s.ch.append(_Channel())
def quit():
    _s.auto = False
    if _s.rate == 0: return
    if (t := _s.task) is not None:
        cym_ask_stop(True)
        _send(_x.Order(_x.QUIT))
        t.join()                                    # until the thread has closed the device
    _s.engine, _s.task, _s.orders, _s.news = None, None, None, None
    _s.rate, _s.bytes = 0, 0
    _s.known.clear()
    _s.ended.clear()
    for c in _s.ch: c.sound, c.waiting, c.event, c.playing = None, None, NOEVENT, 0
    music._sound = None
# For pygame.init(): opens the device when the first sound is made
def prepare(): _s.auto = True
# (frequency, size, channels), or None before init()
def get_init() -> (int, int, int)?:
    if _s.rate == 0 and _s.auto: init()
    return (_s.rate, _s.size, _s.channels) if _s.rate != 0 else None
def _need():
    if _s.rate == 0:
        if not _s.auto: raise error("mixer not initialized")
        init()
def get_sdl_mixer_version(linked: bool = True) -> (int, int, int): return (2, 8, 0)
def _send(o: _x.Order):
    _hear()
    if (e := _s.engine) is not None: e.obey(o)
    elif (c := _s.orders) is not None: c.send(o)
def _order(kind: int, ch: int, frames: int = 0, x: float = 0.0, y: float = 0.0): _send(_x.Order(kind, ch, frames=frames, x=f32(x), y=f32(y)))
# What has happened on the mixing thread since the last question
def _hear():
    news = _s.news
    if news is None: return
    while (r := news!.try_recv()) is not None:
        if r!.ch < 0: continue
        c = _s.ch[r!.ch]
        if c.playing == r!.number: c.playing = r!.next
        if r!.over and _s.watching: _s.ended.append(r!.ch)
# The number of what plays on a channel, or 0
def _now(i: int) -> int:
    _hear()
    return _s.ch[i].playing
# The name of a sound for an order; its samples go ahead when the thread does not have them
def _known(s: Sound) -> int:
    n = _s.known.pop(s._name, -1)
    if n < 0:
        n = 2 * len(s._samples)
        _send(_x.Order(_x.LEARN, sound=s._name, samples=s._samples))
        _s.bytes += n
        while _s.bytes > _ROOM and len(_s.known) > 0:
            old = next(iter(_s.known))
            _s.bytes -= _s.known.pop(old)
            _send(_x.Order(_x.FORGET, sound=old))
    _s.known[s._name] = n
    return s._name

# After init(devicename="memory"): the next seconds of the mixture
def render(seconds: float) -> bytes:
    e = _s.engine
    if e is None: raise error("render() needs init(devicename=\"memory\")")
    total = max(int(round(seconds * _s.rate)), 0)
    out = [u8(0)] * (4 * total)
    for at in range(0, total, _x.BLOCK):
        n = min(total - at, _x.BLOCK)
        e.mix(n)
        _hear()
        x = e.out
        for i in range(2 * n):
            k = i32(min(max(float(x[i]) * 32768.0 + 0.5, -32768.0), 32767.0) + 32768.0) - 32768      # (never below 0, so that i32() rounds down)
            out[4 * at + 2 * i], out[4 * at + 2 * i + 1] = u8(k & 255), u8(k >> 8 & 255)
    return out
# How often the device had to wait for the mixing thread since init(): each time may be heard as a crackle
def underruns() -> int: return cym_late()
# For tests: how many sounds the mixing thread has
def held() -> int: return len(_s.known)

def _whole(x: float) -> int:
    v = int(_m.floor(x + 0.5))
    return -32768 if v < -32768 else 32767 if v > 32767 else v

# ---------------------------------------------------------------- sounds

class Sound:
    _name: int
    _samples: list[i16]             # always two channels, left and right in turn
    _frames: int
    _volume: float
    # Sound("hit.wav"), Sound(file=...), Sound(buffer=b): b as described by init(), usually 16 bits and two channels. Sound(array=a): a list of numbers between -1 and 1
    # (one channel, as the module synth makes them), or a numpy array of int16 with the shape (n,) or (n, 2). A path may also be the bytes of a WAV file
    def __init__(self, file=None, buffer: bytes? = None, array=None):
        _need()
        x: list[i16] = []
        if buffer is not None: x = _from_buffer(buffer)
        elif array is not None:
            if hasattr(array, "ravel"):
                b = array.ravel().tolist()
                two = len(array.shape) == 2
                for v in b:
                    x.append(i16(v))
                    if not two: x.append(i16(v))
            else:
                for v in array:
                    k = i16(_whole(float(v) * 32767.0))
                    x.append(k)
                    x.append(k)
        elif file is not None: x = _from_file(file)
        else: raise TypeError("a Sound is made from a file, a buffer or an array")
        _s.names += 1
        self._name = _s.names
        self._samples = x
        self._frames = len(x) // 2
        self._volume = 1.0
    # loops: how often it is repeated afterwards (-1: until stop); maxtime and fade_ms in milliseconds (0: none). None when all channels are busy.
    # volume: a number, or (left, right). at: the place of the source seen from the listener, (right, up, back); it is silent from `reach` on
    def play(self, loops: int = 0, maxtime: int = 0, fade_ms: int = 0, volume=1.0, pitch: float = 1.0, at: (float, float, float)? = None, reach: float = 16.0) -> Channel?:
        c = find_channel()
        if c is None: return None
        l, r = _pair(volume)
        k = _s.ch[c._id]
        k.left, k.right, k.place_left, k.place_right = l, r, 1.0, 1.0
        if at is not None: k.place_left, k.place_right = _place(at, reach)
        c._start(self, loops, maxtime, fade_ms, pitch)
        return c
    def stop(self):
        for i in self._where(): Channel(i).stop()
    def fadeout(self, time: int):
        for i in self._where(): Channel(i).fadeout(time)
    def set_volume(self, value: float):
        self._volume = _level(value)
        for i in self._where(): _gain(i)
    def get_volume(self) -> float: return self._volume
    def get_num_channels(self) -> int: return len(self._where())
    def get_length(self) -> float: return self._frames / max(_s.rate, 1)
    # The samples in the format of init()
    def get_raw(self) -> bytes:
        x = self._samples
        out: bytes = []
        for i in range(0, len(x), 2 if _s.channels == 1 else 1):
            if _s.size == 8: out.append(u8((int(x[i]) >> 8) + 128))
            elif _s.size == 32: bits.append_f32(out, f32(x[i]) / 32768)
            else: bits.append_i16(out, x[i])
        return out
    def _where(self) -> list[int]:
        _update()
        return [i for i in range(len(_s.ch)) if _s.ch[i].sound is self and _now(i) != 0]

def _from_buffer(b: bytes) -> list[i16]:
    x: list[i16] = []
    each = 1 if _s.size == 8 else 4 if _s.size == 32 else 2
    for i in range(0, len(b) - each + 1, each):
        v = i16((int(b[i]) - 128) << 8) if each == 1 else i16(_whole(float(bits.f32_at(b, i)) * 32768.0)) if each == 4 else i16(bits.i16_at(b, i))
        x.append(v)
        if _s.channels == 1: x.append(v)
    if len(x) % 2 == 1: x.pop()
    return x
# A WAV file with any rate, number of channels (more than two: the first two) and kind of samples
def _from_file(file) -> list[i16]:
    b: bytes = []
    if isinstance(file, list): b = file
    elif hasattr(file, "read"): b = file.read()
    else:
        with open(str(file), "rb") as f: b = f.read_bytes(-1)
    try: c = _wave.parse(b)
    except (_wave.Error, EOFError) as e: raise error(f"this module reads only WAV files: {e}")
    if c.rate < 100 or c.rate > 1000000: raise error(f"a WAV file with {c.rate} frames per second cannot be played")
    each, n = c.width * c.channels, c.size // (c.width * c.channels)
    x: list[f32] = [f32(0)] * (2 * n)
    for i in range(n):
        for k in range(2):
            at = c.start + i * each + (k * c.width if c.channels > 1 else 0)
            x[2 * i + k] = f32(_sample(b, at, c.kind, c.width))
    if c.rate != _s.rate: x = _new_rate(x, c.rate, _s.rate)
    return [i16(_whole(float(v))) for v in x]
@inline
def _sample(b: bytes, i: int, kind: int, width: int) -> float:
    if kind == 3:
        v = float(bits.f32_at(b, i)) if width == 4 else bits.f64_at(b, i)
        return v * 32768.0 if v > -100.0 and v < 100.0 else 0.0
    if width == 2: return float(bits.i16_at(b, i))
    if width == 1: return (int(b[i]) - 128) * 256.0
    if width == 3: return ((int(b[i]) | int(b[i + 1]) << 8 | int(b[i + 2]) << 16) ^ 0x800000) / 256.0 - 32768.0
    return bits.i32_at(b, i) / 65536.0
# Another number of frames per second: every new frame is the sum of 32 or more old ones around it, weighted with a sine function that keeps all pitches
# that both rates can hold (a table for 512 places between two frames). At the ends it goes on with the other end, so that loops have no seam
def _new_rate(x: list[f32], old: int, new: int) -> list[f32]:
    ratio, n = old / new, len(x) // 2
    wide = max(ratio, 1.0)
    half = int(16 * wide) + 1
    table: list[f32] = []
    for p in range(513):
        for k in range(-half + 1, half + 1):
            d = (k - p / 512.0) / wide
            w = 0.0 if abs(d) >= 16.0 else 1.0 if d == 0.0 else _m.sin(3.141592653589793 * d) / (3.141592653589793 * d) * (0.5 + 0.5 * _m.cos(3.141592653589793 * d / 16.0))
            table.append(f32(w / wide))
    m = int(n / ratio)
    out: list[f32] = [f32(0)] * (2 * m)
    for side in range(2):
        one: list[f32] = [f32(0)] * m
        parallel for i in range(m):
            at = i * ratio
            k0 = int(at)
            t = int((at - k0) * 512.0 + 0.5) * 2 * half
            v = f32(0)
            for k in range(2 * half):
                v += x[2 * ((k0 - half + 1 + k) % n) + side] * table[t + k]
            one[i] = v
        for i in range(m): out[2 * i + side] = one[i]
    return out

# ---------------------------------------------------------------- channels

def set_num_channels(count: int):
    _need()
    if count < 0 or count > 256: raise ValueError("there can be 0 to 256 channels")
    for i in range(count, _s.count): Channel(i).stop()
    _s.count = count
def get_num_channels() -> int: return _s.count
# The first `count` channels are not chosen by play() any more
def set_reserved(count: int) -> int:
    _s.reserved = min(max(count, 0), _s.count)
    return _s.reserved
# A free one; with force, when there is none, the one that plays for the longest time
def find_channel(force: bool = False) -> Channel?:
    _need()
    oldest, best = -1, 0
    for i in range(_s.reserved, _s.count):
        k = _now(i)
        if k == 0: return Channel(i)
        if oldest < 0 or k < best: oldest, best = i, k
    return Channel(oldest) if force and oldest >= 0 else None
def get_busy() -> bool: return _s.rate != 0 and any([_now(i) != 0 for i in range(_s.count)])
def stop():
    for i in range(_s.count): Channel(i).stop()
def pause():
    for i in range(_s.count): Channel(i).pause()
def unpause():
    for i in range(_s.count): Channel(i).unpause()
def fadeout(time: int):
    for i in range(_s.count): Channel(i).fadeout(time)

# A volume between 0 and 1
def _level(v: float) -> float:
    if v != v: raise ValueError("a volume must be a number, not nan")
    return min(max(v, 0.0), 1.0)
def _pair(v) -> (float, float):
    if isinstance(v, (int, float, f32)): return (_level(float(v)), _level(float(v)))
    else: return (_level(float(v[0])), _level(float(v[1])))
# Milliseconds as frames
def _frames(ms: int) -> int: return min(ms, 1 << 40) * _s.rate // 1000
# Volumes for a source at (right, up, back): less with the distance, less in the ear on the other side
def _place(at: (float, float, float), reach: float) -> (float, float):
    x, y, z = at
    d = _m.sqrt(x * x + y * y + z * z)
    if d != d or reach != reach: raise ValueError("a place must have three numbers and a reach, not nan")
    if reach <= 0.0 or d >= reach: return (0.0, 0.0)
    near = 1.0 - d / reach
    side = 0.85 * x / max(d, 1.0)
    return (near * min(1.0, 1.0 - side), near * min(1.0, 1.0 + side))
def _gain(i: int):
    c = _s.ch[i]
    v = 1.0
    if (s := c.sound) is not None: v = s._volume
    _order(_x.GAIN, i, x=v * c.left * c.place_left, y=v * c.right * c.place_right)
# Follows what the mixing thread has done: a queued sound may have begun, others are over
def _update():
    for i in range(len(_s.ch)):
        c, now = _s.ch[i], _now(i)
        if c.waiting is not None and now == c.waiting_number: c.sound, c.number, c.waiting = c.waiting, now, None
        elif now == 0: c.sound = None

struct Channel:
    _id: int
    def __init__(self, id: int):
        _need()
        if id < 0 or id >= max(_s.count, len(_s.ch)): raise IndexError("invalid channel index")
        self._id = id
    @property
    def id(self) -> int: return self._id
    def play(self, sound: Sound, loops: int = 0, maxtime: int = 0, fade_ms: int = 0, pitch: float = 1.0):
        c = _s.ch[self._id]
        c.left, c.right, c.place_left, c.place_right = 1.0, 1.0, 1.0, 1.0
        self._start(sound, loops, maxtime, fade_ms, pitch)
    # The rule for all orders: a number that makes no sense raises here, in the line of the program that gives it, and before anything has changed. What arrives at the
    # mixing thread can be mixed; an exception there would end the sound of the whole program
    def _start(self, sound: Sound, loops: int, maxtime: int, fade_ms: int, pitch: float):
        i, c = self._id, _s.ch[self._id]
        v = sound._volume
        o = _x.Order(_x.PLAY, i, 0, _s.last + 1, loops, _frames(maxtime) if maxtime > 0 else -1, f32(v * c.left * c.place_left), f32(v * c.right * c.place_right), f32(_pitch(pitch)), f32(min(fade_ms, 1 << 40) * _s.rate / 1000.0))
        o.sound = _known(sound)
        _s.last += 1
        c.sound, c.number, c.waiting = sound, _s.last, None
        c.playing, c.began, c.paused = _s.last, time.perf_counter(), 0.0
        _send(o)
    def stop(self):
        _order(_x.STOP, self._id)
        _s.ch[self._id].playing = 0
    def pause(self):
        c = _s.ch[self._id]
        if c.paused == 0.0: c.paused = time.perf_counter()
        _order(_x.PAUSE, self._id, 1)
    def unpause(self):
        c = _s.ch[self._id]
        if c.paused != 0.0: c.began, c.paused = c.began + time.perf_counter() - c.paused, 0.0
        _order(_x.PAUSE, self._id, 0)
    def fadeout(self, time: int):
        if time <= 0: self.stop()
        else: _order(_x.FADE, self._id, _frames(time))
    # One number for both sides, or left and right; play() sets it back to 1
    def set_volume(self, left, right: float? = None):
        c = _s.ch[self._id]
        if right is None: c.left, c.right = _pair(left)
        else: c.left, c.right = _pair((float(left), right))
        _gain(self._id)
    def get_volume(self) -> float: return max(_s.ch[self._id].left, _s.ch[self._id].right)
    # Not in pygame: 2 is an octave higher and twice as fast (0.05 to 16)
    def set_pitch(self, pitch: float): _order(_x.PITCH, self._id, x=_pitch(pitch))
    # Not in pygame: where the source is, seen from the listener: (right, up, back)
    def set_place(self, at: (float, float, float), reach: float = 16.0):
        c = _s.ch[self._id]
        c.place_left, c.place_right = _place(at, reach)
        _gain(self._id)
    # As in pygame-ce: the angle in degrees, 0 in front, 90 to the right; distance 0 (near) to 255 (far)
    def set_source_location(self, angle: float, distance: float):
        if angle - angle != 0.0 or distance != distance: raise ValueError("the angle and the distance must be numbers")
        a, near, c = angle % 360.0, 1.0 - min(max(distance, 0.0), 255.0) / 255.0, _s.ch[self._id]
        l = 1.0 - a / 90.0 if a < 90.0 else (a - 90.0) / 90.0 if a < 180.0 else 1.0
        r = 1.0 if a < 180.0 else 1.0 - (a - 180.0) / 90.0 if a < 270.0 else (a - 270.0) / 90.0
        c.place_left, c.place_right = l * near, r * near
        _gain(self._id)
    def get_busy(self) -> bool: return _now(self._id) != 0
    def get_sound(self) -> Sound?:
        _update()
        return _s.ch[self._id].sound
    # Plays after the present sound, without a gap; at once when the channel is free
    def queue(self, sound: Sound):
        _update()
        i, c = self._id, _s.ch[self._id]
        if c.sound is None: self.play(sound)
        else:
            _s.last += 1
            c.waiting, c.waiting_number = sound, _s.last
            v = sound._volume
            _send(_x.Order(_x.QUEUE, i, _known(sound), _s.last, x=f32(v * c.left * c.place_left), y=f32(v * c.right * c.place_right), z=f32(1)))
    def get_queue(self) -> Sound?:
        _update()
        return _s.ch[self._id].waiting
    # The event type that is posted when a sound of this channel is over
    def set_endevent(self, type: int = NOEVENT):
        _s.ch[self._id].event = type
        if not _s.watching:
            _hear()                                 # what ended before does not count
            _s.watching = True
            _w.state.sources.append(_post_ends)
    def get_endevent(self) -> int: return _s.ch[self._id].event
def _pitch(p: float) -> float:
    if not (p >= 0.05 and p <= 16.0): raise ValueError("the pitch must be between 0.05 and 16")
    return p
def _post_ends():
    _hear()
    ended = _s.ended
    _s.ended = []
    for ch in ended:
        if ch < len(_s.ch) and _s.ch[ch].event != NOEVENT:
            e = _w.Event(_s.ch[ch].event)
            e.code = ch
            _w.post(e)

# ---------------------------------------------------------------- music

# One long piece at a time, on a channel of its own
class _Music:
    _sound: Sound? = None
    _loops: int = 0
    _volume: float = 1.0
    _paused: bool = False
    def _channel(self) -> Channel: return Channel(_x.MUSIC)
    # A WAV file, or its bytes
    def load(self, filename, namehint: str = ""):
        _need()
        self.stop()
        self._sound = Sound(filename)
    def unload(self):
        self.stop()
        self._sound = None
    # loops: how often it is repeated afterwards, -1 without end; start in seconds
    def play(self, loops: int = 0, start: float = 0.0, fade_ms: int = 0):
        s = self._sound
        if s is None: raise error("music not loaded")
        self._paused = False
        c = _s.ch[_x.MUSIC]
        c.left, c.right = self._volume, self._volume
        self._channel()._start(s, loops, 0, fade_ms, 1.0)
        if start > 0.0: self.set_pos(start)
    def rewind(self): self.set_pos(0.0)
    def stop(self):
        if _s.rate != 0: self._channel().stop()
    def pause(self):
        if self._channel().get_busy(): self._paused = True
        self._channel().pause()
    def unpause(self):
        self._paused = False
        self._channel().unpause()
    def fadeout(self, time: int): self._channel().fadeout(time)
    def set_volume(self, volume: float):
        self._volume = _level(volume)
        if _s.rate != 0: self._channel().set_volume(self._volume)
    def get_volume(self) -> float: return self._volume
    def get_busy(self) -> bool: return _s.rate != 0 and not self._paused and self._channel().get_busy()
    # In seconds from the beginning of the piece
    def set_pos(self, pos: float):
        if pos != pos: raise ValueError("the place must be a number of seconds, not nan")
        _order(_x.SEEK, _x.MUSIC, int(min(max(pos, 0.0), 1e9) * _s.rate))
    # Milliseconds since play(); -1 when nothing plays
    def get_pos(self) -> int:
        if _s.rate == 0 or not self._channel().get_busy(): return -1
        if (e := _s.engine) is not None: return e.voices[_x.MUSIC].played * 1000 // _s.rate
        c = _s.ch[_x.MUSIC]
        return int(((c.paused if c.paused != 0.0 else time.perf_counter()) - c.began) * 1000)
    def queue(self, filename, namehint: str = "", loops: int = 0):
        s = Sound(filename)
        if loops != 0: raise error("a queued piece is played once")
        self._sound = s
        self._channel().queue(s)
    def set_endevent(self, type: int = NOEVENT): self._channel().set_endevent(type)
    def get_endevent(self) -> int: return self._channel().get_endevent()
music = _Music()
