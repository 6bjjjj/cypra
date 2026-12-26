# A method of an element of a list may make the list grow: the element moves, and `self` with it.
struct V:
    x: int
    y: int
    def grow(self, n: int) -> int:
        for k in range(n): XS.append(A(V(k, k), k, None))
        self.x += 1
        return self.x * 1000 + self.y
    def add(self, k: int) -> int:
        self.y += k
        return self.y
struct A:
    v: V
    k: int
    more: V?
    def grow(self, n: int) -> int:
        for k in range(n): XS.append(A(V(k, k), k, V(k, 1)))
        self.k += 1
        return self.k * 1000 + self.v.x
    def shrink(self) -> int:
        while len(XS) > 3: XS.pop()
        self.k += 5
        return self.k
XS: list[A] = []
class Holder:
    rows: list[A]
    def longer(self, n: int) -> int:
        for k in range(n): self.rows.append(A(V(k, 0), k, None))
        return n % 7
def fail(k: int) -> int:
    raise ValueError(f"argument {k}")
def main():
    XS.append(A(V(1, 2), 3, V(8, 9)))
    print(XS[0].grow(1000), XS[0].k)
    XS.append(A(V(5, 6), 7, V(1, 1)))
    print(XS[1].v.grow(3000), XS[1].v.x, XS[1].v.y)
    print(XS[0].v.add(XS[1].grow(5000)), XS[0].v.y, XS[1].k)
    print(XS[0].more!.grow(20000), XS[0].more!.x, len(XS))
    print(XS[2].shrink(), XS[2].k, len(XS))
    h = Holder([A(V(1, 1), 1, None)])
    print(h.rows[0].v.add(h.longer(100)), h.rows[0].v.y, len(h.rows))
    for i in range(3): h.rows[i].v.add(h.longer(50 * i) + i)
    print([r.v.y for r in h.rows[:4]], len(h.rows))
    # the index is looked at before the argument is computed
    for f in (lambda: XS[77].v.add(fail(1)), lambda: XS[1].v.add(fail(2)), lambda: h.rows[9999].v.add(h.longer(1))):
        try: print(f())
        except (ValueError, IndexError) as e: print(type(e).__name__, e)
    vs = [V(i, 0) for i in range(5)]
    for i in range(5):
        for j in range(5): vs[i].add(vs[j].add(1))
    print([v.y for v in vs])
main()
