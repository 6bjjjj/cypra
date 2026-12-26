# A name gets a value of another type inside a try or an if, as in `arg = int(arg)`; optional parameters get their defaults with
# `x if x else d`, `x or d` (compared with Python).
def parse(arg):
    try:
        arg = int(arg)
    except ValueError:
        arg = 0
    return arg
print(parse("12"), parse("x"))

def checked(arg):
    try:
        arg = int(arg)
    except ValueError:
        arg = 0
    finally:
        print("checked")
    return arg * 2
print(checked("21"), checked("z"))

def by_test(v):
    if v.isdigit():
        v = int(v)
    else:
        v = -1
    return v + 1
print(by_test("41"), by_test("q"))

def returns_early(s):
    try:
        s = float(s)
    except ValueError:
        return None
    return s / 2
print(returns_early("3"), returns_early("w"))

def to_list(text):
    try:
        text = text.split(",")
    except AttributeError:
        text = []
    return len(text)
print(to_list("a,b,c"))

def with_else(x):
    try:
        x = int(x)
    except ValueError:
        x = 0
    else:
        x += 100
    return x
print(with_else("1"), with_else("y"))

def in_loop(items):
    out = []
    for it in items:
        v = it
        try:
            v = int(v)
        except ValueError:
            v = -1
        out.append(v)
    return out
print(in_loop(["1", "x", "3"]))

def in_loop_if(items):
    total = 0
    for it in items:
        v = it
        if v.isdigit():
            v = int(v) * 2
        else:
            v = 0
        total += v
    return total
print(in_loop_if(["1", "x", "3"]))

def loop_then_convert(n):
    for i in range(3):
        try:
            k = int(n)
        except ValueError:
            k = -1
        n = str(k + i)
    return n
print(loop_then_convert("5"))

def upper_or_default(s=None):
    s = s if s else "default"
    return s.upper()
print(upper_or_default(), upper_or_default("x"))

def upper_or(s=None):
    s = s or "default"
    return s.upper()
print(upper_or(), upper_or("y"))

def keyed(items=None, key=None):
    items = items if items is not None else []
    key = key or (lambda v: v)
    def add(v):
        items.append(key(v))
    add(3)
    add(1)
    return items
print(keyed(), keyed([9], lambda v: -v))

def limited(limit=None):
    limit = 10 if limit is None else limit
    return [v for v in range(20) if v < limit][-1]
print(limited(), limited(4))
