# `xs[f(x := y)] = x` stores the value that x had before
class Kid:
    v: int
    def __init__(self, v: int) -> None:
        self.v = v

class Box:
    def __init__(self, a: Kid, b: Kid, c: Kid) -> None:
        self.kids: list[Kid] = [a, b, c]
        self.n = 0

def place(k: Kid) -> int:
    k.v += 1
    return k.v % 3

def swap(box: Box, x: Kid, y: Kid) -> int:
    box.n += 1
    box.kids[place(x := y)] = x
    return x.v

a, b, c = Kid(10), Kid(20), Kid(30)
box = Box(a, b, c)
print(swap(box, a, c), [k.v for k in box.kids], box.n)
print(swap(box, Kid(77), b), [k.v for k in box.kids])
xs = [a, b, c]
x = b
xs[place(x := a)] = x
print([k.v for k in xs], x.v)
