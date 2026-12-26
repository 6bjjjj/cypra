# for k, v in zip(names[a:b], source): d[k] = v, where the source changes the list `names` while it is made or walked over: the part of the list
# was taken before that and keeps its elements
def shrink(names: list[str], values: list[int]) -> list[int]:
    for k in range(len(names)): names[k] = "changed"
    names.clear()
    for k in range(3): names.append("other")
    return values
def grow(names: list[str], values: list[int]) -> list[int]:
    for k in range(1000): names.append(str(k))
    names[0] = "zero"
    names[1] = "one"
    return values
def steps(names: list[str], n: int):
    for k in range(n):
        names[k] = "gone"
        if k + 1 < len(names): names[k + 1] = "next gone"
        if k == 2: names.clear()
        if k == 2:
            for j in range(20): names.append("new")
        yield k
def swap(values: list[int]) -> list[str]:
    values.reverse()
    return ["p", "q", "r", "s"]
def fresh() -> list[str]: return [f"name {k}" for k in range(12)]
values = [k * 3 for k in range(12)]

def one():
    names = fresh()
    d: dict[str, int] = {}
    for k, v in zip(names[0:5], shrink(names, values)): d[k] = v
    print("a", d, names)
    names = fresh()
    d = {}
    for k, v in zip(names[0:10], shrink(names, values)): d[k] = v
    print("b", d, names)
    names = fresh()
    print("c", dict(zip(names[0:5], shrink(names, values))))
    names = fresh()
    print("d", dict(zip(names[1:], grow(names, values))))
    names = fresh()
    d = {}
    for k, v in zip(names[0:6], steps(names, 6)): d[k] = v
    print("e", d, names)
    names = fresh()
    print("f", dict(zip(names[0:6], steps(names, 6))))
    vs = [1, 2, 3, 4, 5, 6]
    d = {}
    for v, k in zip(vs[1:], swap(vs)): d[k] = v
    print("g", d, vs)
    vs = [1, 2, 3, 4, 5, 6]
    print("h", {k: v for v, k in zip(vs[1:4], swap(vs))})
    names = fresh()
    print("i", dict(zip(names[2:7], [len(names.pop()) + names.index("name 1") for _ in range(9)])), names)
    names = fresh()
    d = {}
    for k, v in zip(names[0:4], [int(names.pop(0)[5:]) for _ in range(10)]): d[k] = v
    print("j", d, names)
one()
