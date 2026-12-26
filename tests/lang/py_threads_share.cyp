# Several threads change the same objects at the same time. In the modules threading, queue, asyncio and concurrent.futures they share everything, as in Python, and nothing is
# lost or damaged: one thread runs until it waits.
import asyncio, queue, threading, time
from concurrent.futures import ThreadPoolExecutor
class Counter:
    def __init__(self):
        self.n = 0
        self.names: list[str] = []
        self.best = -1
        self.by: dict[str, int] = {}
        self.parts: list[list[int]] = [[], [], []]
    def add(self, k: int):
        self.n += 1
        self.by[f"key {k % 5}"] = self.by.get(f"key {k % 5}", 0) + 1
        self.names.append(f"name {k} that is longer than fifteen bytes")
        self.parts[k % 3].append(k)
        if k > self.best: self.best = k
shared: list[int] = []
seen: set[int] = set()
table: dict[int, list[str]] = {}
total = 0
c = Counter()
lock = threading.Lock()
def work(k: int):
    global total
    mine: list[int] = []
    for i in range(300):
        v = k * 1000 + i
        shared.append(v)
        mine.append(v)
        if i % 50 == k % 50: time.sleep(0)
        seen.add(v)
        with lock:
            total += 1
            c.add(v)
        table.setdefault(i % 7, []).append(str(v))
        if i % 97 == 0: time.sleep(0.0001)
    assert mine == [k * 1000 + i for i in range(300)]
def check(what: str):
    print(what, len(shared), sum(shared), len(seen), total, c.n, len(c.names), c.best, sorted(c.by.items()), [len(p) for p in c.parts], sum([sum(p) for p in c.parts]), sorted([(k, len(v)) for k, v in table.items()]))
    for k in range(8):          # every thread's own elements are there once, in its own order
        assert [x for x in shared if x // 1000 == k] == [k * 1000 + i for i in range(300)]
def reset():
    global total, c
    shared.clear()
    seen.clear()
    table.clear()
    total = 0
    c = Counter()
ts = [threading.Thread(target=work, args=(k,)) for k in range(8)]
for t in ts: t.start()
for t in ts: t.join()
check("threads")
reset()
with ThreadPoolExecutor(4) as ex: list(ex.map(work, range(8)))
check("executor")
reset()
async def job(k: int):
    global total
    for i in range(300):
        v = k * 1000 + i
        shared.append(v)
        if i % 7 == k: await asyncio.sleep(0)
        seen.add(v)
        total += 1
        c.add(v)
        table.setdefault(i % 7, []).append(str(v))
async def all_jobs(): await asyncio.gather(*[job(k) for k in range(8)])
asyncio.run(all_jobs())
check("asyncio")
q: queue.Queue[list[int]] = queue.Queue(3)
def send(k: int):
    a = [k]
    for i in range(50):
        a.append(i)
        q.put(a)                # always the same list: whoever gets it sees what it has become
got: list[int] = []
def receive():
    for i in range(150): got.append(len(q.get()))
r = threading.Thread(target=receive)
r.start()
ts = [threading.Thread(target=send, args=(k,)) for k in range(3)]
for t in ts: t.start()
for t in ts: t.join()
r.join()
print(len(got), max(got), min(got) >= 2)
