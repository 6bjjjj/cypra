# parameters marked Literal and Items: the library uses them for results whose type depends on a value
def total(xs: list[int], keep: Literal = False, name: Literal = None):
    if keep: return [sum(xs)]
    elif name is not None: return f"{name}={sum(xs)}"
    else: return sum(xs)
print(total([1, 2]), total([1, 2], True), total([1, 2], keep=False), total([1, 2], name="t"), total(keep=True, xs=[5]))
def take(xs: list[int], n: Literal, k: Literal = 0):
    if k == n: return ()
    else: return (xs[k],) + take(xs, n, k + 1)
print(take([1, 2, 3], 2), take([1, 2, 3], 3), take([1, 2, 3], 0))
def unpack(fmt: Literal, data: list[int], at: int = 0):
    if fmt == "": return ()
    elif fmt[0] in "hi": return (data[at],) + unpack(fmt[1:], data, at + 1)
    elif fmt[0] == "f": return (data[at] / 2,) + unpack(fmt[1:], data, at + 1)
    else: return (str(data[at]),) + unpack(fmt[1:], data, at + 1)
print(unpack("ifs", [1, 2, 3]), unpack("s" + "s", [4, 5]))
def kind(x: Literal): return "known" if __known(x) else "a parameter"
n = 5
print(kind(3), kind(n), kind(-3), kind("a"), kind((1, 2)), kind(n + 1), kind(2 + 1))
def g(p: Literal): return __groups(p)
print(g(r"(\w+)=(\w+)"), g(r"(?:a)(b)[(]\((?P<x>c)"), g(r"[]()]()"))
def h(x, axis: Literal = None):
    if isinstance(axis, int): return axis + 1
    elif isinstance(axis, tuple): return axis[0]
    else: return "none"
print(h(1), h(1, 4), h(1, axis=(7, 8)), h(1, None), [h(1, axis=i) for i in range(2)])
class A:
    def f(self, flag: Literal = False):
        if flag: return "yes"
        return 0
print(A().f(), A().f(True), A().f(flag=True))
f = total
print(f([3, 4], keep=True), list(map(total, [[1], [2, 3]])))
def loop(n: Literal, *xs): return (n, len(xs))
print(loop(3, 1, 2))
def zeros(shape: Items, fill: Literal = 0):
    if isinstance(shape, tuple): return len(shape) * 10 + shape[0]
    else: return shape
n = 3
print(zeros([2, n]), zeros((n, 1, 1)), zeros(n), zeros(shape=[n]))
def ax2(axes: Literal = 2):
    if isinstance(axes, int): return axes
    elif isinstance(axes[0], list): return (len(axes[0]), axes[1][0])
    else: return "pair"
print(ax2(), ax2(1), ax2(([1, 0], [0, 1])), ax2((1, 0)), ax2([[1], [2]]))
