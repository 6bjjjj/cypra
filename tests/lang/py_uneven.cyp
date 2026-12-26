for x in (1, "a", 2.5):
    print(x)
for x in [1, "a", None, [1, 2]]:
    print(x, end=" ")
print()
rows = [("a", 1), ("b", 2)]
for col in zip(*rows):
    print(col)
names, nums = zip(*rows)
print(names, sum(nums))
for name, val in [("x", 1), ("y", "two"), ("z", 3.5)]:
    print(name, val)
t = (1, "a")
for v in t:
    print(v)
print([str(v) for v in (1, "b", 2.5)])
print(type(3) == int, type("a") is str, type(3.5).__name__, isinstance(3, (int, float)))
d = {"a": 1, "b": [1, 2], "c": "x"}
for k in d:
    print(k, d[k])
def show(*args):
    for a in args:
        print("arg", a)
show(1, "b", 3.5)
print(max(1, 2.5), min([3, 1.5]), sum([1, 2.5]))
for x in (1, "a", 2.5, None):
    if x == 1:
        continue
    if isinstance(x, float):
        print("float")
        break
    print("got", x)
else:
    print("no break")
def kinds():
    out = []
    for v in (1, "a", [1, 2]):
        out.append(str(v) + "!")
        if isinstance(v, str):
            out.append("text")
    for f in (abs, len):
        out.append(f.__name__)
    for name, val in (("a", 1), ("b", 2.5)):
        out.append(f"{name}={val}")
    return out
print(kinds())
def first_text():
    for v in (3, "x", 4.5):
        if isinstance(v, str):
            return v
    return "none"
print(first_text())
for i, x in enumerate((1, 2, 3)):
    print(i, x, end=" ")
print()
for x in (1, 2.5):
    print(x * 2)
