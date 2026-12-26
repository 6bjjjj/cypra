# synth: sounds made by calculation: tones, noise, envelopes, filters, echoes. For games, alarms and experiments; no recordings needed.
#
#     import synth, pygame
#     x = synth.lowpass(synth.noise(0.4, seed=1), 3000, to=300)       # hiss that becomes dull
#     x = synth.fade(x, attack=0.005, half=0.06)                      # quick start, half as loud every 0.06 s
#     x = synth.mix(x, synth.sine(150, 0.3, to=60))                   # with a falling tone below
#     synth.save("thud.wav", x)
#     pygame.mixer.Sound(array=synth.normalize(x)).play()
#
# A sound is a list[f32] with 44100 numbers per second (RATE), usually between -1 and 1: louder ones are cut when they are saved or played, so end with normalize().
# Times are seconds, frequencies are in Hz. No function changes its arguments. Equal seeds give equal noise.

import _wave, bits
import _libm as _m

RATE = 44100
type Samples = list[f32]

def _count(seconds: float) -> int:
    if seconds < 0.0 or seconds > 3600.0: raise ValueError("the length must be between 0 and 3600 seconds")
    return int(seconds * RATE + 0.5)
def silence(seconds: float) -> Samples: return [f32(0)] * _count(seconds)

# ---------------------------------------------------------------- tones and noise

# A wave of the shape "sine", "triangle", "square" or "saw". With `to` the frequency glides there; vibrato = (times per second, share of the frequency)
def tone(shape: str, freq: float, seconds: float, to: float? = None, vibrato: (float, float) = (0.0, 0.0), volume: float = 1.0) -> Samples:
    if shape not in ["sine", "triangle", "square", "saw"]: raise ValueError(f"unknown shape {shape!r}: sine, triangle, square or saw")
    n, end = _count(seconds), to ?? freq
    if freq <= 0.0 or end <= 0.0: raise ValueError("a frequency must be above 0")
    out: Samples = [f32(0)] * n
    p = 0.0                                 # the place inside of the wave, 0 to 1
    glide = _m.pow(end / freq, 1.0 / max(n, 1))
    f = freq
    kind = ["sine", "triangle", "square", "saw"].index(shape)
    places, ways = [0.0] * 256, [0.0] * 256 # 256 numbers at a time: first where they are in the wave and how far it goes each time, then the shape
    for start in range(0, n, 256):
        m = min(256, n - start)
        for i in range(m):
            d = f / RATE
            if vibrato[1] != 0.0: d *= 1.0 + vibrato[1] * _m.sin((start + i) * 6.283185307179586 * vibrato[0] / RATE)
            places[i], ways[i] = p, d
            p += d
            if p >= 1.0: p -= _m.floor(p)
            f *= glide
        if kind == 0:
            for i in range(m): out[start + i] = f32(_wave_of(places[i]) * volume)
        elif kind == 1:
            for i in range(m): out[start + i] = f32((1.0 - 4.0 * abs((places[i] + 0.25) % 1.0 - 0.5)) * volume)
        elif kind == 3:
            for i in range(m): out[start + i] = f32((2.0 * places[i] - 1.0 - _corner(places[i], ways[i])) * volume)
        else:
            for i in range(m): out[start + i] = f32(((1.0 if places[i] < 0.5 else -1.0) + _corner(places[i], ways[i]) - _corner((places[i] + 0.5) % 1.0, ways[i])) * volume)
    return out
# sin(p * 6.283185307179586) for 0 <= p < 1, without a call: the quarter that p is in, and a series for the rest of at most an eighth. A quarter turn is taken away in
# two parts, the first with zeros at its end, so that the rest is exact also where the sine goes through 0
@inline
def _wave_of(p: float) -> float:
    q = int(p * 4.0 + 0.5)
    x = p * 6.283185307179586 - q * 1.57079632673412561417 - q * 6.07710050650619224932e-11
    y = x * x
    s = x + x * y * (-1.66666666666666307295e-1 + y * (8.33333333332211858878e-3 + y * (-1.98412698295895385996e-4 + y * (2.75573136213857245213e-6 + y * (-2.50507477628578072866e-8 + y * 1.58962301576546568060e-10)))))
    c = 1.0 - y * 0.5 + y * y * (4.16666666666665929218e-2 + y * (-1.38888888888730564116e-3 + y * (2.48015872888517179954e-5 + y * (-2.75573141792967388112e-7 + y * (2.08757008419747316778e-9 - y * 1.13585365213876817300e-11)))))
    v = c if q & 1 else s
    return -v if q & 2 else v
