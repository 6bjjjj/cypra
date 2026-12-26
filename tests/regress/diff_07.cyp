# expected (Python): [11, 2, 3] / [0, 0, 0] [1, 10, 1] / 100 6 / [1, 0]
# actual:            [1, 2, 13] / [0, 10, 0] [1, 1, 1] / 105 1 / [1, 2]
# augmented assignment: container, index and object of the target are looked at again AFTER the operand ran
i = 0
xs = [1, 2, 3]
def f():
    global i
    i = 2
    return 10
xs[i] += f()
print(xs)
xs = [1, 1, 1]
ys = xs
def g():
    global xs
    xs = [0, 0, 0]
    return 9
xs[1] += g()
print(xs, ys)
class O:
    def __init__(self, v: int): self.v = v
o = O(1)
p = o
def h():
    global o
    o = O(100)
    return 5
o.v += h()
print(o.v, p.v)
def k():
    l = [1]
    def gl():
        nonlocal l
        l = l + [2]
        return [0]
    l += gl()
    print(l)
k()
