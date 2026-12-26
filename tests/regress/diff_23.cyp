# expected (Python): 205 True   -- actual: 7 False
# a user-defined __iadd__ (also __isub__, __ior__, ...) is accepted but silently ignored; `m += 2` builds a new object with __add__
class M:
    def __init__(self, v: int): self.v = v
    def __add__(self, o: int) -> "M": return M(self.v + o)
    def __iadd__(self, o: int) -> "M":
        self.v += o * 100
        return self
m = M(5)
n = m
m += 2
print(m.v, m is n)
