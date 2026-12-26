# A list that changes while a loop walks it backwards
xs = [1, 2, 3, 4, 5, 6]
for x in reversed(xs):
    print(x, end=" ")
    xs.pop(0)
    xs.pop()
print()
ys = [1, 2, 3]
n = 0
for y in reversed(ys):
    n += 1
    if n < 10: ys.append(y)
print(n, ys)
zs = [1, 2, 3, 4]
for i, z in enumerate(reversed(zs)):
    zs.clear()
    print(i, z)
