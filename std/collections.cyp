# Container types beyond list, dict and set: deque, Counter, defaultdict, OrderedDict, ChainMap, and namedtuple.
#
#   from collections import deque, Counter, defaultdict
#   q = deque([1, 2, 3], maxlen=5);  q.appendleft(0);  q.pop()
#   print(Counter("to be or not to be".split()).most_common(2))
#   groups = defaultdict(list);  groups["a"].append(1)
#
# Differences from Python: an empty container that nothing is put into needs its type (`deque[int]()`, `Counter[str]()`), as does a
# parameter or field. isinstance(counter, dict) is False. A named tuple is a `struct` with an order whose elements can be read by
# number. OrderedDict exists for `move_to_end` and `popitem(last=False)` in constant time; the built-in dict keeps insertion order too.
# There are no UserDict, UserList and UserString: write a class with a field.

struct _Missing: pass

# Point = namedtuple("Point", "x y") is part of the language, like a class: the compiler replaces it.
def namedtuple(typename, field_names, defaults=None):
    raise NotImplementedError("namedtuple() needs literal names: Point = namedtuple('Point', ['x', 'y'])")

# Double-ended queue: a ring buffer, constant time at both ends and for d[i].
class deque[T]:
    # The capacity is a power of two (_mask + 1). One more slot at the end of _buf holds a filler: free slots refer to it,
    # so that the deque does not keep removed elements alive (except possibly that one).
    _buf: list[T]
    _mask: int
    _head: int
    _len: int
    _max: int
    # How often something was taken out, or put in front: with _len it shows a loop over the deque that it has changed
    _taken: int
    def __init__(self, iterable=None, maxlen: int? = None):
        if maxlen is not None and maxlen < 0: raise ValueError("maxlen must be non-negative")
        self._buf = []
        self._mask = -1
        self._head = 0
        self._len = 0
        self._max = maxlen ?? 1 << 62
        self._taken = 0
        if iterable is None: pass
        elif isinstance(iterable, list): self._load(iterable[len(iterable) - self._max:] if len(iterable) > self._max else iterable)
        else: self.extend(iterable)

    @property
    def maxlen(self) -> int?: return self._max if self._max < 1 << 62 else None

    # Replaces the contents by those of a list that respects maxlen.
    def _load(self, xs: list[T]):
        self._head = 0
        self._len = len(xs)
        if not xs:
            self._buf = []
            self._mask = -1
            return
        cap = 8
        while cap < len(xs): cap *= 2
        self._buf = xs + [xs[0]] * (cap - len(xs) + 1)
        self._mask = cap - 1
    def _grow(self, x: T):
        if self._len == 0: self._buf = [x] * 9
        else:
            xs = self.to_list()
            self._buf = xs + [xs[0]] * (len(xs) + 1)
        self._head = 0
        self._mask = len(self._buf) - 2

    def append(self, x: T):
        if self._len > self._mask: self._grow(x)
        if self._len == self._max:
            if self._len == 0: return
            self.popleft()
        self._buf[(self._head + self._len) & self._mask] = x
        self._len += 1
    def appendleft(self, x: T):
        if self._len > self._mask: self._grow(x)
        if self._len == self._max:
            if self._len == 0: return
            self.pop()
        self._taken += 1
        self._head = (self._head - 1) & self._mask
        self._buf[self._head] = x
        self._len += 1
    def pop(self) -> T:
        if self._len == 0: raise IndexError("pop from an empty deque")
        self._len -= 1
        self._taken += 1
        i = (self._head + self._len) & self._mask
        x = self._buf[i]
        self._buf[i] = self._buf[self._mask + 1]
        return x
    def popleft(self) -> T:
        if self._len == 0: raise IndexError("pop from an empty deque")
        i = self._head
        x = self._buf[i]
        self._buf[i] = self._buf[self._mask + 1]
        self._head = (i + 1) & self._mask
        self._len -= 1
        self._taken += 1
        return x
    def extend(self, items):
        if isinstance(items, deque[T]):
            for x in items.to_list(): self.append(x)
        else:
            for x in items: self.append(x)
    def extendleft(self, items):
        if isinstance(items, deque[T]):
            for x in items.to_list(): self.appendleft(x)
        else:
            for x in items: self.appendleft(x)
    def clear(self):
        self._load([])
        self._taken += 1
    def __copy__(self) -> deque[T]: return self.copy()
    def copy(self) -> deque[T]: return deque[T](self.to_list(), self.maxlen)
    # The elements as a new list, faster than list(d)
    def to_list(self) -> list[T]:
        end = self._head + self._len
        if end <= self._mask + 1: return self._buf[self._head:end]
        return self._buf[self._head:self._mask + 1] + self._buf[:end & self._mask]

    def _at(self, i: int) -> int:
        k = i + self._len if i < 0 else i
        if k < 0 or k >= self._len: raise IndexError("deque index out of range")
        return (self._head + k) & self._mask
    def __getitem__(self, i: int) -> T: return self._buf[self._at(i)]
    def __setitem__(self, i: int, x: T): self._buf[self._at(i)] = x
    def __delitem__(self, i: int):
        k = i + self._len if i < 0 else i
        self._at(k)
        if k < self._len // 2:
            for j in range(k, 0, -1): self[j] = self[j - 1]
            self.popleft()
        else:
            for j in range(k, self._len - 1): self[j] = self[j + 1]
            self.pop()
    def insert(self, i: int, x: T):
        if self._len == self._max: raise IndexError("deque already at its maximum size")
        n = self._len
        k = max(i + n, 0) if i < 0 else min(i, n)
        if k < n // 2:
            self.appendleft(x)
            for j in range(k): self[j] = self[j + 1]
        else:
            self.append(x)
            for j in range(n, k, -1): self[j] = self[j - 1]
        self[k] = x
    def index(self, x: T, start: int = 0, stop: int? = None) -> int:
        n = self._len
        lo = max(start + n, 0) if start < 0 else start
        hi = stop ?? n
        if hi < 0: hi += n
        for i in range(lo, min(hi, n)):
            if self._buf[(self._head + i) & self._mask] == x: return i
        raise ValueError(f"{x!r} is not in deque")
    def remove(self, x: T): del self[self.index(x)]
    def count(self, x: T) -> int: return sum(1 for y in self.to_list() if y == x)
    # Moves the last n elements to the front (n < 0: the first -n to the end).
    def rotate(self, n: int = 1):
        if self._len == 0: return
        k = n % self._len
        if self._len > 1: self._taken += 1
        if self._len == self._mask + 1: self._head = (self._head - k) & self._mask
        elif k <= self._len // 2:
            for _ in range(k): self.appendleft(self.pop())
        else:
            for _ in range(self._len - k): self.append(self.popleft())
    def reverse(self): self._load(self.to_list()[::-1])

    def __len__(self) -> int: return self._len
    def __contains__(self, x: T) -> bool: return x in self.to_list()
    def __iter__(self) -> Iterator[T]:
        n, taken = self._len, self._taken
        for i in range(n):
            yield self._buf[(self._head + i) & self._mask]
            if self._len != n or self._taken != taken: raise RuntimeError("deque mutated during iteration") # after the last element, too
    def __reversed__(self) -> list[T]: return self.to_list()[::-1]
    def __eq__(self, o: deque[T]) -> bool: return self.to_list() == o.to_list()
    def __lt__(self, o: deque[T]) -> bool: return self.to_list() < o.to_list()
    def __mul__(self, n: int) -> deque[T]: return deque[T](self.to_list() * n, self.maxlen)
    def __iadd__(self, o) -> deque[T]:
        self.extend(o)
        return self
    def __add__(self, o: deque[T]) -> deque[T]: return deque[T](self.to_list() + o.to_list(), self.maxlen)
    def __repr__(self) -> str:
        m = self.maxlen
        return f"deque({self.to_list()})" if m is None else f"deque({self.to_list()}, maxlen={m})"
    def __str__(self) -> str: return repr(self)

