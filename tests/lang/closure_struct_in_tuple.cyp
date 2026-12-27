# Closures and generator expressions share the variables around them, also when a variable is a tuple with a struct in it
struct S:
    name: str
    n: int = 0
    def put(self, t: str): self.name = t

def written_inside():
    b = (S("old"), 1)
    def f(): b[0].name = "new"
    f()
    return b[0].name
def written_by_method():
    b = (1, S("old"))
    f = lambda: b[1].put("new")
    f()
    return b[1].name
def read_inside():
    b = (S("old"), 1)
    f = lambda: b[0].name
    b[0].name = "new"
    return f() + " " + b[0].name
def deeper():
    b = ((S("old"), 2), 1)
    def f():
        b[0][0].name = "new"
        b[0][0].n += 5
    f()
    f()
    return f"{b[0][0].name} {b[0][0].n}"
def maybe():
    b: (S, int)? = (S("old"), 1)
    f = lambda: b![0].name
    if b is not None: b[0].name = "new"
    return f()
def generator():
    b = S("old")
    g = (b.name for _ in range(2))
    first = next(g)
    b.name = "new"
    return first + " " + next(g)
def generator_of_tuple():
    b = (S("old"), 1)
    g = (b[0].name for _ in range(2))
    b[0].put("new")
    return " ".join(g)
def still_a_copy():
    a = (S("old"), 1)
    b = a
    f = lambda: b[0].name
    b[0].name = "new"
    return f"{a[0].name} {b[0].name} {f()}"
def main():
    print(written_inside(), written_by_method(), read_inside(), deeper(), maybe())
    print(generator(), generator_of_tuple(), still_a_copy())
