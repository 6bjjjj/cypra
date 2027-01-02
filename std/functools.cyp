# Higher-order functions: reduce, partial, cache, lru_cache, cached_property, cmp_to_key, total_ordering, wraps.
#
#   from functools import reduce, lru_cache, cmp_to_key
#   print(reduce(lambda a, b: a * b, [1, 2, 3, 4]))
#   words.sort(key=cmp_to_key(lambda a, b: len(a) - len(b)))
#
#   @cache                                    # or @lru_cache, @lru_cache(maxsize=100), or a call: page = cache(load_page)
#   def fib(n: int) -> int: return n if n < 2 else fib(n - 1) + fib(n - 2)
#
#   print(fib(80), fib.cache_info(), partial(int, base=2)("101"))
#   class Page:
#       @cached_property
#       def words(self): return self.text.split()       # calculated once for every object
#
# Differences from Python: a function with several parameters has one table for every combination of argument types, and forgets nothing:
# maxsize matters for functions of one declared parameter. A lambda is cached with cache[int, str](...). singledispatch does not
# exist: use isinstance(), which is decided while compiling.

from collections import OrderedDict as _OrderedDict

struct _Missing: pass

# f(f(f(a, b), c), d) for the elements of `items`, starting with `initial` if given
def reduce(f, items, initial=_Missing()):
    if isinstance(initial, _Missing):
        acc = []
        for x in items:
            if acc: acc[0] = f(acc[0], x)
            else: acc.append(x)
        if not acc: raise TypeError("reduce() of empty iterable with no initial value")
        return acc[0]
    else:
        acc = initial
        for x in items: acc = f(acc, x)
        return acc

# f with its first arguments and some keywords filled in: partial(int, base=2), partial(add, 1, c=5)
def partial(f, *args, **keywords):
    def _partial_call(*more, **kw): return f(*args, *more, **keywords, **kw)     # (threading knows the name: in Python there is none)
    return _partial_call

struct CacheInfo:
    hits: int
    misses: int
    maxsize: int?
    currsize: int
class _Cached[A, R]:
    _f: fn(A) -> R
    _d: _OrderedDict[A, R]
    _max: int
    hits: int = 0
    misses: int = 0
    def __call__(self, x: A) -> R:
        e = self._d._d._entry(x)
        if e >= 0:
            self.hits += 1
            r = self._d._d._value(e)
            if self._max >= 0: self._d.move_to_end(x)
            return r
        self.misses += 1
        f = self._f
        r = f(x)
        if self._max != 0: self._d[x] = r
        if self._max > 0 and len(self._d) > self._max: self._d.popitem(last=False)
        return r
    def cache_len(self) -> int: return len(self._d)
    def cache_info(self) -> CacheInfo: return CacheInfo(self.hits, self.misses, None if self._max < 0 else self._max, len(self._d))
    def cache_clear(self):
        self._d.clear()
        self.hits = 0
        self.misses = 0

# Remembers the results of f; `hits`, `misses`, cache_len() and cache_clear() are available on the result.
def cache(f):
    if __annotated(f): return _limited(f, None)
    else: return _Memo(f, -1)
# For functions with several parameters or without annotations. Every version of the function has a table of its own.
class _Memo[F]:
    _f: F
    _max: int
    hits: int = 0
    misses: int = 0
    def __call__(self, *args):
        d = __memo(args)
        if args in d:
            self.hits += 1
            return d[args]
        self.misses += 1
        r = self._f(*args)
        d[args] = r
        return r
    def cache_info(self) -> CacheInfo: return CacheInfo(self.hits, self.misses, None if self._max < 0 else self._max, min(self.misses, self._max) if self._max >= 0 else self.misses)
# The same with room for `maxsize` results (None: no limit); the least recently used one goes first.
def lru_cache(f=_Missing(), maxsize: int? = 128):
    if isinstance(f, _Missing): return lambda g: _any(g, maxsize)
    else: return _any(f, maxsize)
def _any(f, maxsize: int?):
    if __annotated(f): return _limited(f, maxsize)
    else: return _Memo(f, -1 if maxsize is None else max(maxsize, 0))
def _limited[A, R](f: fn(A) -> R, maxsize: int?) -> _Cached[A, R]: return _Cached[A, R](f, _OrderedDict[A, R](), -1 if maxsize is None else max(maxsize, 0))

# Turns a comparison function (negative, zero, positive) into a key for sort, sorted, min and max.
struct _Keyed[T, F]:
    _value: T
    _compare: F
    def __lt__(self, o: _Keyed[T, F]) -> bool:
        f = self._compare
        return f(self._value, o._value) < 0
    def __eq__(self, o: _Keyed[T, F]) -> bool:
        f = self._compare
        return f(self._value, o._value) == 0
def cmp_to_key(compare): return lambda x: _Keyed(x, compare)
# @wraps(f) is accepted above a wrapper; a function has no attributes to copy, so it does nothing.
def wraps(f): return lambda g: g
def update_wrapper(wrapper, wrapped): return wrapper
# Above a class with __eq__ and one of < <= > >=: the compiler adds the other three, which call these two as in Python. Without it, `a <= b` is `not b < a`.
def total_ordering(cls): return cls
# Above a method; it belongs to the language, like @property.
def cached_property(func): return func
