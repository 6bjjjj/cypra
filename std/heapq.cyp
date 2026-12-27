# Priority queues: a list kept as a binary heap, where h[0] is always the smallest element.
#
#   import heapq
#   h = [5, 2, 8]
#   heapq.heapify(h);  heapq.heappush(h, 1);  print(heapq.heappop(h))        # 1
#   print(heapq.nlargest(2, h), heapq.nsmallest(2, ["pear", "fig"], key=len))
#
# Elements need `<`; tuples (priority, item) work when the items can be ordered too. The layout is the same as in Python.
# Difference: the inputs of merge must be of one kind (all lists, or all generators).

def heappush[T](heap: list[T], item: T):
    heap.append(item)
    _up(heap, 0, len(heap) - 1, item)

def heappop[T](heap: list[T]) -> T:
    if not heap: raise IndexError("index out of range")
    last = heap.pop()
    if not heap: return last
    top = heap[0]
    _down(heap, 0, last)
    return top

# Pops the smallest element and pushes `item`, in one step.
def heapreplace[T](heap: list[T], item: T) -> T:
    if not heap: raise IndexError("index out of range")
    top = heap[0]
    _down(heap, 0, item)
    return top

# Pushes `item`, then pops the smallest element.
def heappushpop[T](heap: list[T], item: T) -> T:
    if not heap or not heap[0] < item: return item
    return heapreplace(heap, item)

# Rearranges any list into a heap, in linear time.
def heapify[T](xs: list[T]):
    for i in range(len(xs) // 2 - 1, -1, -1): _down(xs, i, xs[i])

# Puts `item` at i or at an ancestor below `root`. While a comparison may run code of the program, the item lies in the heap, too: that code may look at the
# heap, or raise an exception, and nothing is missing then.
def _up[T](heap: list[T], root: int, i: int, item: T):
    while i > root:
        p = (i - 1) >> 1
        x = heap[p]
        if not item < x: break
        heap[i] = x
        if __own_order(item): heap[p] = item
        i = p
    heap[i] = item
# Fills the hole at `root` with smaller children down to a leaf, then lets `item` rise from there: `item` usually belongs
# near the bottom, so this needs fewer comparisons than stopping early.
def _down[T](heap: list[T], root: int, item: T):
    n = len(heap)
    i = root
    c = 2 * i + 1
    if __own_order(item): heap[root] = item
    while c < n:
        if c + 1 < n and not heap[c] < heap[c + 1]: c += 1
        heap[i] = heap[c]
        if __own_order(item): heap[c] = item
        i = c
        c = 2 * i + 1
    _up(heap, root, i, item)

def _same(x): return x

# The n smallest elements in ascending order, like sorted(xs, key=key)[:n].
def nsmallest(n: int, xs, key=_same):
    best = []
    limit = None
    for x in xs:
        if n <= 0: break
        if limit is None or key(x) < limit:
            best.append(x)
            if len(best) >= 2 * n + 50:
                best.sort(key=key)
                del best[n:]
                limit = key(best[-1])
    best.sort(key=key)
    return best[:max(n, 0)]
# The n largest elements in descending order, like sorted(xs, key=key, reverse=True)[:n].
def nlargest(n: int, xs, key=_same):
    best = []
    limit = None
    for x in xs:
        if n <= 0: break
        if limit is None or limit < key(x):
            best.append(x)
            if len(best) >= 2 * n + 50:
                best.sort(key=key, reverse=True)
                del best[n:]
                limit = key(best[-1])
    best.sort(key=key, reverse=True)
    return best[:max(n, 0)]

struct _Entry[K]:
    key: K
    input: int
    down: bool
    def __lt__(self, o: _Entry[K]) -> bool:
        if self.key < o.key: return not self.down
        if o.key < self.key: return self.down
        return self.input < o.input
# Merges sorted inputs lazily into one sorted stream; equal elements keep the order of the inputs. With reverse=True the
# inputs run from the largest to the smallest.
def merge(*iterables, key=_same, reverse: bool = False):
    its = [iter(p) for p in iterables]
    heap = []
    heads = []
    for it in its:
        for x in it:
            heap.append(_Entry(key(x), len(heads), reverse))
            heads.append((x, it))
            break
    heapify(heap)
    while heap:
        i = heap[0].input
        x, it = heads[i]
        yield x
        ended = True
        for y in it:
            heads[i] = (y, it)
            heapreplace(heap, _Entry(key(y), i, reverse))
            ended = False
            break
        if ended: heappop(heap)
