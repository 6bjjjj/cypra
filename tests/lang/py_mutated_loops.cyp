# A container that changes while it is looped over raises, also when the change happens at the last element, and also when its length is the same again.
from collections import deque, defaultdict, Counter
def tell(name: str, f):
    try: print(name, f())
    except RuntimeError as e: print(name, "RuntimeError", e)
def last() -> list[int]:
    q = deque([1])
    for x in q: q.popleft()
    return list(q)
def longer() -> list[int]:
    q = deque([1, 2])
    for x in q: q.append(5)
    return list(q)
def turned() -> list[int]:
    q = deque([1, 2, 3])
    for x in q: q.rotate(1)
    return list(q)
def round_trip() -> list[int]:
    q = deque(range(8))
    for x in q:
        for i in range(8): q.append(q.popleft())
    return list(q)
def same_length() -> list[int]:
    q = deque([1, 2, 3])
    for x in q:
        q.append(9)
        q.pop()
    return list(q)
def in_front() -> list[int]:
    q = deque([1, 2, 3])
    for x in q:
        q.popleft()
        q.appendleft(7)
    return list(q)
def cleared() -> list[int]:
    q = deque([1, 2, 3])
    for x in q: q.clear()
    return list(q)
def stored() -> list[int]:
    q = deque([1, 2, 3])
    for x in q: q[0] = 5
    q.reverse()
    return list(q)
def left() -> list[int]:
    q = deque([1, 2, 3])
    for x in q:
        q.append(x)
        break
    return list(q)
def table() -> str:
    d = {1: 2}
    for k in d: del d[k]
    return str(d)
def numbers() -> str:
    s = {1}
    for x in s: s.discard(x)
    return str(s)
def counted() -> str:
    c = Counter("a")
    for x in c: c["b"] += 1
    return str(c)
def made() -> str:
    d: defaultdict[int, int] = defaultdict(int)
    d[1] = 1
    for k in d: d[k + 1] += 1
    return str(d)
tell("last", last)
tell("longer", longer)
tell("turned", turned)
tell("round trip", round_trip)
tell("same length", same_length)
tell("in front", in_front)
tell("cleared", cleared)
tell("stored", stored)
tell("left", left)
tell("table", table)
tell("numbers", numbers)
tell("counted", counted)
tell("made", made)
