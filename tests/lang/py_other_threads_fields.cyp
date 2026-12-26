# Lists in fields may live inside of their object. While a loop or an expression that uses such a list waits, another thread may give the field a new one: the loop goes on with
# the old list, as in Python.
import asyncio, queue, threading, time
class Box:
    def __init__(self):
        self.items = [3, 1, 4, 1, 5, 9, 2, 6]
        self.names = ["one", "two", "a name that is longer than fifteen bytes"]
box = Box()
ask: queue.Queue[int] = queue.Queue()
done: queue.Queue[int] = queue.Queue()
def replace():
    shelf.items = [7]
    box.items = [11, 5, 16]
    box.names = ["x"]
def other():
    while ask.get():
        replace()
        done.put(1)
def step():
    ask.put(1)
    done.get()
def hold(v: int) -> int:
    step()
    return v
def forward() -> list[int]:
    out: list[int] = []
    for x in box.items:
        if len(out) == 2: step()
        out.append(x)
    return out
def backward() -> list[int]:
    out: list[int] = []
    for x in reversed(box.items):
        if len(out) == 2: step()
        out.append(x)
    return out
def numbered() -> list[int]:
    out: list[int] = []
    for i, x in enumerate(box.items):
        if i == 1: step()
        out.append(i * 100 + x)
    return out
def both() -> list[str]:
    out: list[str] = []
    for x, s in zip(box.items, box.names):
        step()
        out.append(f"{x} {s}")
    return out
def names() -> str:
    t = ""
    for s in box.names:
        step()
        t += s + ","
    return t
def part() -> list[int]:
    out: list[int] = []
    for x in box.items[1:6]:
        step()
        out.append(x)
    return out
def in_expressions() -> str:
    global box
    a = box.items[0] + hold(100) + box.items[0]
    box = Box()
    b = len(box.items) * 10 + hold(0) + len(box.items)
    box = Box()
    c = [box.items[1], hold(7), box.items[1]]
    box = Box()
    return f"{a} {b} {c} {sum(box.items) - hold(1) - sum(box.items)}"
class Shelf:                    # a variable gets the list of this one
    def __init__(self): self.items = [1, 2, 3]
shelf = Shelf()
def kept() -> list[int]:
    a = shelf.items
    step()
    return a + shelf.items
t = threading.Thread(target=other)
t.start()
for f in (forward, backward, numbered, part):
    box = Box()
    print(f(), box.items)
box = Box()
print(both(), box.names)
box = Box()
print(names(), box.names)
box = Box()
print(in_expressions(), box.items)
print(kept())
ask.put(0)
t.join()

# the same with coroutines, and with a thread that only sleeps
class Room:
    def __init__(self, n: int): self.guests = list(range(n))
async def walk(r: Room) -> int:
    t = 0
    for g in r.guests:
        await asyncio.sleep(0)
        t += g
    return t
async def swap(r: Room, n: int):
    for i in range(n):
        await asyncio.sleep(0)
        r.guests = [i]
async def main():
    r = Room(10)
    print((await asyncio.gather(walk(r), swap(r, 5), walk(r)))[0], r.guests)
asyncio.run(main())
room = Room(6)
turn = [0]
def empty():
    while turn[0] == 0: time.sleep(0)
    room.guests = [100]
    turn[0] = 2
def sleepy() -> int:
    t = 0
    for g in reversed(room.guests):
        if turn[0] == 0: turn[0] = 1
        while turn[0] != 2: time.sleep(0)
        t = t * 10 + g
    return t
e = threading.Thread(target=empty)
e.start()
print(sleepy(), room.guests)
e.join()
