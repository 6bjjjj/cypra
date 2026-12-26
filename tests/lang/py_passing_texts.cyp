# Texts that only one operation looks at, and functions that write their text where it is needed: no object is made, and nobody may notice
from dataclasses import dataclass

log: list[str] = []
def note(x: str) -> str:
    log.append(x)
    return x
def number(x: int) -> int:
    log.append(f"#{x}")
    return x

def slices(s: str):
    n = 0
    for i in range(-3, len(s) + 3):
        if s[i:i + 2] == "ab": n += 1
        if s[i:] == "": n += 10
        if s[:i] != s: n += 100
        if s[i:i + 1] in ("a", "é", ""): n += 1000
        if s[i:i + 3] in s[1:]: n += 10000
        if s[i:i + 2] < "b": n += 100000
        n += len(s[i:i + 4])
    print(n, s[1:3].isalpha(), s[-2:].startswith("b"), hash(s[0:3]) == hash(s[:3]), s[2:5].find("b"), "".join([s[k:k + 2] for k in range(0, len(s), 2)]) == s)

def keys():
    d = {"a1": 1, "b2": 2, "a,b": 3, "": 4}
    names = {"a1", "xy"}
    text = "a1b2xy"
    print(d[text[0:2]], d[text[2:4]], d.get(text[4:6], -1), d.get(f"{text[0]},{text[2]}", -1), text[4:] in names, text[1:3] in names, f"{'a'}{1}" in d, "".join(["x", "y"]) in names)
    print(d.get(text[9:]), d.get("a" + str(1), 0), [k for k in ("a1", "q") if k + "" in d], ["b2", "a1"].index(text[0:2]), ["a1", "a1"].count(text[:2]))
    try: print(d[f"no{1}"])
    except KeyError as e: print("KeyError", e)
    try: print(d[text[3:5]])
    except KeyError as e: print("KeyError", e)
    e = {text[k:k + 2]: k for k in range(5)}    # these are kept
    e[text[0:2]] += 5
    e[f"{text[0]}!"] = 7
    print(e)

def parsing(line: str):
    print(int(line[0:3]), int(line[4:7]) + 1, float(line[8:12]), int(line[13:].strip()), line[3:8].strip() == "45", line.strip().endswith("9"))
    for a, b in ((0, 5), (3, 4), (20, 30)):
        try: print(int(line[a:b]))
        except ValueError as e: print("ValueError:", e)
    try: print(float(line[0:5] + "x"))
    except ValueError as e: print("ValueError:", e)
    print(line[4:].lstrip()[:2], line[4:7].rstrip() + "|", "  x ".strip() in "axb", "x--".strip("-") == "x", "--é--".strip("-") == "é", " é ".strip() + ".")

def order():
    d = {"ab": "v"}
    print(d.get(note("a") + note("b"), note("c")), note("x") + note("y") == note("xy"), f"{number(1)}{note('n')}" + str(number(2)) + note("z"))
    print(note("k")[number(0):number(1)] == note("k"), int(note("12")[number(0):number(1)]), note("p") + note("q") in [note("pq")])
    print(log)
    log.clear()

class Node:
    def __init__(self, name: str, kids: list["Node"]):
        self.name = name
        self.kids = kids
    def show(self) -> str:
        if not self.kids: return self.name
        return self.name + "(" + ",".join([k.show() for k in self.kids]) + ")"
    def lines(self, depth: int = 0) -> str:
        out = "  " * depth + self.name + "\n"
        for k in self.kids: out += k.lines(depth + 1)
        return out
    def __str__(self) -> str: return f"<{self.name}:{len(self.kids)}{''.join(str(k) for k in self.kids)}>"

@dataclass
class Item:
    sku: str
    qty: int
    def text(self) -> str: return f"{self.sku}x{self.qty}"

def tree(n: int) -> Node: return Node(f"n{n}", [tree(k) for k in range(n)])
def quote(s: str) -> str: return '"' + s.replace('"', '\\"') + '"'
def same(s: str) -> str: return s
def maybe(s: str, n: int) -> str:
    if n == 0: return s
    if n < 0: raise ValueError(f"negative: {s}")
    return s + "," + maybe(s, n - 1)
def careful(n: int) -> str:
    try:
        return f"[{n}:{10 // n}:{maybe('c', 2 - n)}]"
    except ZeroDivisionError:
        return "zero"
    except ValueError as e:
        return "<" + str(e) + ">"
    finally:
        log.append(str(n))
def even(n: int) -> str: return "e" + odd(n - 1) if n else "0"
def odd(n: int) -> str: return f"o{even(n - 1)}"
def chars(n: int) -> str:
    w = ""
    for k in range(n): w += chr(97 + k)
    return w
def swap(a: str, b: str) -> str: return b + "/" + a

def functions():
    t = tree(4)
    print(t.show(), str(t), f"{t}|{t.show()}", len(t.show()), t.show() == t.show(), t.show()[:4])
    print(t.lines(), end="")
    print(quote('a"b'), [quote(x) for x in "xy"], f"{quote('q')}:{same('s')}:{maybe('m', 3)}", {quote("k"): 1}, quote("a") in ('"a"', "b"), "|".join([quote(quote(x)) for x in "cd"]))
    print(careful(1) + careful(0) + careful(2) + careful(3), careful(4), log)
    print(even(8), odd(5) + even(2), chars(3) + chars(0) + "-" + chars(30), swap(chars(2), chars(1)) + swap("1", "2"))
    s = ""
    for k in range(-1, 3):
        try: s += maybe("w", k) + maybe("v", -k) + ";"
        except ValueError as e: s += "!"
        s += Item("i" + str(k), k).text()
    print(s)
    s = "a"
    for _ in range(3): s += swap(s, s[0:1]) + str(len(s))
    print(s, quote(s)[1:-1] == s, str(s) is s)
    items = [Item(chars(k), k) for k in range(4)]
    print(items, ";".join(i.text() for i in items), max(i.text() for i in items))
    print(sum(len(quote(chars(k))) for k in range(50)), len("".join(chars(k % 5) for k in range(5000))))

slices("abcab")
slices("abéab")
slices("")
keys()
parsing("123 45  2.50  0099")
order()
functions()
