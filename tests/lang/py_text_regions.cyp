# Texts and regions: what a round allocates is given back at its end, so the next round finds other bytes at the same addresses. Nothing may be
# remembered about them, and a text that shares the bytes of another one, or grew in its buffer, must stay when somebody still has it.
class Item:
    def __init__(self, v: int):
        self.v = v
        self.name = f"item number {v} with a name that is long"
        self.parts = self.name.split(" ")

class Keeper:
    def __init__(self):
        self.last = ""
        self.log = "log:"
        self.words: dict[str, int] = {}
        self.all: list[str] = []

def garbage(n: int) -> int: # work that leaves nothing behind
    v = [Item(i) for i in range(n)]
    return sum(len(x.name) + len(x.parts) for x in v)

def positions(n: int) -> list[int]: # equally long texts whose characters begin elsewhere every time
    out = 0
    seen = 0
    for i in range(n):
        k = i % 50
        s = "é" * k + "abcdefghij" * 20 + "é" * (50 - k) + str(i % 10)
        t = s + "-" * 40
        for j in (0, k, k + 7, 120, 249, 250):
            out = (out * 31 + ord(s[j]) + ord(t[j])) % 1000003
        out = (out + len(s) + len(t) + s.find("j") + t.count("é")) % 1000003
        seen += len(s[k:k + 60]) + s[k:k + 60].count("a") + len(s[100:240])
        seen += garbage(2)
    return [out, seen]

def hashes(n: int) -> int: # keys at the same address as in the round before
    known = {f"a key that is long enough {i}": i for i in range(40)}
    hit = 0
    for i in range(n):
        s = f"a key that is long enough {i % 80}"
        local = {s: i, s + "?": 1}
        hit += known.get(s, -1) + local[s] + len(local) + garbage(2)
        if s in known: hit += 1
    return hit

def shared(n: int, k: Keeper): # a part of a text that dies
    for i in range(n):
        line = f"round {i}: the first part is long, the second part is longer still"
        garbage(3)
        if i % 50 == 7: k.last = line[9:40]
        if i % 60 == 5: k.all.append(line.split(",")[1])
        if i % 70 == 3: k.words[line[:28]] = i

def grows(n: int, k: Keeper) -> str: # buffers that are older than the round and are filled in it
    s = "start of a text that grows "
    for i in range(n):
        x = [Item(j) for j in range(3)]
        s += x[i % 3].parts[2]
        k.log += x[2].name[5:12]
        t = s + "tail of this round only"
        if len(t) < 0: break
    return s

def newest(n: int) -> str: # the variable outside takes something from the round
    best = ""
    for i in range(n):
        v = [Item((i * 7919 + j) % 1000) for j in range(4)]
        w = max(x.name for x in v)
        if w > best: best = w
    return best

def swapped(n: int) -> str:
    a, b = "the first of two long texts", "the second of two long texts"
    for i in range(n):
        garbage(2)
        if i % 9 == 0: a, b = b, a + str(i % 7)
        if len(a) > 60: a = a[:30]
    return a + "|" + b

k = Keeper()
print(positions(3000))
print(hashes(4000))
shared(1000, k)
print(k.last, k.all, sorted(k.words.items()))
s = grows(500, k)
print(len(s), s[:60], s[-30:], len(k.log), k.log[-30:], hash(s) == hash(s[:10] + s[10:]))
print(newest(1500))
print(swapped(1000))
print(k.last, k.all[-1], garbage(100))
