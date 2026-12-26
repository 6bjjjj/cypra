# While a loop runs, the garbage collector must find the lists that the loop only reaches by the address of their elements.
class Node:
    def __init__(self, name: str, kids: list[str]):
        self.name = name
        self.kids = kids
def names(n: int, k: int) -> list[str]: return [str(i * 7919 % 1009) * k for i in range(n)]
def table(n: int, m: int) -> list[list[int]]: return [[i * 31 + j for j in range(m)] for i in range(n)]
def waste(n: int) -> int:
    parts = []
    for i in range(n): parts.append(str(i) * 5)
    return len("".join(parts))
def walk(n: int) -> int:
    s = 0
    for x in names(n, 3): s += waste(20) + len(x) + ord(x[0])
    return s
def numbered(n: int) -> int:
    s = 0
    for i, x in enumerate(names(n, 2)): s += waste(15) * i + ord(x[-1])
    return s
def pairs(n: int) -> int:
    s = 0
    for x, y in zip(names(n, 2), names(n + 3, 1)): s += waste(12) + ord(x[0]) * ord(y[0])
    return s
def by_index(n: int) -> int:
    xs, s = names(n, 2), 0
    for i in range(len(xs)):
        s += waste(10)
        s += ord(xs[i][0]) * (i + 1)
    return s
def backwards(n: int) -> int:
    xs, s = names(n, 2), 0
    for i in range(len(xs) - 1, 0, -1):
        s += waste(10) + ord(xs[i][0]) - ord(xs[i - 1][0])
    return s
def rows(n: int, m: int) -> int:
    g, s = table(n, m), 0
    for i in range(1, n):
        for j in range(1, m):
            s += waste(3)
            s += g[i][j] * 3 - g[i - 1][j] - g[i][j - 1]
    return s
def nested(n: int) -> int:
    s = 0
    for row in table(n, 9):
        for x in row: s += waste(4) + x
    return s
def fields(n: int) -> int:
    s = 0
    for node in [Node(x, names(5, 1)) for x in names(n, 1)]:
        for i, k in enumerate(node.kids): s += waste(5) + ord(k[0]) * i + len(node.name)
    return s
def leaves(n: int) -> int:
    xs, s = names(n, 2), 0
    for i in range(n):
        s += waste(10) + ord(xs[i][0])
        if s > 100000: return s + len(f"{waste(5)}{xs[i]}")
    return s
def while_loop(n: int) -> int:
    xs, i, s = names(n, 2), 0, 0
    while i < len(xs) and xs[i] != "none":
        s += waste(9) + ord(xs[i][0])
        i += 1
    return s
def collects(n: int) -> list[str]:
    xs, out = names(n, 2), []
    for i in range(1, len(xs)):
        out.append(xs[i - 1] + xs[i])
        out.append(str(waste(3)))
    return out
def main():
    print(walk(300), numbered(300), pairs(200), by_index(400), backwards(400))
    print(rows(20, 30), nested(60), fields(60), leaves(300), leaves(2000), while_loop(300))
    c = collects(300)
    print(len(c), c[:4], c[-2:], sum(len(x) for x in c))
main()