# Counts of hashable things; a missing key counts 0 for c[x], and c.get(x) is None as for a dict.
class Counter[T]:
    _d: dict[T, int]
    # Counter("hello"), Counter({"a": 2}), Counter(a=2, b=1)
    def __init__(self, iterable=None, **kwds):
        self._d = {}
        if iterable is not None: self._merge(iterable, 1)
        for k, n in kwds.items(): self._d[k] = self._d.get(k, 0) + n
    # Adds the counts of a dict or Counter, or one for each element of anything else.
    def update(self, iterable=None, **kwds):
        if iterable is not None: self._merge(iterable, 1)
        for k, n in kwds.items(): self._d[k] = self._d.get(k, 0) + n
    def subtract(self, iterable=None, **kwds):
        if iterable is not None: self._merge(iterable, -1)
        for k, n in kwds.items(): self._d[k] = self._d.get(k, 0) - n
    def _merge(self, items, sign: int):
        if isinstance(items, Counter[T]) or isinstance(items, dict):
            for k, n in items.items(): self._d[k] = self._d.get(k, 0) + sign * n
        else:
            for x in items: self._d[x] = self._d.get(x, 0) + sign

    # The n most frequent elements (all without n), highest count first, equal counts in order of first appearance
    def most_common(self, n: int? = None) -> list[(T, int)]:
        xs = sorted(self._d.items(), key=lambda kv: kv[1], reverse=True)
        return xs if n is None else xs[:max(n, 0)]
    def elements(self) -> Iterator[T]:
        for x, n in self._d.items():
            for _ in range(n): yield x
    def total(self) -> int: return sum(self._d.values())

    def __getitem__(self, x: T) -> int: return self._d.get(x, 0)
    def __setitem__(self, x: T, n: int): self._d[x] = n
    def __delitem__(self, x: T):
        if x in self._d: del self._d[x]
    def get[D](self, x: T, default: D = None): return self._d.get(x) ?? default
    def pop[D](self, x: T, default: D = _Missing()):
        if isinstance(default, _Missing): return self._d.pop(x)
        else: return self._d.pop(x) if x in self._d else default
    def keys(self) -> list[T]: return list(self._d.keys())
    def values(self) -> list[int]: return list(self._d.values())
    def items(self) -> list[(T, int)]: return list(self._d.items())
    def clear(self): self._d.clear()
    def __copy__(self) -> Counter[T]: return self.copy()
    def copy(self) -> Counter[T]:
        c = Counter[T]()
        c._d = self._d.copy()
        return c
    def to_dict(self) -> dict[T, int]: return self._d.copy()
    def __len__(self) -> int: return len(self._d)
    def __contains__(self, x: T) -> bool: return x in self._d
    def __iter__(self) -> dict[T, int]: return self._d

    # + - | & and unary + drop counts that are not positive, like Python
    def __add__(self, o: Counter[T]) -> Counter[T]: return self._combine(o, lambda a, b: a + b)
    def __sub__(self, o: Counter[T]) -> Counter[T]: return self._combine(o, lambda a, b: a - b)
    def __or__(self, o: Counter[T]) -> Counter[T]: return self._combine(o, lambda a, b: max(a, b))
    def __and__(self, o: Counter[T]) -> Counter[T]: return self._combine(o, lambda a, b: min(a, b))
    # These change the counter itself, which others may hold, too; counts that are not positive disappear
    def __iadd__(self, o: Counter[T]) -> Counter[T]:
        for x, n in o.items(): self._d[x] = self._d.get(x, 0) + n
        return self._positive()
    def __isub__(self, o: Counter[T]) -> Counter[T]:
        for x, n in o.items(): self._d[x] = self._d.get(x, 0) - n
        return self._positive()
    def __ior__(self, o: Counter[T]) -> Counter[T]:
        for x, n in o.items():
            if n > self._d.get(x, 0): self._d[x] = n
        return self._positive()
    def __iand__(self, o: Counter[T]) -> Counter[T]:
        for x, n in self.items():
            if o[x] < n: self._d[x] = o[x]
        return self._positive()
    def _positive(self) -> Counter[T]:
        for x in [x for x, n in self._d.items() if n <= 0]: del self._d[x]
        return self
    def __pos__(self) -> Counter[T]: return self + Counter[T]()
    def __neg__(self) -> Counter[T]: return Counter[T]() - self
    def _combine(self, o: Counter[T], f) -> Counter[T]:
        r = Counter[T]()
        for x, n in self._d.items():
            m = f(n, o[x])
            if m > 0: r._d[x] = m
        for x, n in o._d.items():
            if x not in self._d:
                m = f(0, n)
                if m > 0: r._d[x] = m
        return r
    # Multiset inclusion; == treats missing and zero alike
    def __le__(self, o: Counter[T]) -> bool: return all(n <= o[x] for x, n in self._d.items()) and all(self[x] <= n for x, n in o._d.items())
    def __ge__(self, o: Counter[T]) -> bool: return o <= self
    def __eq__(self, o) -> bool:
        if isinstance(o, Counter[T]): return self <= o and o <= self
        else: return self._d == o
    def __lt__(self, o: Counter[T]) -> bool: return self <= o and not o <= self
    def __gt__(self, o: Counter[T]) -> bool: return o < self
    def __repr__(self) -> str: return f"Counter({dict(self.most_common())})" if self._d else "Counter()"
    def __str__(self) -> str: return repr(self)

