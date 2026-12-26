"""An operand that always raises, in every place where a value can stand: what comes before it runs, then the exception comes"""


def say(x):
    print("before", x, end=" ")
    return x


def tries(what, f):
    try:
        print(what, f())
    except TypeError as e:
        print(what, "TypeError:", e)


def twice(k):
    return k * 2


class Box:
    def __init__(self, v):
        self.v = v

    def get(self, k):
        return k

    def __call__(self, k):
        return k

    @staticmethod
    def make(v):
        return Box(v)


class Lid(Box):
    def get(self, k):
        return self.v


def walrus(x: str):
    if q := x - 1:
        print(q)


def run(n: int, x: str):
    tries("constructor", lambda: Box(x - 1).v)
    tries("method of an object", lambda: Box(say(1)).get(x - 1))
    tries("object as a function", lambda: Box(1)(x - 1))
    tries("static method", lambda: Box.make(x - 1).v)
    tries("either method", lambda: [b.get(x - 1) for b in (Box(1), Lid(2))])
    tries("hash", lambda: hash(x - 1))
    tries("walrus", lambda: walrus(x))
    tries("tuple", lambda: (say(1), x - 1))
    tries("nested", lambda: ((1, x - 1), say(2)))
    tries("list", lambda: [x - 1])
    tries("mixed list", lambda: [say(1), len(n), 3])
    tries("dict", lambda: {say("k"): x - 1})
    tries("key", lambda: {x - 1: 1})
    tries("set", lambda: {x - 1, 2})
    tries("argument", lambda: twice(x - 1))
    tries("operator", lambda: say(1) + (x - 1))
    tries("left", lambda: (x - 1) * 2)
    tries("minus", lambda: -(x - 1))
    tries("not", lambda: not (x - 1))
    tries("and", lambda: n > 0 and x - 1)
    tries("compare", lambda: say(1) < len(n) < 3)
    tries("attribute", lambda: (x - 1).real)
    tries("method", lambda: (x - 1).strip())
    tries("text", lambda: f"{say(1)} {x - 1}")
    tries("index", lambda: [1, 2][n - x])
    tries("choice", lambda: x - 1 if n > 0 else 1)
    tries("other choice", lambda: x - 1 if n < 0 else 1)
    tries("comprehension", lambda: [(i, x - 1) for i in range(2)])
    tries("no round", lambda: [(i, x - 1) for i in range(0)])
    tries("concatenation", lambda: [1] + [x - 1])


print(Box(0).get(1), Lid(2).get(1), Box(0)(3), Box.make(4).v)
run(3, "b")
total = 1
try:
    total += "b" - 1
except TypeError as e:
    print(total, e)
