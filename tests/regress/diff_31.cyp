# expected (Python): 3 c []   -- actual: "__init__ does not set field 'limit' on every path"; class-level defaults are ignored once __init__ exists
class C:
    limit: int = 3
    name = "c"
    def __init__(self): self.items: list[int] = []
c = C()
print(c.limit, c.name, c.items)
