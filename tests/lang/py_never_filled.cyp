# Containers that nothing is ever put into: asking them for an element is an error while the program runs, not while it is compiled
import queue, asyncio, collections, heapq, random, itertools, functools, statistics
from collections import deque, OrderedDict, defaultdict, Counter
def tell(f):
    try: print("got", f())
    except IndexError as e: print("IndexError")
    except Exception as e: print(type(e).__name__, e)
for q in [queue.Queue(), queue.LifoQueue(), queue.PriorityQueue()]:
    try: q.get(False)
    except queue.Empty: print("empty", q.qsize(), q.empty())
try: queue.SimpleQueue().get_nowait()
except queue.Empty as e: print("empty", e)
q = queue.Queue(maxsize=2)
try: x = q.get(timeout=0.01)
except queue.Empty: print("empty in time")
try:
    y = q.get(block=False)
    print("got", y)
except queue.Empty: print("nothing to show")
def drain(q):
    n = 0
    while True:
        try: item = q.get_nowait()
        except queue.Empty: return n
        n += 1
print(drain(queue.Queue()), drain(queue.LifoQueue()))
async def main():
    a = asyncio.Queue()
    try: a.get_nowait()
    except asyncio.QueueEmpty: print("no element")
    b = asyncio.PriorityQueue()
    try: print(b.get_nowait())
    except asyncio.QueueEmpty: print("no element")
    try: await asyncio.wait_for(asyncio.Queue().get(), 0.01)
    except asyncio.TimeoutError: print("too late")
asyncio.run(main())
d = deque()
tell(lambda: d.pop())
tell(lambda: d.popleft())
tell(lambda: d[0])
tell(lambda: deque().pop())
e = []
tell(lambda: e.pop())
tell(lambda: e[0])
tell(lambda: e[-1])
tell(lambda: [].pop())
tell(lambda: max(e))
tell(lambda: heapq.heappop(e))
s = set()
tell(lambda: s.pop())
m = {}
tell(lambda: m["a"])
tell(lambda: m.pop("a"))
tell(lambda: m.popitem())
print(m.get("a"), m.get("a", 5), list(m.values()), e[:1], next(iter(e), None))
o = OrderedDict()
tell(lambda: o.popitem())
tell(lambda: Counter().most_common(1)[0])
def first(xs): return xs[0]
tell(lambda: first([]))
class Stack:
    def __init__(self): self.items = []
    def push(self, x): self.items.append(x)
    def pop(self): return self.items.pop()
    def top(self): return self.items[-1]
    def size(self): return len(self.items)
k = Stack()
tell(lambda: k.pop())
tell(k.top)
print(k.size())
def last():
    seen = []
    for x in []: seen.append(x)
    return seen[-1]
tell(last)
tell(lambda: functools.reduce(lambda a, b: a + b, []))
print(list(itertools.chain([], [])), sum([]), sorted([]), list(reversed([])), [x for x in []], len([]))
