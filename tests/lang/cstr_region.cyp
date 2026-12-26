# A C string that is made in a round and used after it
extern "string.h" def strlen(s: cstr) -> int

class Item:
    def __init__(self, v: int):
        self.v = v
        self.name = f"item number {v} with a long name"

def work(n: int) -> int:
    v = [Item(i) for i in range(n)]
    return sum(len(x.name) for x in v)

def constant(n: int) -> str:
    p: cstr = "none"
    t = 0
    for i in range(n):
        if i == 3: p = "hello"
        t += work(20)
    return f"{str(p)} {strlen(p)} {t}"

def variable(n: int, s: str) -> str:
    p: cstr = "none"
    t = 0
    for i in range(n):
        if i == 3: p = s
        t += work(20)
    return f"{str(p)} {strlen(p)} {t}"

print(constant(200))
print(variable(200, "short"))
print(variable(200, "a text of more than fifteen bytes"))
print(variable(200, "x" * 40))
