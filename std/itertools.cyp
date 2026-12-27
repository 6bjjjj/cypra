# Lazy building blocks for loops.
#
#   from itertools import chain, combinations, groupby, islice, count
#   for a, b in combinations("abc", 2): print(a, b)
#   print(list(islice(count(10, 5), 3)))                 # [10, 15, 20]
#
# Everything accepts whatever a `for` loop accepts and returns an iterator. Differences from Python:
# * combinations and permutations yield lists, because the size of a tuple is part of its type. `for a, b in ...` works.
#   product(a, b) yields tuples for up to 4 inputs; product(xs, repeat=n) and product(*list_of_inputs) yield lists.
# * groupby yields (key, list) pairs: each group is complete.
# * chain takes up to 8 inputs of any kind, and any number of one kind or in a list: chain(*list_of_inputs), chain([0], *list_of_inputs).
# * zip_longest gives optional values, unless a fillvalue is given.
# * A range() passed as an argument becomes a list; use count() for long ones.

struct _Missing: pass
def _same(x): return x

# ---------------------------------------------------------------- endless iterators

# start, start + step, start + 2 * step, ...
def count(start=0, step=1):
    x = start
    while True:
        yield x
        x += step

# The elements over and over (they are remembered during the first round).
def cycle(items):
    seen = []
    for x in items:
        seen.append(x)
        yield x
    while seen:
        for x in seen: yield x

# x for ever, or `times` times
def repeat(x, times: int? = None):
    if times is None:
        while True: yield x
    for _ in range(times): yield x

# ---------------------------------------------------------------- joining

def chain(a=_Missing(), b=_Missing(), c=_Missing(), d=_Missing(), e=_Missing(), f=_Missing(), g=_Missing(), h=_Missing(), *rest):
    if isinstance(a, _Missing):
        for p in rest:
            for x in p: yield x
    else:
        for x in a: yield x
        if not isinstance(b, _Missing):
            for x in b: yield x
        if not isinstance(c, _Missing):
            for x in c: yield x
        if not isinstance(d, _Missing):
            for x in d: yield x
        if not isinstance(e, _Missing):
            for x in e: yield x
        if not isinstance(f, _Missing):
            for x in f: yield x
        if not isinstance(g, _Missing):
            for x in g: yield x
        if not isinstance(h, _Missing):
            for x in h: yield x
        for p in rest:
            for x in p: yield x

# Joins the elements of an iterable of iterables, which may be endless.
def chain_from_iterable(iterables):
    for it in iterables:
        for x in it: yield x

# Pairs up to the end of the longer input.
def zip_longest(a, b, fillvalue=_Missing()):
    if isinstance(fillvalue, _Missing):
        for p in _zip_optional(iter(a), iter(b)): yield p
    else:
        ys = iter(b)
        for x in a:
            more = False
            for y in ys:
                yield (x, y)
                more = True
                break
            if not more: yield (x, fillvalue)
        for y in ys: yield (fillvalue, y)
def _zip_optional[A, B](xs: Iterator[A], ys: Iterator[B]) -> Iterator[(A?, B?)]:
    for x in xs:
        more = False
        for y in ys:
            yield (x, y)
            more = True
            break
        if not more: yield (x, None)
    for y in ys: yield (None, y)

# ---------------------------------------------------------------- selecting

# islice(it, stop) or islice(it, start, stop, step); stop may be None for "to the end".
def islice(items, start: int, stop: int? = -9223372036854775807, step: int = 1):
    lo = start
    hi = stop ?? 9223372036854775807
    if hi == -9223372036854775807:
        lo = 0
        hi = start
    if hi == -1: raise ValueError("Stop argument for islice() must be None or an integer: 0 <= x <= sys.maxsize.") # (-1 only, as in CPython)
    if lo < 0 or hi < 0: raise ValueError("Indices for islice() must be None or an integer: 0 <= x <= sys.maxsize.")
    if step < 1: raise ValueError("Step for islice() must be a positive integer or None.")
    if hi == 0: return
    i = 0
    for x in items:
        if i == lo:
            yield x
            lo = min(lo, 9223372036854775807 - step) + step
        i += 1
        if i >= hi: return

def takewhile(predicate, items):
    for x in items:
        if not predicate(x): return
        yield x
def dropwhile(predicate, items):
    dropping = True
    for x in items:
        if dropping and predicate(x): continue
        dropping = False
        yield x
def filterfalse(predicate, items):
    for x in items:
        if predicate is None:
            if not x: yield x
        elif not predicate(x): yield x
# The elements whose selector is true
def compress(items, selectors):
    for x, s in zip(items, selectors):
        if s: yield x

# n independent iterators over the same items: a, b = tee(lines). What one has read is remembered for the others.
def tee(items, n: int = 2):
    if n < 0: raise ValueError("n must be >= 0")
    source = iter(items)
    seen = []
    return [_tee(source, seen) for _ in range(n)]
def _tee[T](source: Iterator[T], seen: list[T]) -> Iterator[T]:
    i = 0
    while True:
        if i == len(seen):
            for x in source:
                seen.append(x)
                break
            if i == len(seen): return
        yield seen[i]
        i += 1

# ---------------------------------------------------------------- transforming

# Running totals, or running results of `func`; with `initial`, that comes first.
def accumulate(items, func=lambda a, b: a + b, initial=_Missing()):
    if isinstance(initial, _Missing):
        acc = []
        for x in items:
            if acc: acc[0] = func(acc[0], x)
            else: acc.append(x)
            yield acc[0]
    else:
        acc = initial
        yield acc
        for x in items:
            acc = func(acc, x)
            yield acc

