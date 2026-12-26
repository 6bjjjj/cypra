# Tables with few entries have no index (runtime/dict.h). Every operation around the sizes where they grow (5, 8, 16), against CPython.
from collections import OrderedDict

class Key:
    def __init__(self, n: int, text: str):
        self.n = n
        self.text = text
    def __hash__(self) -> int: return hash(self.n % 3)      # many keys with equal hashes
    def __eq__(self, o: "Key") -> bool: return self.n == o.n
    def __repr__(self) -> str: return f"K{self.n}"

class Random:
    def __init__(self, x: int): self.x = x
    def below(self, n: int) -> int:
        self.x = (self.x * 1103515245 + 12345) % 2147483648
        return self.x // 65536 % n

LONG = "a text with more than fifteen bytes, number "

def name(n: int) -> str: return f"k{n}" if n % 3 else LONG + str(n)

def with_texts(seed: int, steps: int, keys: int) -> list[str]:
    r = Random(seed)
    d: dict[str, int] = {}
    out: list[str] = []
    for step in range(steps):
        k = name(r.below(keys))
        op = r.below(12)
        if op < 6: d[k] = step
        elif op == 6: out.append(str(d.pop(k, -1)))
        elif op == 7:
            if k in d: del d[k]
        elif op == 8: out.append(str(d.get(k, -2)))
        elif op == 9:
            if d: out.append(str(d.popitem()))
        elif op == 10:
            c = d.copy()
            c[k] = -step
            out.append(f"{len(c)} {len(d)} {c == d} {list(c.values())}")
            if step % 5 == 0: d = c
        elif step % 7 == 0: d.clear()
        else: d.update({name(j): j for j in range(r.below(4))})
        out.append(f"{len(d)} {k in d}")
    out.append(str(d))
    return out

def with_order(seed: int, steps: int, keys: int) -> list[str]:
    r = Random(seed)
    d: OrderedDict[int, str] = OrderedDict()
    out: list[str] = []
    for step in range(steps):
        k = r.below(keys) * 1000003 - 7
        op = r.below(10)
        if op < 5: d[k] = str(step)
        elif op == 5 and k in d: d.move_to_end(k)
        elif op == 6 and k in d: d.move_to_end(k, last=False)
        elif op == 7 and d: out.append(str(d.popitem(last=False)))
        elif op == 8 and d: out.append(str(d.popitem(last=True)))
        elif k in d: del d[k]
        out.append(str(list(d.keys())))
    return out

def with_sets(seed: int, steps: int, keys: int) -> list[str]:
    r = Random(seed)
    a: set[int] = set()
    b: set[int] = set()
    out: list[str] = []
    for step in range(steps):
        k = r.below(keys) - keys // 2
        op = r.below(8)
        if op < 3: a.add(k)
        elif op < 5: b.add(k)
        elif op == 5: a.discard(k)
        elif op == 6: b.discard(k)
        else: out.append(f"{sorted(a | b)} {sorted(a & b)} {sorted(a - b)} {sorted(a ^ b)} {a <= b} {a == b} {a < (a | b)}")
        out.append(f"{len(a)} {len(b)} {k in a} {k in b}")
    return out

def with_objects(seed: int, steps: int, keys: int) -> list[str]:
    r = Random(seed)
    d: dict[Key, float] = {}
    out: list[str] = []
    for step in range(steps):
        k = Key(r.below(keys), "x")
        op = r.below(4)
        if op < 2: d[k] = step / 4
        elif op == 2 and k in d: out.append(str(d.pop(k)))
        else: out.append(str(d.get(k)))
        out.append(str(d))
    return out

# Pieces of a longer text as keys: they may be looked up without being copied (textkey.h)
def with_pieces(size: int, keys: int) -> list[str]:
    text = "".join([chr(97 + k * k % 23) for k in range(size + keys)])
    d: dict[str, int] = {}
    seen: set[str] = set()
    out: list[str] = []
    for i in range(keys):
        out.append(f"{text[i:i + size] in d} {d.get(text[i:i + size], -1)}")
        d[text[i:i + size]] = i
        seen.add(text[i:i + size])
        for j in range(keys):
            if text[j:j + size] in d: d[text[j:j + size]] += j
            out.append(f"{text[j:j + size] in seen} {text[j:j + size + 1] in d}")
        out.append(f"{len(d)} {len(seen)} {d}")
    return out

def check(what: str, lines: list[str]):
    h = 0
    for line in lines:
        for c in line: h = (h * 131 + ord(c)) % 1000000007
    print(what, len(lines), h)

def grows_while_read(n: int, add: bool):
    d = {i: str(i) for i in range(n)}
    seen: list[int] = []
    try:
        for k in d:
            seen.append(k)
            if k == n // 2:
                if add: d[n + 100] = "new"
                else: del d[k]
    except RuntimeError as e: print(n, add, seen, e)
    print(d)

def main():
    for keys in (1, 2, 4, 5, 6, 8, 9, 12, 17, 40):
        for seed in range(6):
            check(f"texts {keys} {seed}", with_texts(seed, 400, keys))
            check(f"order {keys} {seed}", with_order(seed, 400, keys))
            check(f"sets {keys} {seed}", with_sets(seed, 400, keys))
            check(f"objects {keys} {seed}", with_objects(seed, 200, keys))
    for size in (3, 15, 16, 24, 60):
        for keys in (1, 5, 8, 9, 20): check(f"pieces {size} {keys}", with_pieces(size, keys))
    for n in (1, 4, 5, 7, 8, 9):
        grows_while_read(n, True)
        grows_while_read(n, False)
    d = {"a": 1}
    try: print(d["b"])
    except KeyError as e: print("KeyError", e)
    try: print({}.popitem() if len(d) > 5 else {1: 2}.pop(3))
    except KeyError as e: print("KeyError", e)
    # a key that lies in the table with a hash byte equal to another one: all numbers below 3000 in tables of 7
    wrong = 0
    for start in range(0, 3000, 7):
        t = {j: j * j for j in range(start, start + 7)}
        for j in range(start - 50, start + 60):
            if (j in t) != (start <= j < start + 7): wrong += 1
        for j in range(start, start + 7, 2): del t[j]
        for j in range(start, start + 7):
            if (j in t) != ((j - start) % 2 == 1): wrong += 1
    print("wrong", wrong)

main()
