# == and != of two views do not ask for the order, and each side is worked out once
calls: list[str] = []
def table(name: str, turn: bool) -> dict[str, int]:
    calls.append(name)
    names = ["a", "b", "c"]
    return {k: ord(k) for k in (names[::-1] if turn else names)}
print(table("x", False).keys() == table("y", True).keys(), calls)
print(table("x", False).items() != table("y", True).items(), calls)
a, b = {(i, i % 7): [i] for i in range(200)}, {(i, i % 7): [i] for i in reversed(range(200))}
print(a.keys() == b.keys(), a.items() == b.items(), list(a.keys()) == list(b.keys()))
b[(5, 5)].append(1)
print(a.keys() == b.keys(), a.items() == b.items(), a.items() != b.items())
del b[(5, 5)]
print(a.keys() == b.keys(), a.keys() != b.keys(), len(a.keys()) == len(b.keys()))
b[(5, 6)] = [5]
print(a.keys() == b.keys(), a.keys() != b.keys())
same = {1: 1.5}
print(same.keys() == same.keys(), same.items() == same.items(), {1.0: 1}.items() == {1.0: 1}.items())
if a.keys() != b.keys() and not a.items() == b.items(): print("other")
