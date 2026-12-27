# sorted(), list() and tuple() of a list that something else holds make a copy, however that list was found.
rows = [[3, 1, 2], [9, 8]]
def pick(i: int, extra: int = 0) -> list[int]:
    return rows[i]
def first(*a: int) -> list[int]:
    return rows[a[0]]
pair = (0, 1)
t = sorted(pick(*pair)); t.append(0)
u = sorted(pick(extra=1, i=1)); u.append(0)
print(rows, t, u)
v = list(max(rows, key=len, default=[])); v.append(1)
w = sorted(min(rows, default=[]), reverse=True); w.append(1)
print(rows, v, w)
d: dict[str, list[int]] = {}
a = tuple(d.setdefault("x", [1, 2]))
d["x"].append(3)
print(a, d)
b = sorted(d.setdefault("x", [])); b.append(9)
print(b, d)
c = list(d.get("x", rows[0])); c.append(8)
e = sorted(next((r for r in rows if len(r) == 2), rows[0])); e.append(4)
print(c, d, e, rows)
f = tuple(next(iter(rows))); rows[0].append(5)
print(f, rows)
g = sorted(rows[0] if len(rows) > 5 else rows[1]); g.append(1)
h = tuple(rows[0] or [1]); rows[0].append(6)
print(g, h, rows)
print(sorted([x * 2 for x in rows[0]]), sorted(rows[0][1:]), tuple(rows[0] + rows[1]), sorted(set(rows[0])), sorted(d["x"][:]))
k = sorted(ys := [3, 1]); ys.append(7); print(k, ys)
