# A variable that holds a list first and a tuple later, or the other way round, holds what was assigned
def f(n: int) -> None:
    x = []
    print(x, x == [])
    x = tuple(range(n))
    print(x, x == (0, 1, 2), x == tuple([0, 1, 2]))
    x = [5]
    x.append(6)
    print(x)
    y = tuple([1, 2] * n)
    print(y)
    y = [a + 1 for a in y]
    y.append(0)
    print(y)
f(3)
z = []
print(z)
z = tuple(range(3))
print(z, len(z))
z = list(z)
z.append(9)
print(z)