# (key, elements) for each run of consecutive elements with an equal key
def groupby(items, key=_same):
    group = []
    current = []
    for x in items:
        k = key(x)
        if group and current[0] != k:
            yield (current[0], group)
            group = []
        if not group: current = [k]
        group.append(x)
    if group: yield (current[0], group)

# Neighbours: (x0, x1), (x1, x2), ...
def pairwise(items):
    last = []
    for x in items:
        if last:
            yield (last[0], x)
            last[0] = x
        else: last.append(x)

# Tuples of n elements; the last one may be shorter, which is an error with `strict`.
def batched(items, n: int, strict: bool = False):
    if n < 1: raise ValueError("n must be at least one")
    batch = []
    for x in items:
        batch.append(x)
        if len(batch) == n:
            yield tuple(batch)
            batch = []
    if batch:
        if strict: raise ValueError("batched(): incomplete batch")
        yield tuple(batch)

# f(a, b) for each pair (a, b)
def starmap(f, pairs):
    for a, b in pairs: yield f(a, b)

# ---------------------------------------------------------------- combining

def product(a=_Missing(), b=_Missing(), c=_Missing(), d=_Missing(), *rest, repeat=_Missing()):
    # What stands above __begin() runs at the call, as in Python: the inputs may change before the first element is asked for
    if isinstance(a, _Missing):
        all = [list(p) for p in rest]
        __begin()
        if isinstance(repeat, _Missing):
            for p in _product(all): yield p
        else:
            for p in _product(all * repeat): yield p
    elif rest: raise TypeError("product() takes up to 4 separate inputs; use product(*list_of_inputs) for more")
    elif not isinstance(repeat, _Missing):
        if isinstance(b, _Missing): pools = [list(a)]
        elif isinstance(c, _Missing): pools = [list(a), list(b)]
        elif isinstance(d, _Missing): pools = [list(a), list(b), list(c)]
        else: pools = [list(a), list(b), list(c), list(d)]
        __begin()
        for p in _product(pools * repeat): yield p
    elif isinstance(b, _Missing):
        xs = list(a)
        __begin()
        for x in xs: yield (x,)
    elif isinstance(c, _Missing):
        xs = list(a)
        ys = list(b)
        __begin()
        for x in xs:
            for y in ys: yield (x, y)
    elif isinstance(d, _Missing):
        xs = list(a)
        ys = list(b)
        zs = list(c)
        __begin()
        for x in xs:
            for y in ys:
                for z in zs: yield (x, y, z)
    else:
        xs = list(a)
        ys = list(b)
        zs = list(c)
        ws = list(d)
        __begin()
        for x in xs:
            for y in ys:
                for z in zs:
                    for w in ws: yield (x, y, z, w)
# One element of each list, the last one changing fastest
def _product[T](pools: list[list[T]]) -> Iterator[list[T]]:
    n = len(pools)
    if any(not p for p in pools): return
    pos = [0] * n
    cur = [p[0] for p in pools]
    while True:
        yield cur.copy()
        i = n - 1
        while i >= 0:
            pos[i] += 1
            if pos[i] < len(pools[i]): break
            pos[i] = 0
            cur[i] = pools[i][0]
            i -= 1
        if i < 0: return
        cur[i] = pools[i][pos[i]]

# r elements in every order (all of them without r), in lexicographic order of their positions
def permutations(items, r: int? = None):
    pool = list(items)
    if (r ?? 0) < 0: raise ValueError("r must be non-negative")
    __begin()
    n = len(pool)
    k = r ?? n
    if k > n: return
    ids = list(range(n))
    left = [n - i for i in range(k)]
    cur = pool[:k]
    while True:
        yield tuple(cur)
        i = k - 1
        while i >= 0:
            left[i] -= 1
            if left[i] > 0: break
            # position i has seen every element: rotate its candidates back
            x = ids[i]
            for j in range(i, n - 1): ids[j] = ids[j + 1]
            ids[n - 1] = x
            left[i] = n - i
            i -= 1
        if i < 0: return
        j = n - left[i]
        ids[i], ids[j] = ids[j], ids[i]
        for m in range(i, k): cur[m] = pool[ids[m]]

# r elements in their original order
def combinations(items, r: int):
    pool = list(items)
    if r < 0: raise ValueError("r must be non-negative")
    __begin()
    n = len(pool)
    if r > n: return
    ids = list(range(r))
    cur = pool[:r]
    while True:
        yield tuple(cur)
        i = r - 1
        while i >= 0 and ids[i] == n - r + i: i -= 1
        if i < 0: return
        k = ids[i] + 1
        for j in range(i, r):
            ids[j] = k
            cur[j] = pool[k]
            k += 1

# The same, but an element may be taken again.
def combinations_with_replacement(items, r: int):
    pool = list(items)
    if r < 0: raise ValueError("r must be non-negative")
    __begin()
    n = len(pool)
    if n == 0 and r > 0: return
    ids = [0] * r
    cur = [pool[0] for _ in range(r)]
    while True:
        yield tuple(cur)
        i = r - 1
        while i >= 0 and ids[i] == n - 1: i -= 1
        if i < 0: return
        k = ids[i] + 1
        for j in range(i, r):
            ids[j] = k
            cur[j] = pool[k]
