# dict(zip(texts, objects)) with lists of the same function: fills the new dictionary in one go, whatever the values are
class Item:
    v: int
    def __init__(self, v: int) -> None: self.v = v

def table(n: int) -> dict[str, Item]:
    names = [f"k{i}" for i in range(n)]
    items = [Item(i * i) for i in range(n)]
    d = dict(zip(names, items))
    for x in list(d.values())[::2]: x.v += 1
    return d
def loop(n: int) -> dict[str, list[int]]:
    names = [str(i) for i in range(n)]
    rows = [[i] * i for i in range(n)]
    d: dict[str, list[int]] = {}
    for k, v in zip(names, rows): d[k] = v
    rows[-1].append(7)
    return d
def texts(n: int) -> dict[str, str]:
    names = [str(i) for i in range(n)]
    return dict(zip(names, [x * 2 for x in names]))
def long_names(n: int) -> dict[str, Item]:
    names = [f"a name that does not fit into the variable itself {i}" for i in range(n)]
    items = [Item(i) for i in range(n)]
    return dict(zip(names, items))

for n in (1, 2, 5, 9, 40):
    print(n, [(k, x.v) for k, x in table(n).items()][-3:], list(loop(n).items())[-2:], list(texts(n).items())[-1], [(k[-2:], x.v) for k, x in long_names(n).items()][-1])
    f = dict(zip([str(i) for i in range(n)], [Item(i) for i in range(n)]))
    print(len(f), f[str(n - 1)].v)
