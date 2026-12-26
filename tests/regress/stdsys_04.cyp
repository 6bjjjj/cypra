# Expected: "0 x []". Actual: "__init__ does not set field 'n' on every path": a field default is ignored when the class has its own __init__.
class A:
    n: int = 0
    s: str
    xs: list[int] = []
    def __init__(self, s: str): self.s = s
a = A("x")
print(a.n, a.s, a.xs)
