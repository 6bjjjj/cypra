# x, y = xs[0], xs[9] inside of try: when the second value raises, neither variable has been set
class Node:
    v: int
    def __init__(self, v: int) -> None: self.v = v

def objects(xs: list[Node], k: int) -> None:
    x = Node(77)
    y = Node(78)
    try: x, y = xs[0], xs[k]
    except IndexError: print("no", k)
    x.v += 1
    print(x.v, y.v)
def lists(xs: list[list[int]], k: int) -> None:
    a: list[int] = []
    b: list[int] = []
    try: a, b = xs[0], xs[k]
    except IndexError: pass
    finally: print(a, b)
def three(xs: list[Node], d: dict[str, Node]) -> str:
    a = b = c = xs[1]
    try: a, b, c = xs[0], d["x"], d["y"]
    except KeyError as e: return f"{e} {a.v} {b.v} {c.v}"
    return f"{a.v} {b.v} {c.v}"
def fresh() -> None:
    try: a, b, c = [1], [2.5], ["x"]
    except ValueError: return
    a.append(2)
    print(a, b, c)
def nested(xs: list[Node]) -> None:
    x = xs[1]
    for k in (0, 5):
        try:
            if k >= 0:
                x, y = xs[0], xs[k]
                print("both", x.v, y.v)
                x = xs[1]
        except IndexError: print("kept", x.v)

xs = [Node(1), Node(2)]
objects(xs, 1)
objects(xs, 9)
lists([[1], [2]], 1)
lists([[1], [2]], 2)
print(three(xs, {"x": xs[0]}), three(xs, {"x": xs[0], "y": xs[1]}))
fresh()
nested(xs)