# Rounds the jump of a saw or square over two numbers: without it high tones have false ones beside them
def _corner(p: float, d: float) -> float:
    if p < d:
        t = p / d
        return t + t - t * t - 1.0
    if p > 1.0 - d:
        t = (p - 1.0) / d
        return t * t + t + t + 1.0
    return 0.0
def sine(freq: float, seconds: float, to: float? = None, volume: float = 1.0) -> Samples: return tone("sine", freq, seconds, to, (0.0, 0.0), volume)
# All frequencies at once. color: "white" (equally loud), "pink" (softer towards high ones, like rain), "brown" (much softer, like a distant storm); both go a little over 1
def noise(seconds: float, seed: int = 1, color: str = "white", volume: float = 1.0) -> Samples:
    if color not in ["white", "pink", "brown"]: raise ValueError(f"unknown colour {color!r}: white, pink or brown")
    out: Samples = [f32(0)] * _count(seconds)
    x = u32(seed & 0xFFFFFFFF) *% 0x9E3779B1 | 1
    a, b, c, k = f32(0), f32(0), f32(0), f32(volume)
    for i in range(len(out)):
        x ^= x << 13                        # Marsaglia's xorshift
        x ^= x >> 17
        x ^= x << 5
        w = f32(int(x) - 0x80000000) / f32(2147483648.0)
        if color == "pink":                 # three filters whose sum falls by 3 dB per octave (Paul Kellet)
            a = 0.99765 * a + w * 0.0990460
            b = 0.96300 * b + w * 0.2965164
            c = 0.57000 * c + w * 1.0526913
            w = (a + b + c + w * 0.1848) * 0.2
        elif color == "brown":
            a = 0.995 * a + w * 0.1
            w = a
        out[i] = w * k
    return out

# ---------------------------------------------------------------- loudness over time

# From 0 to full within `attack`, then half as loud after every `half` seconds; the last 5 ms go to 0, so that nothing clicks
def fade(x: Samples, attack: float = 0.002, half: float = 0.1) -> Samples:
    out, a, k, g = x[:], _count(attack), f32(_m.pow(0.5, 1.0 / max(half * RATE, 1.0))), f32(1)
    for i in range(len(out)):
        if i < a: out[i] *= f32(i) / f32(a)
        else:
            out[i] *= g
            g *= k
    _soft_end(out, 220)
    return out
# The four parts of a note: up within `attack`, down to the level `sustain` within `decay`, hold, and to 0 in the last `release` seconds
def envelope(x: Samples, attack: float = 0.01, decay: float = 0.1, sustain: float = 0.7, release: float = 0.1) -> Samples:
    n, a, d, r = len(x), _count(attack), _count(decay), _count(release)
    out = x[:]
    for i in range(n):
        g = i / a if i < a else 1.0 - (1.0 - sustain) * (i - a) / d if i < a + d else sustain
        if i >= n - r: g *= (n - i) / r
        out[i] *= f32(g)
    return out
def _soft_end(x: Samples, n: int):
    m = min(n, len(x))
    for i in range(m): x[len(x) - 1 - i] *= f32(i) / f32(m)
# Louder and softer, `rate` times per second, down to 1 - depth
def tremolo(x: Samples, rate: float, depth: float = 0.5) -> Samples: return [v * f32(1.0 - depth * (0.5 - 0.5 * _m.cos(i * 6.283185307179586 * rate / RATE))) for i, v in enumerate(x)]
def gain(x: Samples, volume: float) -> Samples:
    out, k = [f32(0)] * len(x), f32(volume)
    for i in range(len(x)): out[i] = x[i] * k
    return out
