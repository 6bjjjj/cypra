# The module wave. Its function open() would hide the built-in one here, so it has another name and wave.cyp gives it the right one.

import bits

class Error(Exception): pass

# nchannels, sampwidth (bytes per sample), framerate, nframes, comptype, compname, as a tuple with names
struct Params:
    nchannels: int
    sampwidth: int
    framerate: int
    nframes: int
    comptype: str = "NONE"
    compname: str = "not compressed"
    def __len__(self) -> int: return 6
    def __iter__(self):
        for x in [str(self.nchannels), str(self.sampwidth), str(self.framerate), str(self.nframes), self.comptype, self.compname]: yield x
    def __repr__(self) -> str:
        return f"_wave_params(nchannels={self.nchannels}, sampwidth={self.sampwidth}, framerate={self.framerate}, nframes={self.nframes}, comptype={self.comptype!r}, compname={self.compname!r})"

# What is in a WAV file: kind 1 for integers, 3 for floats; where the samples begin and how many bytes they have
struct Content:
    kind: int
    channels: int
    width: int
    rate: int
    start: int
    size: int
def _name(b: bytes, i: int) -> str: return "".join([chr(int(c)) for c in b[i:i + 4]])
def parse(b: bytes) -> Content:
    if len(b) < 12: raise EOFError("the file is too short for a WAV file")
    if _name(b, 0) != "RIFF": raise Error("file does not start with RIFF id")
    if _name(b, 8) != "WAVE": raise Error("not a WAVE file")
    c = Content(0, 0, 0, 0, 0, 0)
    at = 12
    while at + 8 <= len(b):
        name, size = _name(b, at), int(bits.u32_at(b, at + 4))
        at += 8
        if name == "fmt ":
            if size < 16 or at + 16 > len(b): raise EOFError("the fmt chunk is too short")
            c.kind, c.channels, c.rate = int(bits.u16_at(b, at)), int(bits.u16_at(b, at + 2)), int(bits.u32_at(b, at + 4))
            depth = int(bits.u16_at(b, at + 14))
            if c.kind == 0xFFFE:            # the extensible form names the kind further back
                if size < 40 or at + 26 > len(b): raise EOFError("the fmt chunk is too short")
                c.kind = int(bits.u16_at(b, at + 24))
            if c.kind != 1 and c.kind != 3: raise Error(f"unknown format: {c.kind}")
            if c.channels == 0: raise Error("bad # of channels")
            c.width = (depth + 7) // 8
            if c.width == 0 or c.width > 4 and c.kind == 1 or c.kind == 3 and c.width not in [4, 8]: raise Error("bad sample width")
        elif name == "data":
            if c.channels == 0: raise Error("data chunk before fmt chunk")
            frame = c.channels * c.width
            c.start, c.size = at, min(size, len(b) - at) // frame * frame
            return c
        at += size + size % 2
    raise Error("fmt chunk and/or data chunk missing")

