# cypra only: sums that a function makes by calling itself, near the largest numbers. `plain` is not written as a loop, because its last call is not in the
# sum. Both have to agree: the same number, or an error of the same kind in the same tree.
import random
class Node:
    v: int
    left: Node? = None
    right: Node? = None

def looped(n: Node?) -> int:
    if n is None: return 0
    return n.v + looped(n.left) + looped(n.right)
def plain(n: Node?) -> int:
    if n is None: return 0
    s = n.v + plain(n.left)
    r = plain(n.right)
    return s + r
def looped_after(n: Node?) -> int:
    if n is None: return 1
    return looped_after(n.left) + n.v + looped_after(n.right) + 1000 + 1
def plain_after(n: Node?) -> int:
    if n is None: return 1
    s = plain_after(n.left) + n.v
    r = plain_after(n.right)
    return s + r + 1000 + 1
def looped_steps(n: Node) -> int:
    s = n.v
    if n.left: s += looped_steps(n.left)
    if n.right: s += looped_steps(n.right)
    return s
def plain_steps(n: Node) -> int:
    s = n.v
    r = 0
    if n.left:
        r = plain_steps(n.left)
        s += r
    if n.right:
        r = plain_steps(n.right)
        s += r
    return s

def looped_small(n: Node) -> int:
    if n.left and n.right: return 3 + looped_small(n.left) + looped_small(n.right)
    return n.v
def plain_small(n: Node) -> int:
    if n.left and n.right:
        s = 3 + plain_small(n.left)
        r = plain_small(n.right)
        return s + r
    return n.v
def looped_twice(n: Node) -> int:                 # a call that is not the last one, in a larger expression
    if n.left and n.right: return looped_twice(n.left) * 2 - 5 + looped_twice(n.right) + 1
    return n.v
def plain_twice(n: Node) -> int:
    if n.left and n.right:
        s = plain_twice(n.left) * 2 - 5
        r = plain_twice(n.right)
        return s + r + 1
    return n.v

def answer(f, n: Node) -> str:
    try: return str(f(n))
    except OverflowError: return "OverflowError"
TOP = 9223372036854775807
VALUES = [0, 1, -1, 5, TOP, TOP - 1, -TOP - 1, -TOP, 1 << 62, (1 << 62) - 1, -(1 << 62), -(1 << 62) - 1, 1 << 61, (1 << 61) - 1, (1 << 61) - 3, (1 << 61) - 4, -(1 << 61) + 3, -(1 << 61), -(1 << 61) - 1, 3 << 60, -(3 << 60), TOP - 1001, TOP - 1002, TOP - 1003]
def grow(size: int) -> Node:
    n = Node(random.choice(VALUES))
    if size > 1:
        k = random.randrange(size)
        if k > 0: n.left = grow(k)
        if size - 1 - k > 0: n.right = grow(size - 1 - k)
    return n
random.seed(7)
same = 0
errors = 0
numbers = 0
for i in range(60000):
    n = grow(random.randrange(1, 12))
    for a, b in [(answer(looped, n), answer(plain, n)), (answer(looped_after, n), answer(plain_after, n)), (answer(looped_steps, n), answer(plain_steps, n)), (answer(looped_small, n), answer(plain_small, n)),
                 (answer(looped_twice, n), answer(plain_twice, n))]:
        if a == b: same += 1
        else: print("differs:", a, b)
        if a == "OverflowError": errors += 1
        else: numbers += 1
print(same, errors > 20000, numbers > 20000)

# deeper than one loop goes on
def length(n: Node?) -> int: return 1 + length(n.right) if n else 0
for size in (9998, 9999, 10000, 10001, 20000, 30000):
    top: Node? = None
    for k in range(size): top = Node(k, None, top)
    print(length(top), looped(top))

# what is left after 10000 turns is computed by the function as it is written: large sums, errors and the other branches count as before
def small_over(n: Node) -> int:
    if n.left and n.right: return 3 + small_over(n.left) + small_over(n.right) + 2
    return 100 // n.v
def plain_over(n: Node) -> int:
    if n.left and n.right:
        s = 3 + plain_over(n.left)
        r = plain_over(n.right)
        return s + r + 2
    return 100 // n.v
def answer_over(f, n: Node) -> str:
    try: return str(f(n))
    except ZeroDivisionError: return "ZeroDivisionError"
same = 0
errors = 0
numbers = 0
for size in (9998, 9999, 10000, 10001, 10002, 19999, 20001, 25000):
    for last in VALUES:
        for part in (1, 7, 1 << 50, -(1 << 50)):
            spine = Node(last)
            for k in range(size): spine = Node(k, Node(part), spine)
            for a, b in [(answer(looped_small, spine), answer(plain_small, spine)), (answer_over(small_over, spine), answer_over(plain_over, spine))]:
                if a == b: same += 1
                else: print("differs:", size, last, part, a, b)
                if a.endswith("Error"): errors += 1
                else: numbers += 1
print(same, errors > 200, numbers > 200)
