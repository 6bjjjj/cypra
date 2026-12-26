"""Lists whose elements have several types: every operator between every two kinds gives what Python gives, also the text of the TypeError"""
VALUES = [1, "a", 2.5, True, None, [1, "x"], {"k": 1}, b"ab"]


def compare(a, b):
    for sign in ("<", ">", "<=", ">="):
        try:
            if sign == "<":
                r = a < b
            elif sign == ">":
                r = a > b
            elif sign == "<=":
                r = a <= b
            else:
                r = a >= b
            print(sign, r, end="; ")
        except TypeError as e:
            print(e, end="; ")
    print(a == b, a != b)


for v in VALUES:
    print(type(v).__name__, repr(v))
    for w in VALUES:
        compare(v, w)
compare([1, "a"], [1, "b"])
compare([1, "a"], [1])
compare([1, "a"], [1, 2])
compare([b"ab", "c"][0], [b"b", "c"][0])
print(sorted([[1, "a"], [1], [0, "z"], [1, "B"]]))


def quick_sort[T](data: list[T]) -> list[T]:
    """A generic function that calls itself, with numbers, texts and both"""
    if len(data) <= 1:
        return data
    return [
        *quick_sort([item for item in data[1:] if item <= data[0]]),
        data[0],
        *quick_sort([item for item in data[1:] if item > data[0]]),
    ]


print(quick_sort([2, 1, 0]), quick_sort(["c", "a", "b"]), quick_sort([]), quick_sort([0]))
try:
    print(quick_sort([1, "a"]))
except TypeError as e:
    print("TypeError", e)
for data in ([2, 1, 0], [2.5, 1.5, 0.5], list("quick_sort")):
    print(quick_sort(data) == sorted(data))


def bubble(xs: list) -> list:
    n = len(xs)
    for i in range(n - 1):
        if xs[i + 1] < xs[i]:
            xs[i], xs[i + 1] = xs[i + 1], xs[i]
    return xs


print(bubble([3, 1, 2]), bubble(["b", "a"]))
try:
    print(bubble([1, "a"]))
except TypeError as e:
    print("TypeError", e)


def checked(xs: list) -> int:
    if not isinstance(xs, list) or not all(isinstance(x, int) and x >= 0 for x in xs):
        raise ValueError("a list of numbers from 0 on")
    xs.sort()
    return len(xs)


print(checked([3, 0, 6]))
for bad in ([1, 2, "3"], [1, "x", -3]):
    try:
        print(checked(bad))
    except ValueError as e:
        print("ValueError", e)


def total(xs: list, depth: int) -> int:
    """The sum starts as an int, and the list decides what it becomes; the annotation does not"""
    t = 0
    for x in xs:
        t += total(x, depth + 1) if isinstance(x, list) else x
    return t * depth


print(total([1, 2, 3], 1), total([1, [2, [3, 4]]], 1), total([-3.5, [1, [0.5]]], 1))


def plus(xs):
    t, last = 0, ""
    for x in xs:
        t = t + x
        last = x
    return t, last


print(plus([1, 2.5, True]))
try:
    print(plus([1, "a"]))
except TypeError as e:
    print("TypeError", e)
for v in [2, 2.5, True]:
    print(v**2, 2**v, v % 2, 7 % v, 7 // v, abs(v), -v, v / 2)
for bad in ("a", [1], {"k": 1}):
    try:
        print([bad, 1][0] ** 2)
    except TypeError as e:
        print("TypeError", e)
