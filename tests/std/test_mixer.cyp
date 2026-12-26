import pygame.mixer as mixer
import pygame.event as event
import bits, math, wave, tempfile, os, time
from pygame.constants import USEREVENT, NOEVENT

def fails(f) -> str:
    try: f()
    except Exception as e: return repr(e)
    return "no exception"
def sine(freq: float, seconds: float, height: float = 0.5, rate: int = 44100) -> list[float]: return [height * math.sin(i * 2 * math.pi * freq / rate) for i in range(int(seconds * rate + 0.5))]
def left(b: bytes) -> list[int]: return [bits.i16_at(b, i) for i in range(0, len(b), 4)]
def right(b: bytes) -> list[int]: return [bits.i16_at(b, i) for i in range(2, len(b), 4)]
def loudest(x: list[int]) -> int: return max([abs(v) for v in x], default=0)
# The largest step from one number to the next: a click is a big one
def step(x: list[int]) -> int: return max([abs(x[i + 1] - x[i]) for i in range(len(x) - 1)], default=0)
def waves(x: list[int]) -> int: return len([i for i in range(len(x) - 1) if x[i] < 0 and x[i + 1] >= 0])
def fresh():
    mixer.quit()
    mixer.init(devicename="memory")

test "a sound as it is":
    assert fails(lambda: mixer.Sound(array=[0.0])) == "error('mixer not initialized')" and mixer.get_init() is None
    mixer.init(devicename="memory")
    assert mixer.get_init()! == (44100, -16, 2)
    s = mixer.Sound(array=sine(441, 0.1))
    assert abs(s.get_length() - 0.1) < 1e-9 and not mixer.get_busy()
    c = s.play()!
    assert c.get_busy() and mixer.get_busy() and c.get_sound() is s and s.get_num_channels() == 1
    b = mixer.render(0.2)
    n = len(s.get_raw())
    assert b[:n] == s.get_raw() and loudest(left(b[n:])) == 0 and not c.get_busy() and c.get_sound() is None and s.get_num_channels() == 0
    t = mixer.Sound(buffer=s.get_raw())
    assert t.get_raw() == s.get_raw()

test "volume, sides, places":
    fresh()
    s = mixer.Sound(array=sine(441, 0.1))
    c = mixer.Channel(3)
    c.play(s)
    c.set_volume(1.0, 0.25)
    b = mixer.render(0.1)
    assert abs(loudest(left(b)) - 16384) < 10 and abs(loudest(right(b[2000:])) - 4096) < 10 and c.get_volume() == 1.0
    s.set_volume(0.5)
    s.play(volume=(0.5, 0.0))
    b = mixer.render(0.1)
    assert abs(loudest(left(b)) - 4096) < 10 and loudest(right(b)) == 0 and s.get_volume() == 0.5
    s.set_volume(1)
    s.play(at=(5, 0, 0), reach=10)
    b = mixer.render(0.1)
    assert abs(loudest(right(b)) - 8192) < 10 and 1000 < loudest(left(b)) < 1500
    s.play(at=(0, 0, -20), reach=16)
    assert loudest(left(mixer.render(0.1))) == 0
    c.play(s)
    c.set_source_location(90, 0)
    b = mixer.render(0.1)[2000:]
    assert loudest(left(b)) < 5 and abs(loudest(right(b)) - 16384) < 10

test "repetitions, time limit, queue":
    fresh()
    s, t = mixer.Sound(array=sine(441, 0.1)), mixer.Sound(array=sine(882, 0.05))
    raw = s.get_raw()
    c = s.play(loops=2)!
    assert mixer.render(0.3) == raw * 3 and not c.get_busy()
    s.play(-1, maxtime=250)
    b = mixer.render(0.5)
    assert b[:len(raw) * 2] == raw * 2 and loudest(left(b[44700:])) == 0 and mixer.get_busy() == False
    c = s.play()!
    c.queue(t)
    assert c.get_queue() is t and c.get_sound() is s
    b = mixer.render(0.12)
    assert c.get_sound() is t and c.get_queue() is None and c.get_busy()
    b += mixer.render(0.1)
    assert b[:len(raw) + len(t.get_raw())] == raw + t.get_raw() and not c.get_busy()

