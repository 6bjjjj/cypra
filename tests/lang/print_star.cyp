print(*[1, 2, 3])
print("a", *["b", "c"], 4, sep="-", end="!\n")
print(*[])
def f(x):
    x = str(x)
    return x + "!"
def g(x: str) -> int:
    x = int(x)
    return x + 1
def h(xs):
    xs = [x * 2 for x in xs]
    n = 0
    for x in xs: n += x
    return n
print(f(5), g("41"), h([1, 2]))
log: list[str] = []
def t(s, v):
    log.append(s + str(v))
    return v
d = {t("k", i): t("v", i) for i in range(2)}
print(log, d)
r = [1, 2]
r = [(1, 2)]
print(r)
