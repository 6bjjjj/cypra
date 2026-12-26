# Memory is fetched ahead of time with variables that run some rounds ahead of the loop (compiler/src/cgen/quiet.rs, run_ahead): what they lead to waits in
# ring buffers. Where something is missing, an object without the field or a slice of a text that is not ASCII, nothing may be taken for a value there.
import sys
N = 100000
def noise(big: list[int], rounds: int) -> int:
    x = 7
    y = 3
    t = 0
    for i in range(rounds):
        x = (x * 1103515245 + 12345) % 2147483648
        y = (y * 69069 + 1) % 4294967296
        t += big[x % N] + big[(x + y) % N] + big[y % N] + big[(x ^ y) % N]
    return t

class Cfg:
    def __init__(self, s: str):
        self.a = [i * 2 for i in range(N)]
        self.b = [i * 3 for i in range(N)]
        self.text = s
class Walk:
    def __init__(self, d: dict[str, int]):
        self.big = [i % 7 for i in range(N)]
        self.d = d
    def prepare(self, s: str): self.cfg = Cfg(s)
    # a list that the running variable chooses
    def lists(self, rounds: int, use: int) -> int:
        x = 1
        t = 0
        for i in range(rounds):
            x = (x * 1103515245 + 12345) % 2147483648
            t += self.big[x % N]
            if i >= use: t += (self.cfg.a if x & 64 else self.cfg.b)[x % N]
        return t
    def texts(self, rounds: int, use: int) -> int:
        x = 1
        t = 0
        for i in range(rounds):
            x = (x * 1103515245 + 12345) % 2147483648
            p = x % N
            t += self.big[p]
            if i >= use and self.cfg.text[p:p + 8] in self.d: t += 1
        return t
def slices(text: str, big: list[int], d: dict[str, int], rounds: int) -> int:
    x = 1
    t = 0
    for i in range(rounds):
        x = (x * 1103515245 + 12345) % 2147483648
        p = x % N
        t += big[p]
        if text[p:p + 8] in d: t += 1
    return t

d: dict[str, int] = {}
for i in range(N * 4): d["k" + str(i)] = i
ascii = "k1234567" * (N // 8 + 2)
w = Walk(d)
def all_of_it() -> None:
    for use in [1000000, 9000]:
        print(noise(w.big, 5000 + use % 1000))
        try: print(w.lists(12000, use))
        except AttributeError as e: print("AttributeError", e)
        print(noise(w.big, 5001))
        try: print(w.texts(12000, use))
        except AttributeError as e: print("AttributeError", e)
all_of_it()
w.prepare(ascii)
all_of_it()
del w.cfg
all_of_it()
w.prepare("k123456\u00e9" * (N // 8 + 2))
all_of_it()
for s in ["k123456\u00e9" * (N // 8 + 2), ascii, "k1234567" * 5, ""]:
    print(noise(w.big, 6000))
    print(slices(s, w.big, d, 12000))
