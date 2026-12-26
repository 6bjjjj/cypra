# A round that raises and catches an exception, and builds a tree: its memory is given back at the end of the round, the text of the exception and
# the nodes of the next round may get the same places
import traceback

class Node:
    def __init__(self, left: "Node | None", right: "Node | None", a: int):
        self.left = left
        self.right = right
        self.a = a
        self.b = a + 1
        self.c = a + 2
        self.d = a + 3
        self.e = a + 4

def build(depth: int, a: int) -> Node:
    if depth == 0: return Node(None, None, a)
    return Node(build(depth - 1, 2 * a), build(depth - 1, 2 * a + 1), a)

def total(n: Node) -> int:
    s = n.a + n.b + n.c + n.d + n.e
    if n.left is not None: s += total(n.left)
    if n.right is not None: s += total(n.right)
    return s

def rounds(count: int, depth: int, words: list[str]) -> int:
    bad = 0
    s = 0
    for i in range(count):
        try:
            s += int(words[i % len(words)])
        except ValueError:
            bad += 1
        try:
            s += len(words[i % (len(words) + 3)])
        except IndexError:
            bad += 1
        t = build(depth + i % 3, i % 7)
        s += total(t) % 1000
    return s * 1000 + bad

words = ["12", "word" * 2, "nine_char", "7", "ten_chars_", "eleven_char", "x" * 12, "y" * 13]
print(rounds(2000, 4, words))
print(rounds(150, 11, words))
print(rounds(20, 14, words))

# the parts of a text are collected in a list that keeps its place from round to round
def joined(count: int) -> int:
    n = 0
    keep: list[dict[str, list[int]]] = []
    for i in range(count):
        parts: list[str] = []
        for k in range(20 + i % 90): parts.append(f"part number {k} of round {i}, a long one")
        n += len(",".join(parts))
        if i % 50 == 0: keep.append({f"round {i} has a long name, too": [i, i + 1, i + 2]})
    for j in range(len(keep)):
        for key, v in keep[j].items():
            assert key == f"round {j * 50} has a long name, too" and v == [j * 50, j * 50 + 1, j * 50 + 2], (j, key, v)
    return n
print(joined(6000))

# the last exception while it is handled, after rounds with others
try:
    int("outer")
except ValueError as e:
    first = str(e)
    for i in range(200):
        try:
            [1, 2][i + 2]
        except IndexError as inner:
            assert str(inner) == "list index out of range"
    print(first, traceback.format_exception_only(e)[0].strip())