# A dict whose d[k] creates missing values with a function.
class defaultdict[K, V]:
    default_factory: fn() -> V
    _d: dict[K, V]
    # defaultdict(list), defaultdict(int, {"a": 1}), defaultdict(int, a=1)
    def __init__(self, default_factory: fn() -> V, iterable=None, **kwargs):
        self.default_factory = default_factory
        self._d = {}
        if iterable is not None: self.update(iterable)
        for k, v in kwargs.items(): self._d[k] = v
    def __getitem__(self, k: K) -> V:
        if k in self._d: return self._d[k]
        f = self.default_factory
        v = f()
        self._d[k] = v
        return v
    def __setitem__(self, k: K, v: V): self._d[k] = v
    def __delitem__(self, k: K): del self._d[k]
    # The value of k, or the default; never creates one
    def get[D](self, k: K, default: D = None): return self._d.get(k) ?? default
    # Removes k and returns its value; without a default a missing k is a KeyError
    def pop[D](self, k: K, default: D = _Missing()):
        if isinstance(default, _Missing): return self._d.pop(k)
        else: return self._d.pop(k) if k in self._d else default
    def setdefault(self, k: K, v: V) -> V: return self._d.setdefault(k, v)
    def update(self, items):
        if isinstance(items, defaultdict[K, V]): self._d.update(items._d)
        elif isinstance(items, dict): self._d.update(items)
        else:
            for k, v in items: self._d[k] = v
    def keys(self) -> list[K]: return list(self._d.keys())
    def values(self) -> list[V]: return list(self._d.values())
    def items(self) -> list[(K, V)]: return list(self._d.items())
    def clear(self): self._d.clear()
    def __copy__(self) -> defaultdict[K, V]: return self.copy()
    def copy(self) -> defaultdict[K, V]: return defaultdict[K, V](self.default_factory, self._d)
    def to_dict(self) -> dict[K, V]: return self._d.copy()
    def __len__(self) -> int: return len(self._d)
    def __contains__(self, k: K) -> bool: return k in self._d
    def __iter__(self) -> dict[K, V]: return self._d
    def popitem(self) -> (K, V): return self._d.popitem()
    def __or__(self, o) -> defaultdict[K, V]:
        r = self.copy()
        r.update(o)
        return r
    def __ior__(self, o) -> defaultdict[K, V]:
        self.update(o)
        return self
    def __eq__(self, o) -> bool:
        if isinstance(o, defaultdict[K, V]): return self._d == o._d
        else: return self._d == o
    # The factory is shown by the type of the values, as if it was defaultdict(list) or defaultdict(int).
    def __repr__(self) -> str: return f"defaultdict(<class '{_value_type(type(self._d))}'>, {self._d})"
    def __str__(self) -> str: return repr(self)