test "pitch":
    fresh()
    s = mixer.Sound(array=sine(441, 0.5))
    s.play(pitch=2)
    x = left(mixer.render(0.5))
    assert abs(waves(x[:11025]) - 220) <= 1 and loudest(x[11100:]) == 0 and abs(loudest(x) - 16384) < 60
    # against the exact curve
    worst = max([abs(x[i] - 16384 * math.sin(i * 2 * math.pi * 882 / 44100)) for i in range(400, 10600)])
    assert worst < 30
    c = s.play(pitch=0.5)!
    x = left(mixer.render(0.4))
    c.set_pitch(1.5)
    y = left(mixer.render(0.1))
    assert abs(waves(x) - 88) <= 1 and abs(waves(y) - 66) <= 1 and step(x + y) < 2200 and "ValueError" in fails(lambda: c.set_pitch(0))

test "no clicks":
    fresh()
    s = mixer.Sound(array=sine(200, 3.0))
    usual = step(left(s.get_raw()))
    c = s.play()!
    x = left(mixer.render(0.1003))
    c.set_volume(0.2)
    x += left(mixer.render(0.0507))
    c.pause()
    x += left(mixer.render(0.05))
    assert loudest(x[-1000:]) == 0 and c.get_busy()
    c.unpause()
    x += left(mixer.render(0.0511))
    assert loudest(x[-1000:]) > 3000
    c.set_volume(1.0)
    x += left(mixer.render(0.0503))
    c.stop()
    assert not c.get_busy()
    c.play(s)
    x += left(mixer.render(0.0503))
    c.fadeout(40)
    x += left(mixer.render(0.1))
    assert loudest(x[-1000:]) == 0 and not c.get_busy() and step(x) < usual + 400
    s.play(fade_ms=100)
    x = left(mixer.render(0.2))
    assert loudest(x[:441]) < 2000 and 8000 < loudest(x[2200:2700]) < 10100 and abs(loudest(x[5000:]) - 16384) < 10

test "many voices":
    fresh()
    mixer.set_num_channels(64)
    tones = [mixer.Sound(array=sine(100.0 + 37 * k, 0.5, 0.9)) for k in range(64)]
    for t in tones: assert t.play() is not None
    assert tones[0].play() is None and mixer.find_channel() is None and mixer.find_channel(True)!.id == 0
    x = left(mixer.render(0.5))
    assert 28000 < loudest(x) < 32767 and not mixer.get_busy()
    assert mixer.set_reserved(2) == 2 and tones[5].play()!.id == 2
    mixer.set_num_channels(1)
    assert not mixer.get_busy() and mixer.get_num_channels() == 1 and "IndexError" in fails(lambda: mixer.Channel(300)) and "ValueError" in fails(lambda: mixer.set_num_channels(1000))

test "events at the end":
    fresh()
    s = mixer.Sound(array=sine(441, 0.05))
    c = mixer.Channel(4)
    c.set_endevent(USEREVENT + 1)
    c.play(s)
    c.queue(s)
    mixer.render(0.07)
    assert [e.type for e in event.get()] == [USEREVENT + 1] and c.get_endevent() == USEREVENT + 1
    mixer.render(0.07)
    e = event.get()
    assert len(e) == 1 and e[0].code == 4
    c.set_endevent()
    c.play(s)
    mixer.render(0.07)
    assert event.get() == [] and c.get_endevent() == NOEVENT

