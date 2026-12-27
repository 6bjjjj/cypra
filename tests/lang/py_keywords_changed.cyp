# **kwargs that the function changes is passed on with these changes, and any() and all() over *args stop where they are decided.
def show(size: int = 1, color: int = 2, **more: int) -> str:
    return f"{size}/{color}/{sorted(more.items())}"
def plain(size: int = 1, color: int = 2) -> str:
    return f"{size}/{color}"
def popped(**kw) -> str:
    quiet = kw.pop("quiet", 0)
    return f"{quiet} " + plain(**kw)
def early(**kw) -> str:
    a = plain(**kw)
    kw["size"] = 9
    b = plain(**kw)
    del kw["size"]
    return a + " " + b + " " + plain(**kw)
def maybe(flag: bool, **kw) -> str:
    if flag:
        kw["color"] = 7
    elif "size" in kw:
        kw.pop("size")
    return plain(**kw) + str(sorted(kw))
def loop(**kw) -> str:
    out = ""
    for k in range(3):
        out += plain(**kw) + " "
        kw["size"] = k
    return out
def more(**kw) -> str:
    kw.update(size=5, other=1)
    kw.setdefault("color", 3)
    return show(**kw)
def every(**kw) -> str:
    for k in list(kw): kw[k] = kw[k] * 2
    return plain(**kw)
def merged(**kw) -> str:
    kw = {"color": 8, **kw}
    return plain(**kw)
def tried(**kw) -> str:
    try:
        kw["size"] = int("x")
    except ValueError:
        kw["color"] = 0
    return plain(**kw)
def odd(**kw) -> str:
    kw["what"] = 1
    try: return plain(**{"size": 1}) if False else show(**kw)
    except TypeError as e: return str(e)
def mixed(**kw) -> str:
    kw["size"] = 4
    return both(**kw)
def both(size: int, rate: float = 0.5) -> str:
    return f"{size} {rate}"
def same(**kw) -> str:
    return plain(**kw) + str(len(kw))
def add(**kw) -> int:
    kw["n"] += 1
    return one(**kw)
def one(n: int, k: int = 0) -> int: return n * 10 + k
def cleared(**kw) -> str:
    kw.clear()
    return plain(**kw)
print(popped(quiet=3, size=2), popped(size=2), popped(), popped(quiet=1))
print(early(size=4, color=5), early(size=1))
print(maybe(True, size=3), maybe(False, size=3), maybe(False, color=1), maybe(True))
print(loop(), loop(size=8, color=9))
print(more(), more(color=1, size=0))
print(every(size=2, color=3), every(), merged(size=2), merged(color=1), tried(size=3), tried(), odd(size=2))
print(mixed(), mixed(size=1), same(size=1), same(), add(n=1), add(n=2, k=3), cleared(size=3))
def table(**opts: int) -> list[str]:
    opts.setdefault("width", 80)
    return [f"{k}={v}" for k, v in opts.items()]
print(table(), table(a=1), table(width=2))
def gen(*args) -> list[bool]:
    return [any(str(a) == "a" for a in args), all(a for a in args), any(not a for a in args), all(str(a) for a in args)]
print(gen(1, "a", 2.5), gen(1, "", None), gen(0))
def f(a: int, b: int = 2, *rest: int, c: int = 5) -> int: return a + b * 10 + c * 100 + sum(rest)
def deco(fn):
    def run(*args, **kwargs):
        if "debug" in kwargs: print("debug", kwargs.pop("debug"))
        return fn(*args, **kwargs)
    return run
@deco
def g(x: int, y: int = 1) -> int: return x * y
print(g(3), g(3, y=4), g(x=5, debug=1), g(2, 3, debug=0))
def opts(**o):
    o = {"a": 1, **o}
    return sorted(o.items())
print(opts(), opts(b=2), opts(a=5))
def defaults(**kwargs):
    kwargs.setdefault("c", 7)
    return f(1, **kwargs)
print(defaults(), defaults(c=1), defaults(b=3))
def fwd(name, **kw):
    timeout = kw.pop("timeout", 30)
    retries = kw.pop("retries", 3)
    return f"{name} {timeout} {retries} {len(kw)}"
print(fwd("x"), fwd("y", timeout=5), fwd("z", retries=1, timeout=2, other=9))
def none_default(x=None, **kw):
    if x is None: kw["b"] = 4
    return f(0, **kw)
print(none_default(), none_default(1), none_default(b=1))
def walk(**kw):
    for k, v in kw.items(): print(k, v, end=";")
    print(len(kw))
walk(); walk(a=1)
