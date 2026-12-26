# Numbers and fixed parts that are appended to a list of bytes: written straight into it
def ints(ns: list[int]) -> str:
    out = bytearray()
    for n in ns:
        out += str(n).encode()
        out += b";"
        out += f"{n:04x}|{n:7}|{n},".encode()
    return out.decode()
def floats(xs: list[float]) -> str:
    out = bytearray(b"x")
    for x in xs:
        out += repr(x).encode()
        out += (" " + str(x) + "\n" if x > 0 else "-").encode()
        out += f"{x} {x > 1} {x!r}".encode()
    return out.decode()
class Writer:
    def __init__(self):
        self.out = bytearray()
        self.n = 0
    def next(self) -> int:
        self.n += 1
        self.out += b"."
        return self.n
    def go(self) -> str:
        for k in range(30):
            self.out += f"{k}{chr(97 + k % 26)}{'yes' if k % 3 else 'no'}".encode()
            self.out += f"<{self.next()}{self.next()}>".encode()
            self.out += f"{len(self.out)}:{self.out[-1]}".encode()
        return self.out.decode()
def failing() -> str:
    out = bytearray(b"ab")
    for c in (65, 0x20ac, 0x110000, 233, -1):
        try: out += f"{c}{chr(c)}".encode()
        except (ValueError, OverflowError): out += b"!"
    return out.decode()
def shared(n: int) -> str:
    a = bytearray()
    b = a
    for k in range(n):
        a += str(k * k).encode()
        b += f"{len(a)}".encode()
    return f"{len(a)} {a is b} {b[-9:].decode()}"
def growing(n: int) -> list[int]:
    lists = [bytearray() for _ in range(3)]
    for k in range(n):
        for i, x in enumerate(lists): x += str(k ** (i + 1)).encode()
    return [len(x) for x in lists] + [int(x[-1]) for x in lists]
big = 9223372036854775807
print(ints([0, 5, -5, 255, -255, 65536, big, -big - 1, 10 ** 18]))
print(floats([0.0, -0.0, 1.5, -2.5e-308, 1.7976931348623157e308, 1 / 3, 1e16, 123456789.125, float("inf"), float("nan")]))
print(Writer().go())
print(failing(), shared(1), shared(200), growing(500))