test "music and files":
    fresh()
    p = os.path.join(tempfile.gettempdir(), f"cypra_mixer_{os.getpid()}.wav")
    with wave.open(p, "wb") as w:
        w.setnchannels(1)
        w.setsampwidth(2)
        w.setframerate(22050)
        data: bytes = []
        for v in sine(1000, 1.0, 0.5, 22050): bits.append_i16(data, i16(int(v * 32767)))
        w.writeframes(data)
    m = mixer.music
    m.load(p)
    m.play(-1)
    assert m.get_busy() and not mixer.get_busy()
    x = left(mixer.render(0.5))
    # the new rate: against the exact curve
    worst = max([abs(x[i] - 16383.5 * math.sin(i * 2 * math.pi * 1000 / 44100)) for i in range(100, 20000)])
    assert worst < 12 and m.get_pos() == 500
    m.pause()
    assert not m.get_busy() and loudest(left(mixer.render(0.1))[200:]) == 0
    m.unpause()
    m.set_pos(0.25)
    m.set_volume(0.5)
    mixer.render(0.01)
    assert abs(loudest(left(mixer.render(2.0))) - 8192) < 20 and m.get_busy() and m.get_volume() == 0.5
    m.fadeout(100)
    mixer.render(0.2)
    assert not m.get_busy() and m.get_pos() == -1
    m.play(start=0.9)
    mixer.render(0.2)
    assert not m.get_busy()
    # 8, 24 and 32 bits, floats, 6 channels
    for width, kind in [(1, 1), (3, 1), (4, 1), (4, 3)]:
        with open(p, "rb") as f: b = f.read_bytes(44)
        b[20], b[22], b[32], b[34], b[40], b[41], b[42] = u8(kind), u8(6), u8(6 * width), u8(8 * width), u8(6 * width * 4), u8(0), u8(0)
        for i in range(4):
            for k in range(6):
                v = -0.5 if k == 0 else 0.25 if k == 1 else 0.9
                if kind == 3: bits.append_f32(b, f32(v))
                elif width == 1: b.append(u8(int(v * 128) + 128))
                elif width == 3: b.extend([u8(0), u8(int(v * 32768) & 255), u8(int(v * 32768) >> 8 & 255)])
                else: bits.append_i32(b, i32(int(v * 2147483648)))
        b[24], b[25] = u8(0x44), u8(0xAC)
        raw = mixer.Sound(b).get_raw()
        assert len(raw) == 16 and bits.i16_at(raw, 0) == -16384 and bits.i16_at(raw, 2) == 8192
    os.remove(p)
    assert "only WAV" in fails(lambda: mixer.Sound(b"OggS00000000")) and "FileNotFoundError" in fails(lambda: mixer.Sound("nothing.wav")) and "TypeError" in fails(lambda: mixer.Sound())
    m.unload()
    assert "music not loaded" in fails(lambda: m.play())

test "formats and memory":
    mixer.quit()
    mixer.init(22050, 8, 1, 512, "memory")
    s = mixer.Sound(buffer=[u8(128 + i % 50) for i in range(1000)])
    assert mixer.get_init()! == (22050, 8, 1) and s.get_raw() == [u8(128 + i % 50) for i in range(1000)] and abs(s.get_length() - 1000 / 22050) < 1e-9
    fresh()
    # sounds that nobody holds any more are released, but not while they play
    mixer.set_num_channels(200)
    silence = [0.25] * 441000
    for i in range(150):
        mixer.Sound(array=silence).play(maxtime=50)
        if i % 10 == 0: assert loudest(left(mixer.render(0.01))) > 0
    mixer.render(0.2)
    assert not mixer.get_busy()
    for i in range(300): mixer.Sound(array=silence)
    assert mixer.held() < 50
    mixer.quit()
    mixer.quit()
    assert "ValueError" in fails(lambda: mixer.init(1)) and "unknown device" in fails(lambda: mixer.init(devicename="x"))

test "nothing to play, and too often":
    fresh()
    s, none = mixer.Sound(array=sine(441, 0.1)), mixer.Sound(buffer=b"")
    c = mixer.Channel(1)
    for loops in [0, 5, -1, -9, 1 << 62]:
        c.play(none, loops)
        assert loudest(left(mixer.render(0.01))) == 0 and none.get_length() == 0.0
        c.play(s, loops)
        c.queue(none)
        assert loudest(left(mixer.render(0.15))) > 16000 and c.get_busy() == (loops != 0)
        c.stop()
        mixer.render(0.01)                      # (a stopped sound fades out for 3 ms)
    assert mixer.render(0.0) == b"" and mixer.render(-1.0) == b""
    for pitch in [0.05, 0.1, 0.124, 16.0]:      # without end and very deep
        c.play(s, -1, pitch=pitch)
        assert loudest(left(mixer.render(0.4))) > 16000 and c.get_busy()

test "the thread":
    # without a device, in real time
    mixer.quit()
    mixer.init(devicename="off")
    s = mixer.Sound(array=sine(441, 0.1))
    c = s.play()!
    assert c.get_busy()
    t = time.perf_counter()
    while c.get_busy() and time.perf_counter() - t < 5.0: mixer.cym_nap(1)
    assert 0.07 < time.perf_counter() - t < 1.0
    s.play(-1)
    mixer.quit()
    assert mixer.get_init() is None
