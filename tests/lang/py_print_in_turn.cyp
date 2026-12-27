# print() evaluates all of its arguments, sep= and end= included, in the order of the call before it makes a text of the first one.
import sys
xs = [1, 2, 3]
print(*xs, xs.pop(), xs)
print(xs, *map(str, xs), xs.count(9), sep="-")
def grow() -> list[int]:
    xs.append(len(xs))
    return xs
print(*[grow() for _ in range(3)])
print(*(grow() for _ in range(2)), sep="|")
print(*(x * 2 for x in xs), sep=",", end="!\n")
print(*range(5)); print(*"abc", sep="."); print(*(1, "a", 2.5), sep=";"); print(*{1: 2, 3: 4}); print(*{"k": 1}.items())
print(*[], sep="x"); print(*xs, sep=None, end=None)
print("a", "b", sep=None); print("a", end=None)
print("x", file=sys.stdout, sep="", end="\n", flush=True)
print(1, 2, sep=" " * 2, end=str(xs.pop()) + "\n", flush=len(xs) > 0)
print(xs, sep=str(xs.pop()))
n = 0
def num() -> int:
    global n
    n += 1
    return n
print(n, num(), n, num(), *[n, num()], n, sep=str(num()), end=f"<{n}>\n")
class P:
    def __init__(self): self.v = 1
    def __str__(self):
        self.v += 1
        return f"P{self.v}"
p = P()
print(p.v, p, p.v, p, sep=str(p.v))
print(p.v, *[p, p], p.v)
def nothing(): pass
print(nothing(), sep=str(1)); print(*[1], nothing()); print(nothing(), file=sys.stdout)
print(n and n > 100, 0 and n > 3, "" or n > 3, *[0 and n > 5])
print(None, True, *[None, 3], sep=str(n))
class Parts:
    def __init__(self) -> None: self.got: list[str] = []
    def write(self, s: str) -> int:
        self.got.append(s)
        return len(s)
w = Parts()
print("a", 1, 2.5, file=w); print("b", sep="", end="", file=w); print(*[1, 2], sep=", ", file=w); print(file=w)
print(w.got)
