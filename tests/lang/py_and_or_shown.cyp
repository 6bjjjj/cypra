# print() and str() of `a and b` show the side that decides, whatever the types of both are.
from typing import Optional
def big(n: int) -> bool: return n > 3
def find(d: dict[str, int], k: str) -> Optional[int]: return d[k] if k in d else None
def label(name: Optional[str]) -> Optional[str]: return name and name.upper()
class Node:
    def __init__(self, name: str, up: "Optional[Node]" = None) -> None:
        self.name = name
        self.up = up
def main() -> None:
    n, name, x = 0, "", 1.5
    xs: list[int] = []
    print(n and n > 3, name and name.isalpha(), xs and xs[0] > 1, x and x > 1, sep="|")
    print(5 or big(2), name or big(7), n or big(1), xs or big(1), n or name or big(9), n and big(1) and big(2))
    print(str(n and big(n)) + "!", f"{n and big(n)} {xs and big(1)!r} {name and big(1)!r}", repr(name and big(1)), "%s %s" % (n and big(1), n or big(5)))
    d = {"a": 0, "b": 4}
    for k in ("a", "b", "c"):
        y = find(d, k)
        z = y and y + 1
        print(k, z, y and y * 0.5, y and y > 3, y or "none", y is not None and y)
    print(repr(label("")), repr(label("q")), repr(label(None)))
    flag = len(d) > 1
    print(flag and find(d, "b"), flag or find(d, "b"), not flag and find(d, "b"), flag and xs, flag and name)
    a = Node("a"); b = Node("b", a)
    print(b.up and b.up.name, a.up and a.up.name, (b.up and b.up.up) is None)
    if n and big(n) or xs and big(1): print("no")
    if (y := find(d, "b")) and y > 3: print("yes", y)
main()
count, words = 0, ["a"]
print(count or "none", len(words) or "none", words and len(words), "%s" % (count or "no",), str(words or 0), f"{count or 'zero'}")
five, letter = 5, "x"
print(repr(five or letter), repr(letter and five), f"{five or letter!r} {letter or five!r}", "%r" % (five and five > 4), "{!r}".format(letter or "z"))