# The one class for both directions: open(path, "rb") reads, open(path, "wb") writes
class Wave:
    def __init__(self, data: bytes, path: str, reading: bool):
        self._path = path
        self._reading = reading
        self._data = data           # the file when reading, the samples when writing
        self._at = 0                # in frames
        self._open = True
        self._p = Params(0, 0, 0, 0)
        self._start = 0
        if reading:
            c = parse(data)
            if c.kind != 1: raise Error(f"unknown format: {c.kind}")
            self._start = c.start
            self._p = Params(c.channels, c.width, c.rate, c.size // (c.channels * c.width))
    def _check(self, reading: bool):
        if reading != self._reading: raise Error("this file is open for writing" if reading else "this file is open for reading")
        if not self._open: raise ValueError("I/O operation on closed file.")

    def getnchannels(self) -> int:
        if self._p.nchannels == 0: raise Error("number of channels not set")
        return self._p.nchannels
    def getsampwidth(self) -> int:
        if self._p.sampwidth == 0: raise Error("sample width not set")
        return self._p.sampwidth
    def getframerate(self) -> int:
        if self._p.framerate == 0: raise Error("frame rate not set")
        return self._p.framerate
    def getnframes(self) -> int: return self._p.nframes if self._reading else self._at
    def getcomptype(self) -> str: return "NONE"
    def getcompname(self) -> str: return "not compressed"
    def getparams(self) -> Params: return Params(self.getnchannels(), self.getsampwidth(), self.getframerate(), self.getnframes())
    def tell(self) -> int: return self._at

    # ---- reading
    # The next frames as bytes: samples of 8 bits are unsigned, longer ones signed, the lowest byte first
    def readframes(self, nframes: int) -> bytes:
        self._check(True)
        size = self._p.nchannels * self._p.sampwidth
        n = min(nframes if nframes >= 0 else self._p.nframes, self._p.nframes - self._at)
        a = self._start + self._at * size
        self._at += n
        return self._data[a:a + n * size]
    def rewind(self): self.setpos(0)
    def setpos(self, pos: int):
        self._check(True)
        if pos < 0 or pos > self._p.nframes: raise Error("position not in range")
        self._at = pos

    # ---- writing
    def _before(self):
        self._check(False)
        if self._data: raise Error("cannot change parameters after starting to write")
    def setnchannels(self, nchannels: int):
        self._before()
        if nchannels < 1 or nchannels > 65535: raise Error("bad # of channels")
        self._p.nchannels = nchannels
    def setsampwidth(self, sampwidth: int):
        self._before()
        if sampwidth < 1 or sampwidth > 4: raise Error("bad sample width")
        self._p.sampwidth = sampwidth
    def setframerate(self, framerate: float):
        self._before()
        if framerate <= 0: raise Error("bad frame rate")
        self._p.framerate = int(round(framerate))
    def setnframes(self, nframes: int): self._before()          # (counted anyway)
    def setcomptype(self, comptype: str, compname: str = "not compressed"):
        self._before()
        if comptype != "NONE": raise Error("unsupported compression type")
    # (nchannels, sampwidth, framerate, nframes, comptype, compname), or the result of getparams()
    def setparams(self, params):
        if isinstance(params, Params):
            self.setnchannels(params.nchannels)
            self.setsampwidth(params.sampwidth)
            self.setframerate(float(params.framerate))
        else:
            self.setnchannels(params[0])
            self.setsampwidth(params[1])
            self.setframerate(float(params[2]))
            self.setcomptype(params[4])
    def writeframesraw(self, data: bytes):
        self._check(False)
        size = self.getnchannels() * self.getsampwidth()
        self.getframerate()
        self._data.extend(data)
        self._at = len(self._data) // size
    def writeframes(self, data: bytes): self.writeframesraw(data)
    def close(self):
        if not self._open: return
        if not self._reading:
            b = to_file(self._data, self.getnchannels(), self.getsampwidth(), self.getframerate())
            with open(self._path, "wb") as f: f.write_bytes(b)
        self._open = False
    def __enter__(self) -> Wave: return self
    def __exit__(self): self.close()

# The bytes of a WAV file with these samples
def to_file(data: bytes, channels: int, width: int, rate: int) -> bytes:
    if len(data) > 0xFFFFFFFF - 40: raise Error("too many samples for a WAV file (4 GB)")
    out = b"RIFF"
    pad = len(data) % 2
    bits.append_u32(out, u32(36 + len(data) + pad))
    out.extend(b"WAVEfmt ")
    bits.append_u32(out, 16)
    bits.append_u16(out, 1)
    bits.append_u16(out, u16(channels))
    bits.append_u32(out, u32(rate))
    bits.append_u32(out, u32(channels * width * rate & 0xFFFFFFFF))
    bits.append_u16(out, u16(channels * width & 0xFFFF))
    bits.append_u16(out, u16(8 * width))
    out.extend(b"data")
    bits.append_u32(out, u32(len(data)))
    out.extend(data)
    if pad == 1: out.append(0)
    return out

# mode: "rb" or "wb". For reading `f` may also be the contents of a file, or something with read()
def open_wave(f, mode: str = "rb") -> Wave:
    if mode not in ["r", "rb", "w", "wb"]: raise Error("mode must be 'r', 'rb', 'w', or 'wb'")
    if isinstance(f, list):
        if mode[0] == "w": raise Error("writing needs a path")
        return Wave(f, "", True)
    elif hasattr(f, "read"): return Wave(f.read(), "", True)
    else:
        path = str(f)
        if mode[0] == "w":
            with open(path, "wb") as x: pass            # an unusable name is an error now, not at the end
            return Wave([], path, False)
        with open(path, "rb") as x: data = x.read_bytes(-1)
        return Wave(data, path, True)
