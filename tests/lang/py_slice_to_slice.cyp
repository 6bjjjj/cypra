# A part of a list assigned to a part of a list: the same or another one, forwards, backwards, in steps, shorter and longer, all bounds
class Box:
    def __init__(self, v: int):
        self.v = v
        self.items = [v, v + 1, v + 2, v + 3]

def fresh(n):
    return list(range(n)), [100 + i for i in range(n)]

NONE = 99          # stands for a bound that is not there
h = 0
for n in (0, 1, 2, 5, 9):
    for a in (NONE, -n - 2, -3, -1, 0, 1, 3, n, n + 2):
        for b in (NONE, -n - 2, -2, 0, 2, 4, n, n + 3):
            for c in (NONE, -4, -1, 0, 1, 2, n + 1):
                for d in (NONE, -3, 0, 1, 3, n):
                    xs, ys = fresh(n)
                    if a == NONE and b == NONE: xs[:] = ys[::-1]
                    elif a == NONE: xs[:b] = ys[b::-1]
                    elif b == NONE: xs[a:] = ys[a:]
                    else: xs[a:b] = ys[a:b]
                    if c != NONE and d != NONE:
                        xs[c:d] = xs[d:c]
                        xs[c:d] = xs[d:c:-1]
                        xs[c:] = ys[::2]
                        ys[:d] = xs[c::-2]
                    elif c != NONE:
                        xs[:c + 1] = xs[c::-1]
                        ys[c:] = ys[:c]
                    elif d != NONE:
                        ys[d:] = ys[:d - 1:-1]
                        xs[:d] = xs[1:d + 1]
                    for v in xs: h = (h * 31 + v) % 1000000007
                    for v in ys: h = (h * 33 + v) % 1000000007
print(h)

words = ["one", "a rather long word for a text", "three", "four", "five"]
words[:3] = words[2::-1]
print(words)
words[1:2] = words[2:]
print(words, len(words))
boxes = [Box(i) for i in range(6)]
boxes[2:5] = boxes[4:1:-1]
print([b.v for b in boxes])
boxes[0].items[1:3] = boxes[5].items[::3]
print(boxes[0].items, boxes[5].items)
boxes[1:4] = boxes[:0]
print([b.v for b in boxes])
grid = [[r * 10 + c for c in range(5)] for r in range(3)]
r = 1
grid[r][1:4] = grid[r + 1][:3]
grid[r][:] = grid[r][::-1]
print(grid)
try:
    k = 0
    grid[0][1:2] = grid[1][::k]
except ValueError as e:
    print(e)
try:
    grid[7][1:2] = grid[0][:1]
except IndexError as e:
    print("IndexError")
flips = 0
perm = [3, 1, 4, 0, 2]
while perm[0] != 0:
    k = perm[0]
    perm[:k + 1] = perm[k::-1]
    flips += 1
print(flips, perm)
