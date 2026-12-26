# Recursive functions that get an empty list: the type of its elements is never known, and the program is right all the same
def largest(nums, left: int, right: int):
    if len(nums) == 0: raise ValueError("empty")
    if left == right: return nums[left]
    mid = (left + right) // 2
    a = largest(nums, left, mid)
    b = largest(nums, mid + 1, right)
    return a if a >= b else b
def deep(xs, n: int):
    if n == 0: return xs[0]
    return deep(xs, n - 1)
def size(xs, n: int) -> int: return len(xs) if n == 0 else size(xs, n - 1)
def merge(a, b):
    if not a: return b
    if not b: return a
    return [a[0]] + merge(a[1:], b) if a[0] <= b[0] else [b[0]] + merge(a, b[1:])
def order(xs):
    if len(xs) < 2: return xs
    m = len(xs) // 2
    return merge(order(xs[:m]), order(xs[m:]))
def ping(xs, n: int): return xs[n] if n == 0 else pong(xs, n - 1)
def pong(xs, n: int): return xs[n] if n == 0 else ping(xs, n - 1)
for f in (lambda: largest([], 0, 0), lambda: deep([], 3), lambda: ping([], 4)):
    try: print(f())
    except (ValueError, IndexError) as e: print(type(e).__name__, e)
print(size([], 3), merge([], []), order([]), merge([1, 4], [2]), order([3, 1, 2]), order(["b", "a"]), largest([2, 9, 4], 0, 2), largest(["a", "c"], 0, 1))
# the elements of a list that is empty and written as an argument: whatever the function does with them, there are none
def total(xs) -> int: return sum(xs)
def shout(xs): return [x.upper() for x in xs]
def pairs(xs): return [(a, b) for a in xs for b in xs if a != b]
def keys(d): return [k for k in d if d[k]]
def best(xs):
    b = None
    for x in xs:
        if b is None or x > b: b = x
    return b
def swap(xs):
    for i in range(len(xs) // 2): xs[i], xs[-1 - i] = xs[-1 - i], xs[i]
    return xs
print(total([]), shout([]), pairs([]), keys({}), best([]), swap([]), swap([1, 2, 3]), best(["x", "z", "y"]), shout(["a"]))
