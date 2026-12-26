import time, threading
from concurrent.futures import ThreadPoolExecutor, as_completed, wait, FIRST_COMPLETED, TimeoutError
def f(x): return x * x
def slow(t, name="x"):
    time.sleep(t)
    return name + str(t)
def bad(x): raise ValueError(f"bad {x}")
def nothing(x): log.append(x)
log = []
with ThreadPoolExecutor(max_workers=4) as ex: print(list(ex.map(f, range(5))), list(ex.map(pow, [2, 3], [5, 2])))
with ThreadPoolExecutor(max_workers=3) as ex:
    fs = [ex.submit(slow, t, name="n") for t in (0.6, 0.2, 0.4)]
    print([g.result() for g in as_completed(fs)], fs[0].done(), fs[0].result())
    e = ex.submit(bad, 5)
    print(e.exception(), type(e.exception()).__name__)
    try: e.result()
    except ValueError as x: print("caught", x)
    n = ex.submit(nothing, 7)
    print(n.result(), log)
    n.add_done_callback(lambda fut: print("callback", fut.done()))
# what happens first is decided by events, not by the speed of the machine
started, first, second = threading.Event(), threading.Event(), threading.Event()
def held(gate, text):
    started.set()
    gate.wait()
    return text
with ThreadPoolExecutor(2) as ex:
    a = ex.submit(held, second, "a")
    started.wait()
    b, c = ex.submit(held, first, "b"), ex.submit(held, first, "c")
    print(c.cancel(), c.cancelled(), a.running())
    first.set()
    done, pending = wait([a, b], return_when=FIRST_COMPLETED)
    print(len(done), len(pending))
    try: a.result(timeout=0.001)
    except TimeoutError: print("too slow")
    second.set()
    print(a.result())
all_ten = threading.Barrier(10)
def meet(i):
    all_ten.wait() # nobody goes on before ten are at work at the same time
    return i
with ThreadPoolExecutor(10) as ex: print(list(ex.map(meet, range(10))))
try:
    with ThreadPoolExecutor() as ex: list(ex.map(bad, [1, 2]))
except ValueError as x: print("from map", x)
try: ex.submit(f, 1)
except RuntimeError as x: print(x)
