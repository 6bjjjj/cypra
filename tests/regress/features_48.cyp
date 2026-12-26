# EXPECTED: V(n=101) or a compile error
# ACTUAL:   V(n=2): __iadd__ is ignored silently
class V:
    n: int
    def __add__(self, o: int) -> V: return V(self.n + o)
    def __iadd__(self, o: int) -> V:
        self.n += o * 100
        return self
v = V(1)
v += 1
print(v)
