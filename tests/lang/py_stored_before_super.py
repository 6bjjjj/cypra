# What an __init__ stores before it calls the one of the parent stays, though the class above has a value of that name.
class Base:
    size = 3
    label = "base"
    def __init__(self):
        self.n = self.size
        self.text = f"{self.label}:{self.size}"
class Named(Base):
    def __init__(self, size):
        self.size = size
        super().__init__()
class Deeper(Named):
    label = "deeper"
    def __init__(self):
        self.setup()
        super().__init__(8)
    def setup(self): self.label = "own"
class Old(Base):
    def __init__(self, label):
        if label: self.label = label
        Base.__init__(self)
class Plain(Base): size = 5
for x in (Base(), Named(4), Deeper(), Old("old"), Old(""), Plain()): print(type(x).__name__, x.n, x.size, x.text, x.label)
print(Base.size, Named.size, Base.label)
class Failure(Exception):
    code = 1
    def __init__(self, text): super().__init__(f"[{self.code}] {text}")
class Missing(Failure): code = 404
class Any(Failure):
    def __init__(self, text, code):
        self.code = code
        super().__init__(text)
for e in (Failure("a"), Missing("b"), Any("c", 7)): print(str(e), e.code)
