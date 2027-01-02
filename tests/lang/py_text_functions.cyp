# Functions that put a text together, as pieces of other texts, with variables, decisions, calls, numbers in a field and errors: the same texts, in the same order
import html

log: list[str] = []
def seen(s: str) -> str:
    log.append(s)
    return s
def size(n: int, unit: str = "B") -> str:
    big = n >= 1024
    u = "K" + unit if big else unit
    m = n // 1024 if big else n
    return f"{m:4}{u}"
def money(cents: int) -> str: return f"${cents // 100}.{cents % 100:02}"
def tag(name: str, body: str, kind: str = "") -> str:
    k = f' class="{kind}"' if kind else ""
    return f"<{name}{k}>{html.escape(body)}</{name}>"
def share(a: int, b: int) -> str:
    q = a // b
    return f"{seen('a')}{q}{seen('b')}"
def chain(s: str) -> str:
    t = seen(s + "1")
    t = seen(t + "2")
    return f"({t}|{seen(t + '3')}|{len(t)})"
def again(n: int) -> str: return f"{n}" if n == 0 else f"{n}<{again(n - 1)}>"
def mixed(x: float, ok: bool, n: int) -> str:
    y = x * 2.0
    z = not ok or n > 3 and x < 1.0
    return f"{y}/{z}/{-n}/{abs(n)}/{max(n, 2)}/{str(ok)}/{n!r}"

class Item:
    id: int
    name: str
    price: int
    stock: int
    def __init__(self, id: int, name: str, price: int, stock: int):
        self.id = id
        self.name = name
        self.price = price
        self.stock = stock
def row(p: Item) -> str:
    stock = "out" if p.stock == 0 else "few" if p.stock < 10 else "many"
    return f"<li class=\"{stock}\"><b>{html.escape(p.name)}</b> <span>${p.price // 100}.{p.price % 100:02}</span> <a href=\"/products/{p.id}\">more</a></li>"

def main():
    print("|".join([size(n) for n in [0, 5, 99, 1023, 1024, 5000000]]) + size(7, "bit"))
    print(f"{money(5)} {money(99999)} {money(100)}" + money(1234567890123))
    for s in ["", "plain", "a<b", "&&&&", "exactly sixteen!", "sixteen and one &", "'quoted' \"text\" <with> & everything in it, more than thirty-two bytes", "é&ü<€>\U0001F600'", "x" * 40 + "<", "<" + "x" * 40]:
        print(f"[{tag('p', s)}{tag('b', s, 'k')}{html.escape(s, False)}]" + html.escape(s))
    print(f"{chain('x')}-{chain(seen('y'))}")
    print(log)
    log.clear()
    for b in [2, 0, 3]:
        try: print(f"<{seen('before')}{share(7, b)}{seen('after')}>")
        except ZeroDivisionError as e: print("error:", e)
    print(log)
    print(f"{again(3)};{again(0)}")
    print("".join([f"{mixed(0.25 * k, k % 2 == 0, k - 1)} " for k in range(5)]))
    items = [Item(k, f"name {k} <&> {'long ' * k}", k * 12345 % 100000, k * 3) for k in range(8)]
    print(f"<ul>{''.join([row(p) for p in items])}</ul>")
    items[2].name = "changed"
    print(row(items[2]) + row(items[3]))
    # numbers of every length, alone and in fields
    ns = [0, 1, 9, 10, 11, 99, 100, 101, 909, 999, 1000, 1001, 9009, 9999, 10000, 10001, 99999999, 100000000, 123456789012, -1, -10, -9999, 9223372036854775807]
    print("".join([f"{n}," for n in ns]))
    print("".join([f"{n:02}," for n in ns]) + "".join([f"{n:5}," for n in ns]) + "".join([f"{n:08}," for n in ns]) + "".join([f"{n:12}," for n in ns]) + "".join([f"{n:<6}," for n in ns]))
    bad = 0
    for n in range(-20000, 120000):
        t = f"a{n}b"
        w = f"{n:3}{n:04}{n:8}"
        s = str(n)
        if t != "a" + s + "b" or w != " " * (3 - len(s)) + s + ("-" + "0" * (4 - len(s)) + s[1:] if n < 0 else "0" * (4 - len(s)) + s) + " " * (8 - len(s)) + s: bad += 1
    print("wrong:", bad)
main()