# So loud that the loudest number is `peak`
def normalize(x: Samples, peak: float = 0.9) -> Samples:
    a = b = c = d = f32(0)                  # four at a time: each has to wait only for the fourth one before it
    whole = len(x) // 4 * 4
    for i in range(0, whole, 4): a, b, c, d = max(a, abs(x[i])), max(b, abs(x[i + 1])), max(c, abs(x[i + 2])), max(d, abs(x[i + 3]))
    for i in range(whole, len(x)): a = max(a, abs(x[i]))
    most = max(a, b, c, d)
    return x[:] if most == 0 else gain(x, peak / float(most))
# Rounder and louder, like an amplifier at its limit: `drive` 1 changes little, 10 much
def distort(x: Samples, drive: float = 3.0) -> Samples: return [f32(_m.exp(float(v) * drive) - _m.exp(-float(v) * drive)) / f32(_m.exp(float(v) * drive) + _m.exp(-float(v) * drive)) for v in x]

# ---------------------------------------------------------------- filters
# `q` is how sharp they are: 0.7 smooth, 10 rings like a bell. With `to` the frequency glides there

def lowpass(x: Samples, freq: float, q: float = 0.707, to: float? = None) -> Samples: return _filter(x, 0, freq, to ?? freq, q)
def highpass(x: Samples, freq: float, q: float = 0.707, to: float? = None) -> Samples: return _filter(x, 1, freq, to ?? freq, q)
def bandpass(x: Samples, freq: float, q: float = 2.0, to: float? = None) -> Samples: return _filter(x, 2, freq, to ?? freq, q)
# Two poles and two zeros (Robert Bristow-Johnson's formulas), computed anew every 32 numbers while the frequency glides
def _filter(x: Samples, kind: int, start: float, end: float, q: float) -> Samples:
    if start <= 0.0 or end <= 0.0 or q <= 0.0: raise ValueError("the frequency and q of a filter must be above 0")
    out: Samples = [f32(0)] * len(x)
    b0, b1, b2, a1, a2 = 0.0, 0.0, 0.0, 0.0, 0.0
    x1, x2, y1, y2 = 0.0, 0.0, 0.0, 0.0
    for i in range(len(x)):
        if i & 31 == 0 and (i == 0 or start != end):
            f = min(start * _m.pow(end / start, i / len(x)), RATE * 0.49)
            w = 6.283185307179586 * f / RATE
            c, s = _m.cos(w), _m.sin(w) / (2.0 * q)
            if kind == 0: b0, b1, b2 = (1.0 - c) / 2.0, 1.0 - c, (1.0 - c) / 2.0
            elif kind == 1: b0, b1, b2 = (1.0 + c) / 2.0, -1.0 - c, (1.0 + c) / 2.0
            else: b0, b1, b2 = s, 0.0, -s
            b0, b1, b2, a1, a2 = b0 / (1.0 + s), b1 / (1.0 + s), b2 / (1.0 + s), -2.0 * c / (1.0 + s), (1.0 - s) / (1.0 + s)
        v = float(x[i])
        y = b0 * v + b1 * x1 + b2 * x2 - a1 * y1 - a2 * y2
        x2, x1, y2, y1 = x1, v, y1, y
        out[i] = f32(y)
    return out

# ---------------------------------------------------------------- putting together

# All at the same time; the length is the one of the longest
def mix(*sounds: Samples) -> Samples:
    out: Samples = [f32(0)] * max([len(s) for s in sounds], default=0)
    for start in range(0, len(out), 4096):  # (a piece that stays in the fast memory of the processor for all sounds)
        for s in sounds:
            for i in range(start, min(start + 4096, len(s))): out[i] += s[i]
    return out
# `y` on top of `x`, beginning `seconds` after the start; the result is longer when y ends later. wrap: what runs over the end goes on at the beginning, for loops
def add(x: Samples, y: Samples, seconds: float, volume: float = 1.0, wrap: bool = False) -> Samples:
    at, k = _count(seconds), f32(volume)
    out = x[:]
    if not wrap:
        while len(out) < at + len(y): out.append(0)
    if len(out) == 0: return out
    for i in range(len(y)): out[(at + i) % len(out)] += y[i] * k
    return out
