# The variables of a loop's own header, read by functions that its rounds call: each has to see its round, with --cores, too.
def work(n: int) -> int:
    t = n
    for k in range(20000): t = (t * 31 + k) % 1009
    return t
def read_i() -> str: return f"{i} {work(1) * 0}"
out: list[str] = []
for i in range(60): out.append(read_i())
print("range", out == [f"{k} 0" for k in range(60)])
def read_ab() -> str: return f"{a} {b} {work(2) * 0}"
out = []
for a, b in [(k, str(k * k)) for k in range(60)]: out.append(read_ab())
print("pair", out == [f"{k} {k * k} 0" for k in range(60)])
def read_en() -> str: return f"{n} {s} {work(3) * 0}"
out = []
for n, s in enumerate([f"t{k}" for k in range(60)]): out.append(read_en())
print("enumerate", out == [f"{k} t{k} 0" for k in range(60)])
def read_z() -> str: return f"{p} {q} {work(4) * 0}"
out = []
for p, q in zip(range(60), [k * 2 for k in range(60)]): out.append(read_z())
print("zip", out == [f"{k} {k * 2} 0" for k in range(60)])
def read_e() -> str: return f"{word} {work(5) * 0}"
out = []
for word in [f"w{k}" for k in range(60)]:
    if work(1) >= 0: out.append(read_e())
print("list", out == [f"w{k} 0" for k in range(60)])
def read_in() -> str: return f"{j} {work(6) * 0}"
out = []
for k in range(40):
    for j in range(k % 3 + 1): h = work(j)
    out.append(read_in())
print("inner", out == [f"{k % 3} 0" for k in range(40)])
def outside() -> list[str]:
    res: list[str] = []
    for m in range(60):
        v = work(m) * 0 + m
        f = lambda: f"{v} {m} {work(7) * 0}"
        res.append(f())
    return res
print("closure", outside() == [f"{k} {k} 0" for k in range(60)])