# "list" for "dict[str, list[int]]"
def _value_type(name: str) -> str:
    depth = 0
    for i, c in enumerate(name):
        if c == "[" or c == "(": depth += 1
        elif c == "]" or c == ")": depth -= 1
        elif c == "," and depth == 1: return _bare(name[i + 2:-1])
    return name
def _bare(name: str) -> str: return "tuple" if name.startswith("(") else name.split("[")[0].rstrip("?")

# A dict that can reorder. == compares the order too.
class OrderedDict[K, V]:
    _d: dict[K, V]
    # From pairs, a dict or keywords
    def __init__(self, iterable=None, **kwds):
        self._d = {}
        if iterable is not None: self.update(iterable)
        for k, v in kwds.items(): self._d[k] = v
    def __getitem__(self, k: K) -> V: return self._d[k]
    def __setitem__(self, k: K, v: V): self._d[k] = v
    def __delitem__(self, k: K): del self._d[k]
    # Moves an existing key to the end, or to the front with last=False.
    def move_to_end(self, k: K, last: bool = True): self._d._move(k, last)
    # Removes and returns the last pair, or the first one with last=False.
    def popitem(self, last: bool = True) -> (K, V):
        if not self._d: raise KeyError("dictionary is empty")
        return self._d.popitem() if last else self._d._pop_first()
    def pop[D](self, k: K, default: D = _Missing()):
        if isinstance(default, _Missing): return self._d.pop(k)
        else: return self._d.pop(k) if k in self._d else default
    def get[D](self, k: K, default: D = None):
        e = self._d._entry(k)
        return self._d._value(e) if e >= 0 else default
    def setdefault(self, k: K, v: V) -> V: return self._d.setdefault(k, v)
    def update(self, items):
        if isinstance(items, dict) or isinstance(items, OrderedDict[K, V]):
            for k, v in items.items(): self._d[k] = v
        else:
            for k, v in items: self._d[k] = v
    def items(self) -> list[(K, V)]: return list(self._d.items())
    def keys(self) -> list[K]: return list(self._d.keys())
    def values(self) -> list[V]: return list(self._d.values())
    def clear(self): self._d.clear()
    def __copy__(self) -> OrderedDict[K, V]: return self.copy()
    def copy(self) -> OrderedDict[K, V]:
        c = OrderedDict[K, V]()
        c._d = self._d.copy()
        return c
    def to_dict(self) -> dict[K, V]: return self._d.copy()
    def __len__(self) -> int: return len(self._d)
    def __contains__(self, k: K) -> bool: return k in self._d
    def __iter__(self) -> dict[K, V]: return self._d
    def __reversed__(self) -> list[K]: return self.keys()[::-1]
    def __eq__(self, o) -> bool:
        if isinstance(o, OrderedDict[K, V]): return list(self.items()) == list(o.items())     # (the order counts, other than for items() itself)
        else: return self.to_dict() == o
    def __or__(self, o) -> OrderedDict[K, V]:
        r = self.copy()
        r.update(o)
        return r
    def __ior__(self, o) -> OrderedDict[K, V]:
        self.update(o)
        return self
    def __repr__(self) -> str: return f"OrderedDict({self._d})" if self._d else "OrderedDict()"
    def __str__(self) -> str: return repr(self)

