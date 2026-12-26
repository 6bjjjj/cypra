# typed records, own reader over list[u8]
import json
import sys
from hashlib import md5

struct Run:                              # some elements that follow one another in a list
    first: int
    count: int
struct Feature:
    kind: str
    name: str
    geometry: str
    rings: Run
struct GeoData:
    kind: str
    features: Run

# Reads documents of one form directly into the lists: the numbers of all documents in one list, their rings and features in others.
class Reader:
    d: list[u8]                          # the text, then a 0, so that no loop has to look for the end
    i: int = 0
    numbers: list[float] = []            # x, y, x, y ...
    rings: list[Run] = []
    features: list[Feature] = []

    # The next character that is no white space
    @inline
    def peek(self) -> int:
        while self.d[self.i] <= 32 and self.d[self.i] != 0: self.i += 1
        return int(self.d[self.i])
    @inline
    def accept(self, c: int) -> bool:
        if self.peek() != c: return False
        self.i += 1
        return True
    def expect(self, c: str):
        if not self.accept(ord(c)): raise ValueError(f"{c} expected at byte {self.i}")

    def string(self) -> str:
        self.expect('"')
        a = self.i
        escaped = False
        while self.d[self.i] != 34:
            if self.d[self.i] == 92:
                escaped = True
                self.i += 1
            if self.d[self.i] == 0: raise ValueError("a text without an end")
            self.i += 1
        self.i += 1
        return json.loads(self.d[a - 1:self.i].decode()).as_str() if escaped else self.d[a:self.i - 1].decode()

    def number(self) -> float:
        negative = self.accept(45)
        d, a, i = self.d, self.i, self.i
        digits, point = 0, 0
        while True:
            c = int(d[i]) - 48
            if 0 <= c <= 9: digits = digits * 10 + c if digits < 1 << 59 else digits
            elif c == -2: point = i + 1
            else: break
            i += 1
        scale = i - point if point else 0
        x = 0.0
        if d[i] | 32 == 101:             # an exponent
            i += 2
            while 48 <= d[i] <= 57: i += 1
            x = float(d[a:i].decode())
        elif digits < 1 << 53 and scale < len(TENS) and i > a: x = float(digits) / TENS[scale]      # both exact: one division rounds correctly
        else: x = float(d[a:i].decode())
        self.i = i
        return -x if negative else x

    # Any value that does not matter
    def skip(self):
        c = self.peek()
        if c == 34: self.string()
        elif c == 91 or c == 123:
            self.i += 1
            if self.accept(c + 2): return
            while True:
                if c == 123:
                    self.string()
                    self.expect(":")
                self.skip()
                if self.accept(c + 2): return
                self.expect(",")
        elif c == 45 or 48 <= c <= 57: self.number()
        else:
            if c == 0: raise ValueError("a value expected")
            while 97 <= self.d[self.i] <= 122: self.i += 1

    # The names of an object; the caller reads the value after each one
    def names(self) -> Iterator[str]:
        self.expect("{")
        if self.accept(125): return
        while True:
            name = self.string()
            self.expect(":")
            yield name
            if self.accept(125): return
            self.expect(",")
    # Goes to the next element of a list: is there one?
    @inline
    def more(self, k: int) -> bool:
        if self.accept(93): return False
        if k > 0: self.expect(",")
        return True

    def ring(self) -> Run:
        first, k = len(self.numbers), 0
        self.expect("[")
        while self.more(k):
            self.expect("[")
            self.numbers.append(self.number())
            self.expect(",")
            self.numbers.append(self.number())
            self.expect("]")
            k += 1
        return Run(first, k)

    def feature(self) -> Feature:
        f = Feature("", "", "", Run(0, 0))
        for name in self.names():
            if name == "type": f.kind = self.string()
            elif name == "properties":
                for n in self.names():
                    if n == "name": f.name = self.string()
                    else: self.skip()
            elif name == "geometry":
                for n in self.names():
                    if n == "type": f.geometry = self.string()
                    elif n == "coordinates":
                        self.expect("[")
                        f.rings = Run(len(self.rings), 0)
                        while self.more(f.rings.count):
                            self.rings.append(self.ring())
                            f.rings.count += 1
                    else: self.skip()
            else: self.skip()
        return f

    def document(self) -> GeoData:
        self.i = 0
        g = GeoData("", Run(0, 0))
        for name in self.names():
            if name == "type": g.kind = self.string()
            elif name == "features":
                self.expect("[")
                g.features = Run(len(self.features), 0)
                while self.more(g.features.count):
                    self.features.append(self.feature())
                    g.features.count += 1
            else: self.skip()
        if self.peek() != 0: raise ValueError("more text behind the document")
        return g

    def write(self, out: list[u8], g: GeoData):
        out += b'{"type":'
        text(out, g.kind)
        out += b',"features":['
        for i in range(g.features.first, g.features.first + g.features.count):
            f = self.features[i]
            if i > g.features.first: out.append(44)
            out += b'{"type":'
            text(out, f.kind)
            out += b',"properties":{"name":'
            text(out, f.name)
            out += b'},"geometry":{"type":'
            text(out, f.geometry)
            out += b',"coordinates":['
            for r in range(f.rings.first, f.rings.first + f.rings.count):
                ring = self.rings[r]
                out.append(91 if r == f.rings.first else 44)
                if r > f.rings.first: out.append(91)
                for k in range(ring.first, ring.first + 2 * ring.count, 2):
                    out.append(91 if k == ring.first else 44)
                    if k > ring.first: out.append(91)
                    number(out, self.numbers[k])
                    out.append(44)
                    number(out, self.numbers[k + 1])
                    out.append(93)
                out.append(93)
            out += b"]}}"
        out += b"]}"

TENS = [10.0 ** k for k in range(23)]
def text(out: list[u8], s: str): out += json.dumps(s, ensure_ascii=False).encode()
# Whole numbers are written without a point, as the other programs do
def number(out: list[u8], x: float): out += (str(int(x)) if x.is_integer() and abs(x) < 1e15 else str(x)).encode()

def main():
    with open(sys.argv[1] + ".json", "rb") as f: data = f.read_bytes()
    r = Reader(data + b"\0")
    out: list[u8] = []
    r.write(out, r.document())
    print(md5(out).hexdigest())
    documents = [r.document() for _ in range(int(sys.argv[2]))]
    out = b"["
    for i, g in enumerate(documents):
        if i > 0: out.append(44)
        r.write(out, g)
    out.append(93)
    print(md5(out).hexdigest())
main()
