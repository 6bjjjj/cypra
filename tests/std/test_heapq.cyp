import heapq

def err(f) -> str:
    try: f()
    except Exception as e: return f"{type(e)}: {e}"
    return "nothing raised"

test "push and pop":
    h: list[int] = []
    for x in [5, 2, 8, 1, 9, 3, 2]: heapq.heappush(h, x)
    assert h == [1, 2, 2, 5, 9, 8, 3] and h[0] == 1
    assert [heapq.heappop(h) for _ in range(7)] == [1, 2, 2, 3, 5, 8, 9]
    assert err(lambda: heapq.heappop(h)) == "IndexError: index out of range" and err(lambda: heapq.heapreplace(h, 1)) == "IndexError: index out of range"
    assert heapq.heappushpop(h, 4) == 4 and h == []

test "heapify, replace, pushpop":
    h = [9, 8, 7, 6, 5, 4, 3, 2, 1, 0]
    heapq.heapify(h)
    assert h == [0, 1, 3, 2, 5, 4, 7, 9, 6, 8]
    assert heapq.heapreplace(h, 10) == 0 and heapq.heappushpop(h, -1) == -1 and heapq.heappushpop(h, 50) == 1
    assert h == [2, 5, 3, 6, 8, 4, 7, 9, 10, 50]
    jobs = [(3, "c"), (1, "z"), (1, "a")]
    heapq.heapify(jobs)
    heapq.heappush(jobs, (0, "first"))
    assert heapq.heappop(jobs) == (0, "first") and heapq.heappop(jobs) == (1, "a")

class Task:
    rank: float
    name: str
    def __lt__(self, o: Task) -> bool: return self.rank < o.rank
test "elements with __lt__":
    h: list[Task] = []
    for i, w in enumerate(["low", "high", "mid"]): heapq.heappush(h, Task([3, 1, 2][i], w))
    assert [heapq.heappop(h).name for _ in range(3)] == ["high", "mid", "low"]
    assert [t.name for t in heapq.nlargest(2, [Task(1, "a"), Task(5, "b"), Task(5, "c")])] == ["b", "c"]

test "nlargest, nsmallest":
    xs = [(i * 7919) % 1009 for i in range(1009)]
    for n in [0, 1, 2, 10, 500, 1009, 2000]:
        assert heapq.nsmallest(n, xs) == sorted(xs)[:n] and heapq.nlargest(n, xs) == sorted(xs, reverse=True)[:n]
    assert heapq.nsmallest(-1, xs) == []
    pairs = [((i * 31) % 10, i) for i in range(500)]
    assert heapq.nsmallest(70, pairs, key=lambda p: p[0]) == sorted(pairs, key=lambda p: p[0])[:70]
    assert heapq.nlargest(70, pairs, key=lambda p: p[0]) == sorted(pairs, key=lambda p: p[0], reverse=True)[:70]
    assert heapq.nsmallest(2, ["pear", "fig", "kiwi", "yam"], key=len) == ["fig", "yam"]

test "merge":
    assert list(heapq.merge([1, 4, 7], [2, 4, 9], [0][:0], [0])) == [0, 1, 2, 4, 4, 7, 9]
    assert list(heapq.merge(["a", "d"], ["b"])) == ["a", "b", "d"] and list(heapq.merge([3, 5])) == [3, 5]
    assert list(heapq.merge([7, 4, 1], [9, 4], reverse=True)) == [9, 7, 4, 4, 1] and list(heapq.merge(["a", "ccc"], ["b", "dd"], key=len)) == ["a", "b", "dd", "ccc"]
    assert [(k, len(v)) for k, v in heapq.merge([(3, "xx"), (1, "y")], [(3, "")], key=lambda p: p[0], reverse=True)] == [(3, 2), (3, 0), (1, 1)]
    parts = [[(i * k) % 97 for i in range(50)] for k in range(1, 9)]
    for p in parts: p.sort()
    whole: list[int] = []
    for p in parts: whole.extend(p)
    assert list(heapq.merge(*parts)) == sorted(whole)

test "random operations keep the heap property":
    x = 1
    h: list[int] = []
    model: list[int] = []
    for step in range(3000):
        x = (x * 1103515245 + 12345) % 2147483648
        v = x >> 12
        if v % 3 != 0 or not h:
            heapq.heappush(h, v)
            model.append(v)
        else:
            m = min(model)
            model.remove(m)
            assert heapq.heappop(h) == m
        assert all(h[(i - 1) // 2] <= h[i] for i in range(1, len(h)))
    assert sorted(h) == sorted(model)
