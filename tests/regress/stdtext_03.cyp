# Expected: prints [0, 5, 10, 15]. use() only reads the shared Cfg and changes a State that it creates itself.
# Happens: error: data race: 'use' changes an object that other threads can see inside a parallel loop
# Cause (effects.rs call(), "a mutated argument may now hold references to the others"): `self` is changed by a method
# that also gets `c`, so from then on every change of `self` counts as a change of `c`, although a State has no field
# that could hold a Cfg. Comparing the types first (can the type of the changed argument reach the type of the other
# one through its fields?) would avoid it.
class Cfg:
    k: int
class State:
    n: int = 0
    def add(self, c: Cfg, i: int): self.step(c, i)
    def step(self, c: Cfg, i: int): self.n += c.k * i
def use(c: Cfg, i: int) -> int:
    s = State()
    s.add(c, i)
    return s.n
c = Cfg(5)
out = [0] * 4
parallel for i in range(4): out[i] = use(c, i)
print(out)
