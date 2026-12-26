# Function values that are called where memory goes back at the end of a round or a call: some of them keep what they get or make, others do not.
# And sorting there, which puts the elements of older lists into another order.
class Item:
    def __init__(self, k: int):
        self.k = k
        self.name = f"item number {k} with a long name"
        self.parts = [k, k + 1, k + 2]

class Shelf:
    def __init__(self):
        self.items: list[Item] = []
        self.last = ""
    def put(self, x: Item): self.items.append(x)
    def note(self, x: Item): self.last = x.name + "!"
    def total(self) -> int: return sum(x.k + len(x.name) + sum(x.parts) for x in self.items)

kept: dict[int, Item] = {}
def keep_some(x: Item):
    if x.k % 7 == 0: kept[x.k] = x
def look(x: Item): 
    if len(x.name) < 3 or x.parts[0] != x.k: print("wrong")
def make_name(x: Item) -> str: return x.name.upper() + str(sum(x.parts))

def each(f, n: int):
    for i in range(n):
        x = Item(i)
        y = Item(i + 1)
        f(x)
        if y.k != i + 1: print("wrong")

def names(f, n: int) -> int:
    t = 0
    for i in range(n):
        x = Item(i)
        s = f(x)
        t += len(s) + (1 if s.endswith("0") else 0)
    return t

def longest(f, n: int) -> str:
    best = ""
    for i in range(n):
        s = f(Item(i))
        if len(s) > len(best) or s > best: best = s
    return best

def choose(k: int):
    if k == 0: return look
    if k == 1: return keep_some
    return lambda x: shelf.note(x)

shelf = Shelf()
def values():
    each(look, 3000)
    each(shelf.put, 3000)
    each(keep_some, 3000)
    each(lambda x: shelf.note(x), 500)
    mine: list[str] = []
    each(lambda x: mine.append(x.name + "?"), 2000)
    for k in range(3): each(choose(k), 400)
    print(shelf.total(), shelf.last, len(kept), sum(x.k + len(x.name) for x in kept.values()), len(mine), sum(len(s) for s in mine), mine[-1])
    print(names(make_name, 3000), longest(make_name, 1200), names(lambda x: x.name + "0", 100))

def sorting():
    items = [Item(i * 37 % 1000) for i in range(1000)]
    words = [f"{i * 7919 % 100003} is a number with many words behind it" for i in range(2000)]
    pairs = [(i * 31 % 503, i) for i in range(5000)]
    t = 0
    for k in range(12):
        items.sort(key=lambda x: (x.k * (k + 1) % 97, x.name))
        words.sort(key=lambda s: s[k % 5:], reverse=k % 2 == 1)
        pairs.sort(key=lambda p: (p[0] + k * p[1]) % 211)
        order = sorted(range(1000), key=lambda i: items[i].k)
        t += items[order[0]].k + items[order[-1]].k + len(words[k]) + pairs[k][1]
    print(t, sum(x.k + sum(x.parts) + len(x.name) for x in items), sum(len(s) for s in words), items[0].name, words[0], pairs[:3], sum(p[1] for p in pairs))
    # nearly in order, in order, in the opposite order, all the same: with and without `reverse`
    for n in (70, 3000, 30000):
        rows = [(i // 3, i % 3) for i in range(n)]
        for change in (0, 1, 5, n):
            place = list(range(n))
            keys = [rows[i] if i % (n // (change + 1) + 1) else rows[(i * 7 + 3) % n] for i in range(n)]
            place.sort(key=lambda i: keys[i])
            back = list(range(n))
            back.sort(key=lambda i: keys[i], reverse=True)
            same = list(range(n))
            same.sort(key=lambda i: (keys[i][1], 0))
            print(n, change, sum(i * p % 1009 for i, p in enumerate(place)), sum(i * p % 1009 for i, p in enumerate(back)), sum(i * p % 1009 for i, p in enumerate(same)), end=" ")
            low = [(-k, 1) for k in range(n)]
            down = list(range(n))
            down.sort(key=lambda i: low[i], reverse=True)
            print(down == list(range(n)))

values(); sorting()
