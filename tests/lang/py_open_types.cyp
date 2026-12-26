# Generic classes whose type is settled late or, without virtual calls, never
import queue, asyncio
from collections import deque, OrderedDict, defaultdict
class Box[T]:
    items: list[T]
    def __init__(self): self.items = []
    def size(self) -> int: return len(self.items)
    def empty(self) -> bool: return self.size() == 0
class Small[T](Box[T]):
    def size(self) -> int: return len(self.items) + 100
class Base:
    def name(self) -> str: return "base"
class Gen[T](Base):
    items: list[T]
    def __init__(self): self.items = []
    def name(self) -> str: return f"gen {len(self.items)}"
def tell(b: Base) -> str: return b.name()
g = Gen()
print(tell(g), tell(Base()))
g.items.append(3)                  # only here the type is known
print(tell(g), g.items)
b = Box()
print(b.empty(), b.size())
s = Small()
print(s.empty(), s.size())
for x in ["a", "b"]:
    b.items.append(x)
    s.items.append(2.5)
print(b.empty(), b.size(), b.items, s.empty(), s.size(), s.items)
q = queue.SimpleQueue()
print(q.empty(), q.qsize())
q.put("x")
print(q.empty(), q.get())
p = queue.PriorityQueue()          # another queue: that the first one has texts says nothing about it
print(p.qsize(), p.full(), p.empty())
p.put(3)
p.put(1)
print(p.get(), p.qsize())
# never settled: such a class was missing in the tables of virtual calls ("base base", a RecursionError, an access violation)
print(tell(Gen()), tell(Base()), [x.name() for x in [Base(), Gen(), Gen()]])
print(Box().empty(), Box().size(), Small().empty(), Small().size())
print(queue.SimpleQueue().empty(), queue.Queue().empty(), queue.LifoQueue(3).full(), queue.PriorityQueue().qsize())
try: queue.Queue[int]().get(False)
except queue.Empty: print("nothing there")
# and its own __repr__, __eq__, __hash__ and __len__ were forgotten
class Own[T]:
    items: list[T]
    def __init__(self): self.items = []
    def __repr__(self) -> str: return f"own with {len(self.items)}"
    def __eq__(self, o) -> bool: return True
    def __hash__(self) -> int: return 5
    def __len__(self) -> int: return len(self.items) + 7
print(Own(), str(Own()), f"{Own()}", [Own(), Own()], (Own(), 1), {1: Own()})
print(Own() == Own(), Own() != Own(), len(Own()), len({Own(): 1, Own(): 2}), Own() in [Own()], len({Own(), Own()}))
print(deque(), len(deque()), deque() == deque(), deque(maxlen=3), [deque()], OrderedDict(), defaultdict(list), type(Box()).__name__)
# a version of a method settles the type itself
class Late[T](Base):
    items: list[T]
    def __init__(self): self.items = []
    def name(self) -> str:
        self.items.append("x")
        return f"late {self.items}"
# a version uses values that never exist
class Sum[T](Base):
    items: list[T]
    first: T | None
    def __init__(self):
        self.items = []
        self.first = None
    def name(self) -> str:
        for x in self.items: print(x + 1)
        return f"sum {len(self.items)} {self.first} {self.first is None} {isinstance(self.first, int)}"
class Both[T](Late[T]):
    def name(self) -> str: return "both " + super().name()
print(tell(Late()), tell(Sum()), tell(Both()), tell(Base()))
class Plain[T]:                    # no other version of a method that could be meant
    items: list[T]
    def __init__(self): self.items = []
    def size(self) -> int: return len(self.items)
    def empty(self) -> bool: return self.size() == 0
print(Plain().empty(), Plain().size())
async def f() -> bool:
    a = asyncio.Queue()
    e = a.empty()
    await a.put(4)
    return e and await a.get() == 4
print(asyncio.run(f()), asyncio.Queue().empty(), asyncio.LifoQueue().qsize())
# queues say what they are, whether something was put into them or not
for text in [str(queue.Queue()), repr(queue.LifoQueue(3)), f"{queue.PriorityQueue()}", str(queue.SimpleQueue()), repr(asyncio.Queue(3))]: print(text.split(" at 0x")[0])
async def shown():
    a, b = asyncio.Queue(3), asyncio.PriorityQueue()
    print(a, asyncio.LifoQueue())
    for x in (3, 1, 2):
        await a.put(x)
        await b.put(x)
    print(a, b, repr(a).split(" maxsize")[1], str(p).split(" at ")[0])
asyncio.run(shown())
