# Other threads run whenever one waits: during time.sleep(), queue.get(), await ... What a loop has looked at before may be another thing afterwards.
import asyncio, queue, threading, time
n = 7
words = ["a"] * 4
class Part:
    def __init__(self, x: int): self.x = x
class Box:
    def __init__(self):
        self.items = [5] * 60
        self.k = 3
        self.part: Part | None = Part(1)
        self.grid = [[1] * 8 for _ in range(8)]
        self.table = {i: i for i in range(20)}
        self.name = "first"
box = Box()
xs = list(range(1000, 1060))
# The turns are handed over strictly, so there is one result on every machine: whoever looks sets `turn` and sleeps until the other thread has had its turn. It changes something
# in every third one, six times.
turn = [0]
def pause():
    turn[0] = 1
    while turn[0]: time.sleep(0)
def with_other(change, look):
    global n
    n = 7
    box.__init__()
    xs[:] = range(1000, 1060)
    def run():
        k = 0
        while turn[0] != 2:
            if turn[0] == 1:
                k += 1
                if k % 3 == 0 and k <= 18: change(k // 3 - 1)
                turn[0] = 0
            time.sleep(0)
    turn[0] = 0
    t = threading.Thread(target=run)
    t.start()
    r = look()
    turn[0] = 2
    t.join()
    print(r)
def count_up(i: int):
    global n
    n += 1
    box.k += 1
def shrink(i: int):
    for _ in range(9): box.items.pop()
def grow(i: int):
    for j in range(30): box.items.append(i)
def replace(i: int): box.items = [i] * (10 - i)
def none(i: int): box.part = None if i % 2 == 0 else Part(i)
def small_grid(i: int): box.grid[i].clear()
def change_view(i: int): xs[-1 - i] = -7
def rename(i: int): box.name = f"name {i} that is longer than fifteen bytes"
def drop(i: int): del box.table[i * 3]
def divisor() -> str:
    out: list[int] = []
    for i in range(40):
        turn[0] = 1
        while turn[0]: time.sleep(0)
        out.append(1000 % n + 1000 // box.k)
    return f"{out[0]} {out[-1]} {len(set(out)) > 3}"
def divisor_in_function() -> str:
    out = [0] * 40
    for i in range(40):
        pause()
        out[i] = 12345 % n
    return f"{out[0]} {out[39]}"
def by_index() -> str:
    t = 0
    try:
        for i in range(60):
            turn[0] = 1
            while turn[0]: time.sleep(0)
            t += box.items[i]
    except IndexError: return "IndexError"
    return str(t)
def by_length() -> str:
    m, c = 0, 0
    while c < 40:
        m = max(m, 100 // max(len(box.items), 1))
        turn[0] = 1
        while turn[0]: time.sleep(0)
        c += 1
    return str(m)
def walk() -> str:
    c = 0
    for x in box.items:
        pause()
        c += 1
    return "more" if c > 60 else "less" if c < 60 else "as many"
def view() -> str:
    t = 0
    for x in xs[10:]:
        turn[0] = 1
        while turn[0]: time.sleep(0)
        t += x
    return str(t)
def two() -> str:
    t = 0
    try:
        for r in range(8):
            for c in range(8):
                turn[0] = 1
                while turn[0]: time.sleep(0)
                t += box.grid[r][c]
    except IndexError: return "IndexError"
    return str(t)
def optional() -> str:
    seen: set[str] = set()
    for i in range(30):
        if box.part is not None:
            turn[0] = 1
            while turn[0]: time.sleep(0)
            try: seen.add(str(box.part.x > 0))
            except Exception: seen.add("gone")
    return " ".join(sorted(seen))
def text() -> str:
    seen: list[str] = []
    for i in range(40):
        if box.name not in seen: seen.append(box.name)
        turn[0] = 1
        while turn[0]: time.sleep(0)
    return f"{len(seen) > 3} {seen[-1]}"
def table() -> str:
    c = 0
    try:
        for k, v in box.table.items():
            turn[0] = 1
            while turn[0]: time.sleep(0)
            c += v
    except RuntimeError as e: return str(e)
    return str(c)
with_other(count_up, divisor)
with_other(count_up, divisor_in_function)
with_other(shrink, by_index)
with_other(shrink, by_length)
with_other(shrink, walk)
with_other(grow, walk)
with_other(replace, by_index)
with_other(change_view, view)
with_other(small_grid, two)
with_other(none, optional)
with_other(rename, text)
with_other(drop, table)

def waiting():
    q: queue.Queue[int] = queue.Queue(1)
    ys = [1] * 30
    def feed():
        global n
        for i in range(20):
            n = i + 3
            q.put(i)
            if ys: ys.pop()
    t = threading.Thread(target=feed)
    t.start()
    out: list[int] = []
    for i in range(20):
        q.get()
        out.append(1000 % n - len(ys))
    t.join()
    print(out == sorted(out, key=lambda x: 0), len(ys), max(out) < 23, min(out) > -31)
waiting()

async def bump():
    global n
    for i in range(10):
        await asyncio.sleep(0)
        n += 1
        if box.items: box.items.pop()
async def main():
    global n
    n = 7
    box.items = [1] * 12
    t = asyncio.create_task(bump())
    out: list[int] = []
    for i in range(12):
        await asyncio.sleep(0)
        out.append(1000 % n * 100 + len(box.items))
    await t
    print(out)
asyncio.run(main())
def words_of(make) -> str:
    try: make()
    except RuntimeError as e: return str(e)
    return "nothing"
def fewer():
    d = {i: i for i in range(5)}
    for k in d: del d[k]
def others():
    d = {i: i for i in range(5)}
    for k in d:
        del d[k]
        d[k + 100] = 1
def more():
    s = {1, 2, 3}
    for k in s: s.add(k + 10)
print(words_of(fewer), words_of(others), words_of(more), sep=", ")
