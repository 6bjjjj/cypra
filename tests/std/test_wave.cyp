import wave, tempfile, os, bits, random

def fails(f) -> str:
    try: f()
    except Exception as e: return repr(e)
    return "no exception"

test "writing and reading":
    p = os.path.join(tempfile.gettempdir(), f"cypra_wave_{os.getpid()}.wav")
    for channels, width, n in [(1, 1, 7), (2, 2, 100), (1, 3, 5), (6, 4, 11), (1, 2, 0)]:
        data = [u8(i * 7 & 255) for i in range(channels * width * n)]
        with wave.open(p, "wb") as w:
            w.setnchannels(channels)
            w.setsampwidth(width)
            w.setframerate(22050)
            w.writeframes(data[:channels * width])
            w.writeframesraw(data[channels * width:])
            assert w.tell() == n
        with wave.open(p) as r:
            assert (r.getnchannels(), r.getsampwidth(), r.getframerate(), r.getnframes(), r.getcomptype()) == (channels, width, 22050, n, "NONE")
            assert r.readframes(3) + r.readframes(1000) == data and r.readframes(1) == [] and r.tell() == n
            if n > 3:
                r.setpos(2)
                assert r.readframes(1) == data[2 * channels * width:3 * channels * width]
                r.rewind()
                assert r.readframes(-1) == data
    # the bytes that Python writes for one sample of 16 bits, 8000 per second
    with wave.open(p, "wb") as w:
        w.setparams((1, 2, 8000, 0, "NONE", "not compressed"))
        w.writeframes(b"\x01\x02")
    with open(p, "rb") as f: b = f.read_bytes(-1)
    assert b == b"RIFF\x26\x00\x00\x00WAVEfmt \x10\x00\x00\x00\x01\x00\x01\x00\x40\x1f\x00\x00\x80\x3e\x00\x00\x02\x00\x10\x00data\x02\x00\x00\x00\x01\x02"
    r = wave.open(b)
    assert repr(r.getparams()) == "_wave_params(nchannels=1, sampwidth=2, framerate=8000, nframes=1, comptype='NONE', compname='not compressed')"
    os.remove(p)

test "other chunks and damage":
    good = b"RIFF\x00\x00\x00\x00WAVELIST\x03\x00\x00\x00abc\x00fmt \x10\x00\x00\x00\x01\x00\x01\x00\x40\x1f\x00\x00\x80\x3e\x00\x00\x02\x00\x10\x00data\xff\x00\x00\x00\x01\x02\x03\x04\x05"
    r = wave.open(good)
    assert r.getnframes() == 2 and r.readframes(5) == b"\x01\x02\x03\x04"
    assert fails(lambda: wave.open(b"RIFX00000000")) == "Error('file does not start with RIFF id')" and fails(lambda: wave.open(b"RIFF0000WAVX")) == "Error('not a WAVE file')"
    assert "chunk missing" in fails(lambda: wave.open(b"RIFF0000WAVE")) and "EOFError" in fails(lambda: wave.open(b"RI")) and "FileNotFoundError" in fails(lambda: wave.open("no such file.wav"))
    assert "open for reading" in fails(lambda: r.writeframes(b"ab")) and "position not in range" in fails(lambda: r.setpos(3))
    x = random.Random(1)
    for i in range(3000):
        b = good[:]
        for _ in range(1 + i % 4): b[x.randrange(len(b))] = u8(x.randrange(256))
        try: wave.open(b[:x.randrange(len(b))]).readframes(100)
        except (wave.Error, EOFError): pass