# Several dicts as one: a key is looked up in all of them, first come first served, and stored in the first one.
#     settings = ChainMap(options, defaults)
class ChainMap[K, V]:
    maps: list[dict[K, V]]
    def __init__(self, *maps: dict[K, V]):
        self.maps = [m for m in maps] if maps else [{}]
    def __getitem__(self, k: K) -> V:
        for m in self.maps:
            if k in m: return m[k]
        raise KeyError(k)
    def __setitem__(self, k: K, v: V): self.maps[0][k] = v
    def __delitem__(self, k: K):
        if k not in self.maps[0]: raise KeyError(f"Key not found in the first mapping: {k!r}")
        del self.maps[0][k]
    def get[D](self, k: K, default: D = None):
        for m in self.maps:
            if k in m: return m[k]
        return default
    # The same with one more dict in front, for a nested scope
    def new_child(self, m: dict[K, V]? = None) -> ChainMap[K, V]:
        r = ChainMap[K, V]()
        r.maps = [m ?? {}] + self.maps
        return r
    @property
    def parents(self) -> ChainMap[K, V]:
        r = ChainMap[K, V]()
        r.maps = self.maps[1:] if len(self.maps) > 1 else [{}]
        return r
    def to_dict(self) -> dict[K, V]:
        d: dict[K, V] = {}
        for m in self.maps[::-1]: d.update(m)
        return d
    def keys(self) -> list[K]: return list(self.to_dict().keys())
    def values(self) -> list[V]: return list(self.to_dict().values())
    def items(self) -> list[(K, V)]: return list(self.to_dict().items())
    def pop[D](self, k: K, default: D = _Missing()):
        if isinstance(default, _Missing):
            if k not in self.maps[0]: raise KeyError(f"Key not found in the first mapping: {k!r}")
            return self.maps[0].pop(k)
        else: return self.maps[0].pop(k) if k in self.maps[0] else default
    def setdefault(self, k: K, v: V) -> V:
        for m in self.maps:
            if k in m: return m[k]
        self.maps[0][k] = v
        return v
    def update(self, items): self.maps[0].update(items)
    def clear(self): self.maps[0].clear()
    def __copy__(self) -> ChainMap[K, V]: return self.copy()
    def copy(self) -> ChainMap[K, V]:
        r = ChainMap[K, V]()
        r.maps = [self.maps[0].copy()] + self.maps[1:]
        return r
    def __contains__(self, k: K) -> bool: return any(k in m for m in self.maps)
    def __len__(self) -> int: return len(self.to_dict())
    def __bool__(self) -> bool: return any(len(m) > 0 for m in self.maps)
    def __iter__(self) -> dict[K, V]: return self.to_dict()
    def __eq__(self, o) -> bool:
        if isinstance(o, ChainMap[K, V]): return self.to_dict() == o.to_dict()
        else: return self.to_dict() == o
    def __repr__(self) -> str: return f"ChainMap({', '.join([str(m) for m in self.maps])})"
    def __str__(self) -> str: return repr(self)
