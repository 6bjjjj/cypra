from collections import deque, Counter, defaultdict, OrderedDict

def err(f) -> str:
    try: f()
    except Exception as e: return f"{type(e)}: {e}"
    return "nothing raised"

test "deque: both ends":
    d = deque([1, 2, 3])
    d.append(4)
    d.appendleft(0)
    assert len(d) == 5 and str(d) == "deque([0, 1, 2, 3, 4])"
    assert d.pop() == 4 and d.popleft() == 0 and d.to_list() == [1, 2, 3]
    d.extend(range(10, 12))
    d.extendleft([7, 8])
    assert list(d) == [8, 7, 1, 2, 3, 10, 11]
    d.extend(d)
    assert len(d) == 14 and d[7] == 8
    d.clear()
    assert not d and len(d) == 0 and str(d) == "deque([])"
    assert err(lambda: d.pop()) == "IndexError: pop from an empty deque" and err(lambda: d.popleft()) == "IndexError: pop from an empty deque"
    words = deque[str]()
    words.extend("héy")
    assert words == deque(["h", "é", "y"]) and words != deque(["h"])

test "deque: maxlen":
    d = deque([1, 2, 3, 4], maxlen=3)
    assert d.to_list() == [2, 3, 4] and d.maxlen == 3
    d.append(5)
    d.appendleft(9)
    assert repr(d) == "deque([9, 3, 4], maxlen=3)"
    assert err(lambda: d.insert(1, 0)) == "IndexError: deque already at its maximum size"
    z = deque([1], maxlen=0)
    z.append(3)
    z.appendleft(3)
    assert len(z) == 0 and z.copy().maxlen == 0
    assert err(lambda: deque([1], maxlen=-1)) == "ValueError: maxlen must be non-negative"
    assert deque([1]).maxlen is None

test "deque: indexing and editing":
    d = deque(list(range(10)))
    d.rotate(3)
    assert d.to_list() == [7, 8, 9, 0, 1, 2, 3, 4, 5, 6] and d[-1] == 6 and d[0] == 7
    d.rotate(-13)
    assert d.to_list() == list(range(10))
    d[2] = 20
    del d[0]
    del d[-1]
    d.insert(1, 50)
    d.insert(-1, 60)
    d.insert(100, 70)
    d.insert(-100, 80)
    assert d.to_list() == [80, 1, 50, 20, 3, 4, 5, 6, 7, 60, 8, 70]
    d.remove(20)
    d.reverse()
    assert d.to_list() == [70, 8, 60, 7, 6, 5, 4, 3, 50, 1, 80]
    assert d.index(60) == 2 and d.count(5) == 1 and 50 in d and 51 not in d and d.index(5, 3, -2) == 5
    assert err(lambda: d[11]) == "IndexError: deque index out of range" and err(lambda: d[-12]) == "IndexError: deque index out of range"
    assert err(lambda: d.index(999)) == "ValueError: 999 is not in deque" and err(lambda: d.remove(999)) == "ValueError: 999 is not in deque"
    assert [x for x in reversed(d)] == d.to_list()[::-1] and (deque([1]) + deque([2])).to_list() == [1, 2]

test "deque: iteration notices changes":
    d = deque([1, 2, 3])
    def grow():
        for x in d: d.append(x)
    assert err(grow) == "RuntimeError: deque mutated during iteration"

test "deque: against a list model":
    x = 12345
    d = deque[int]()
    m: list[int] = []
    for step in range(20000):
        x = (x * 1103515245 + 12345) % 2147483648
        r = x >> 8
        op = r % 11
        v = r // 11 % 1000
        if op < 3 or not m:
            d.append(v)
            m.append(v)
        elif op < 5:
            d.appendleft(v)
            m.insert(0, v)
        elif op == 5: assert d.pop() == m.pop()
        elif op == 6: assert d.popleft() == m.pop(0)
        elif op == 7:
            k = v % len(m)
            d.rotate(k)
            m = m[len(m) - k:] + m[:len(m) - k]
        elif op == 8:
            d.insert(v % (len(m) + 1), v)
            m.insert(v % (len(m) + 1), v)
        elif op == 9:
            del d[v % len(m)]
            del m[v % len(m)]
        elif len(m) > 60:
            for _ in range(55): assert d.popleft() == m.pop(0)
        assert len(d) == len(m) and d[-1 if m else 0] == m[-1] if m else not d
        if step % 97 == 0: assert d.to_list() == m and list(d) == m
    assert d.to_list() == m

test "Counter":
    c = Counter("to be or not to be".split())
    assert c["to"] == 2 and c["zebra"] == 0 and "zebra" not in c and len(c) == 4 and c.total() == 6
    assert c.most_common(2) == [("to", 2), ("be", 2)] and c.most_common(0) == [] and len(c.most_common()) == 4
    assert str(c) == "Counter({'to': 2, 'be': 2, 'or': 1, 'not': 1})" and str(Counter[int]()) == "Counter()"
    c.update(["be"])
    c.update({"or": 5})
    c.subtract(["not", "not"])
    assert c.items() == [("to", 2), ("be", 3), ("or", 6), ("not", -1)] and c.keys() == ["to", "be", "or", "not"] and c.values() == [2, 3, 6, -1]
    letters = Counter[str]()
    letters.update("hello")
    letters["h"] += 2
    del letters["o"]
    del letters["o"]
    assert list(letters.elements()) == ["h", "h", "h", "e", "l", "l"] and [k for k in letters] == ["h", "e", "l"]
    assert letters.get("x") is None and letters["x"] == 0 and letters.get("x", 7) == 7 and letters.pop("e") == 1 and err(lambda: letters.pop("e")).startswith("KeyError")

