import synth, math, wave

def fails(f) -> str:
    try: f()
    except Exception as e: return repr(e)
    return "no exception"
def loudness(x: list[f32]) -> float: return math.sqrt(sum([float(v) * float(v) for v in x]) / max(len(x), 1))
def peak(x: list[f32]) -> float: return max([abs(float(v)) for v in x], default=0.0)
def waves(x: list[f32]) -> int: return len([i for i in range(len(x) - 1) if x[i] < 0 and x[i + 1] >= 0])

test "tones":
    x = synth.sine(441, 1.0)
    assert len(x) == 44100 and max([abs(float(x[i]) - math.sin(i * 2 * math.pi / 100)) for i in range(44100)]) < 1e-5
    for shape, level in [("sine", 0.7071), ("triangle", 0.5774), ("saw", 0.577), ("square", 0.99)]:
        y = synth.tone(shape, 300, 0.5)
        assert abs(waves(y) - 150) <= 1 and abs(loudness(y) - level) < 0.02 and peak(y) < 1.1 and abs(sum([float(v) for v in y]) / len(y)) < 0.01
    y = synth.sine(200, 1.0, to=800)
    assert abs(waves(y[:4410]) - 21) <= 2 and abs(waves(y[-4410:]) - 74) <= 3
    assert "ValueError" in fails(lambda: synth.tone("round", 1, 1)) and "ValueError" in fails(lambda: synth.sine(0, 1)) and "ValueError" in fails(lambda: synth.silence(-1))

test "noise and filters":
    for color in ["white", "pink", "brown"]:
        x = synth.noise(1.0, 3, color)
        assert x == synth.noise(1.0, 3, color) != synth.noise(1.0, 4, color) and 0.05 < loudness(x) < 0.7 and abs(sum([float(v) for v in x]) / len(x)) < 0.25
    low, high = synth.sine(200, 0.5), synth.sine(5000, 0.5)
    assert loudness(synth.lowpass(low, 1000)) > 0.68 and loudness(synth.lowpass(high, 1000)) < 0.04 and loudness(synth.highpass(low, 1000)) < 0.04 and loudness(synth.highpass(high, 1000)) > 0.65
    assert loudness(synth.bandpass(low, 200, 5)) > 0.65 and loudness(synth.bandpass(high, 200, 5)) < 0.02 and peak(synth.lowpass(synth.noise(0.5), 100, to=15000)) < 2.0
    assert "ValueError" in fails(lambda: synth.lowpass(low, 0))

test "loudness over time":
    one = [f32(1)] * 44100
    x = synth.fade(one, 0.1, 0.1)
    assert x[0] == 0 and abs(float(x[2205]) - 0.5) < 0.01 and abs(float(x[4410]) - 1) < 0.01 and abs(float(x[8820]) - 0.5) < 0.01 and x[44099] == 0
    y = synth.envelope(one, 0.1, 0.2, 0.5, 0.3)
    assert abs(float(y[2205]) - 0.5) < 0.01 and abs(float(y[20000]) - 0.5) < 1e-6 and abs(float(y[44100 - 6615]) - 0.25) < 0.01 and one[0] == 1
    assert abs(peak(synth.normalize(synth.gain(one, 0.2), 0.7)) - 0.7) < 1e-6 and synth.normalize(synth.silence(0.1)) == synth.silence(0.1) and peak(synth.distort(synth.gain(one, 5), 3)) <= 1.0
    z = synth.tremolo(one, 2, 0.5)
    assert abs(float(z[0]) - 1) < 1e-6 and abs(float(z[11025]) - 0.5) < 1e-3

test "putting together":
    a, b = [f32(1), f32(2), f32(3)], [f32(10)]
    assert synth.mix(a, b) == [11, 2, 3] and synth.mix() == [] and synth.join(a, b) == [1, 2, 3, 10] and synth.add(a, b, 2 / 44100) == [1, 2, 13] and synth.add(a, b, 4 / 44100) == [1, 2, 3, 0, 10]
    assert synth.add(a, [f32(1), f32(1)], 2 / 44100, 1.0, wrap=True) == [2, 2, 4] and synth.speed(a, 0.5) == [1, 1.5, 2, 2.5, 3, 1.5] and a == [1, 2, 3]
    n = synth.loop(synth.noise(1.5, 7), 0.5)
    assert len(n) == 44100 and abs(loudness(n[:20000]) - loudness(n[24000:])) < 0.03
    e = synth.echo(b, 0.001, 0.5, 2)
    assert len(e) == 89 and e[44] == 5 and e[88] == 2.5
    r = synth.reverb(b, 0.5)
    assert len(r) == 22051 and loudness(r[2000:8000]) > loudness(r[14000:20000]) > 0

test "files":
    w = wave.open(synth.to_wav([f32(0.5), f32(-2)]))
    assert w.getnchannels() == 1 and w.getframerate() == 44100 and w.readframes(2) == b"\x00\x40\x00\x80"
    assert wave.open(synth.to_wav([f32(1)], [f32(0)])).readframes(1) == b"\xff\x7f\x00\x00" and "ValueError" in fails(lambda: synth.to_wav([f32(1)], []))
