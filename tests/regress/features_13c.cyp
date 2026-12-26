# EXPECTED: 8
# ACTUAL:   5: subclass field defaults are stored after the inherited __init__ and overwrite what it did
class V:
    def __init__(self, n: int):
        self.n = n
        self.setup()
    def setup(self): pass
class V2(V):
    extra: int = 5
    def setup(self): self.extra += self.n
print(V2(3).extra)
