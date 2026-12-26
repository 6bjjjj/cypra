import heapq
class Task:
    name: str
h = []
for i, n in enumerate(["write", "test", "ship"]): heapq.heappush(h, (1, i, Task(n)))
print(heapq.heappop(h)[2].name)
d = {"b": [2], "a": [1]}
print(sorted(d.items()))
def fail(msg): raise ValueError("no " + msg)
def need(v: int?):
    if v is None: fail("value")
    return v + 1
print(need(1))
enum E:
    A(s: str)
    B(s: str)
    C(n: int)
def text(e: E) -> str:
    match e:
        case E.A(s) | E.B(s): return s
        case E.C(): return "number"
print(text(E.A("x")), text(E.B("y")), text(E.C(3)))
def head(xs: list[int]) -> str:
    match xs:
        case []: return "empty"
        case [a, *rest]: return f"{a} + {len(rest)}"
print(head([]), head([5, 6, 7]))
n = 3
print(f"[{n if n > 5 else ''}]", n if n > 5 else "small", str(n if n > 1 else None))
print(list(dict.fromkeys([3, 1, 3, 2])))
if n > 2:
    def helper(x): return x * n
    print(helper(4))
buf = bytearray()
buf.append(7)
print(buf)
with open("n23.txt", "w") as f: f.write("a,b\n1,2\n3,4\n")
with open("n23.txt") as f:
    header = next(f).strip()
    for line in f: print(header, line.strip())
try: sorted([(1, Task("a")), (1, Task("b"))])
except TypeError as e: print(e)
xs = [1.5]
xs = []
xs.append("t")
print(xs)