def join(*sounds: Samples) -> Samples:
    out: Samples = []
    for s in sounds: out.extend(s)
    return out
# Without a seam when it is repeated: the last `seconds` are blended into the beginning and cut off
def loop(x: Samples, seconds: float = 0.5) -> Samples:
    n = min(_count(seconds), len(x) // 2)
    out = x[:len(x) - n]
    for i in range(n):
        # the sum of the squares stays 1: noise keeps its loudness
        w = 1.5707963267948966 * i / n
        out[i] = x[i] * f32(_m.sin(w)) + x[len(x) - n + i] * f32(_m.cos(w))
    return out
# Another pitch and length together: 2 is an octave higher and half as long
def speed(x: Samples, factor: float) -> Samples:
    if factor <= 0.0: raise ValueError("the factor must be above 0")
    out: Samples = [f32(0)] * int(len(x) / factor)
    for i in range(len(out)):
        p = i * factor
        k = int(p)
        f = f32(p - k)
        out[i] = x[k] + ((x[k + 1] if k + 1 < len(x) else f32(0)) - x[k]) * f
    return out
# Repetitions, each `feedback` times as loud as the one before
def echo(x: Samples, delay: float, feedback: float = 0.4, times: int = 4) -> Samples:
    out = x
    for k in range(1, times + 1): out = add(out, x, delay * k, _m.pow(feedback, float(k)))
    return out
# The sound of a hall or cave: four combs and two all-pass filters (Manfred Schroeder). seconds: until the hall is 1000 times softer
def reverb(x: Samples, seconds: float = 1.2, amount: float = 0.3) -> Samples:
    dry: Samples = [f32(0)] * (len(x) + _count(seconds))
    for i in range(len(x)): dry[i] = x[i]
    wet: Samples = [f32(0)] * len(dry)
    # a delay of d numbers: d of them at a time do not depend on one another
    for d in [1557, 1617, 1491, 1422]:
        line: Samples = [f32(0)] * d
        g = f32(_m.pow(0.001, d / (max(seconds, 0.01) * RATE)))
        for start in range(0, len(dry), d):
            for i in range(min(d, len(dry) - start)):
                v = line[i]
                wet[start + i] += v * 0.25
                line[i] = dry[start + i] + v * g
    for d in [225, 556]:
        line: Samples = [f32(0)] * d
        for start in range(0, len(wet), d):
            for i in range(min(d, len(wet) - start)):
                v, w = line[i], wet[start + i]
                line[i] = w + v * 0.5
                wet[start + i] = v - w * 0.5
    k = f32(amount)
    for i in range(len(dry)): dry[i] += wet[i] * k
    return dry

# ---------------------------------------------------------------- files

# As a WAV file with 16 bits; right: a second channel
def to_wav(x: Samples, right: Samples? = None) -> bytes:
    if right is not None and len(right) != len(x): raise ValueError("both channels need the same length")
    data = [u8(0)] * ((2 if right is None else 4) * len(x))
    if right is None: _shorts(x, data, 0, 2)
    else:
        _shorts(x, data, 0, 4)
        _shorts(right, data, 2, 4)
    return _wave.to_file(data, 1 if right is None else 2, 2, RATE)
# As i16 into data[at], data[at + step] ...
@inline
def _shorts(x: Samples, data: bytes, at: int, step: int):
    for i in range(len(x)):
        v = min(max(float(x[i]) * 32767.0 + 0.5, -32768.0), 32767.0) + 32768.0      # not below 0, so that i32() rounds down
        k = i32(v) - 32768
        data[at + i * step], data[at + i * step + 1] = u8(k & 255), u8(k >> 8 & 255)
def save(path: str, x: Samples, right: Samples? = None):
    b = to_wav(x, right)
    with open(path, "wb") as f: f.write_bytes(b)