test "Counter: arithmetic":
    a = Counter(list("aaabbc"))
    b = Counter(list("abbbd"))
    assert (a + b).to_dict() == {"a": 4, "b": 5, "c": 1, "d": 1}
    assert (a - b).to_dict() == {"a": 2, "c": 1} and (a | b).to_dict() == {"a": 3, "b": 3, "c": 1, "d": 1} and (a & b).to_dict() == {"a": 1, "b": 2}
    assert a - b <= a and not a <= b and a >= Counter(list("ab")) and a > Counter(list("ab")) and not a < a
    z = Counter(["q"])
    z["q"] = 0
    z["n"] = -2
    assert z != a and (+z).to_dict() == {} and (-z).to_dict() == {"n": 2}
    z["n"] = 0
    assert z == Counter[str]()
    e = a.copy()
    e.clear()
    assert len(e) == 0 and len(a) == 3

test "defaultdict":
    g = defaultdict[str, list[int]](lambda: [])
    for i, w in enumerate("a b a c b a".split()): g[w].append(i)
    assert g.to_dict() == {"a": [0, 2, 5], "b": [1, 4], "c": [3]} and str(g) == "defaultdict(<class 'list'>, {'a': [0, 2, 5], 'b': [1, 4], 'c': [3]})"
    assert g.get("z") is None and "z" not in g and len(g) == 3 and g["z"] == [] and "z" in g
    del g["z"]
    assert g.pop("c") == [3] and g.keys() == ["a", "b"] and err(lambda: g.pop("c")).startswith("KeyError")
    n: defaultdict[int, int] = defaultdict(lambda: 100, {1: 1})
    n[1] += 1
    n[2] += 1
    n.update({5: 6})
    n.update([(7, 8)])
    assert n.items() == [(1, 2), (2, 101), (5, 6), (7, 8)] and sum(n.values()) == 117 and sorted(n) == [1, 2, 5, 7]
    m = n.copy()
    assert m == n
    m[9] = 1
    assert m != n and m[10] == 100 and n.setdefault(1, 50) == 2
    n.clear()
    assert not n

test "OrderedDict":
    o = OrderedDict([("a", 1), ("b", 2), ("c", 3)])
    o.move_to_end("a")
    o.move_to_end("c", last=False)
    assert str(o) == "OrderedDict({'c': 3, 'b': 2, 'a': 1})" and str(OrderedDict[int, int]()) == "OrderedDict()"
    o["b"] = 20
    o["d"] = 4
    assert o.items() == [("c", 3), ("b", 20), ("a", 1), ("d", 4)] and list(o) == ["c", "b", "a", "d"] and o.values() == [3, 20, 1, 4]
    assert o.popitem() == ("d", 4) and o.popitem(last=False) == ("c", 3) and len(o) == 2 and "c" not in o
    del o["b"]
    assert o.get("b") is None and o["a"] == 1 and o.pop("a") == 1 and not o
    assert err(lambda: o.popitem()) == "KeyError: 'dictionary is empty'" and err(lambda: o["x"]).startswith("KeyError") and err(lambda: o.move_to_end("x")).startswith("KeyError")
    x = OrderedDict([(1, 1), (2, 2)])
    y = OrderedDict([(2, 2), (1, 1)])
    assert x != y and x.to_dict() == y.to_dict() and [k for k in reversed(x)] == [2, 1]
    y.move_to_end(2)
    assert x == y and x.copy() == y and x.setdefault(3, 9) == 9 and x.setdefault(3, 8) == 9

test "defaults of get and pop":
    d = defaultdict(list)
    if d.get("a") is None: d["a"].append(1)
    assert d.get("a", [9]) == [1] and d.get("b", [9]) == [9] and d.pop("b", [5]) == [5] and d.pop("b", None) is None and d.pop("a", None)! == [1] and len(d) == 0
    n = defaultdict(int)
    n["x"] += 3
    assert n.get("x", 0) + n.get("y", 10) == 13 and n.pop("y", 7) == 7 and n.pop("x") == 3 and err(lambda: n.pop("x")) == "KeyError: 'x'"
    o = OrderedDict([("a", 1), ("b", 2)])
    assert o.get("a", 5) == 1 and o.get("z", 5) == 5 and o.get("z") is None and o.pop("z", 6) == 6 and o.pop("a", 6) == 1 and o.keys() == ["b"] and err(lambda: o.pop("a")) == "KeyError: 'a'"
    c = Counter(["a"])
    assert c.pop("b", 0) == 0 and c.pop("a", 0) == 1 and err(lambda: c.pop("a")) == "KeyError: 'a'"
