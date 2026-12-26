# Measuring how long a piece of code takes, like Python's timeit.
#
#     import timeit
#     print(timeit.timeit(lambda: sum(range(100)), number=10000))             # seconds for all calls
#     print(min(timeit.repeat(work, number=1, repeat=5)))
#     t = timeit.Timer(work);  n, seconds = t.autorange()
#
# The code is a function or lambda: a text of code, as in timeit.timeit("x = 1"), cannot be compiled while the program runs and raises
# NotImplementedError then. (No error of the compiler: many programs have such a line in a function that nobody calls.) A result
# that nobody uses may be optimised away: let the function return it.

import time as _time

default_number = 1000000
default_repeat = 5
def default_timer() -> float: return _time.perf_counter()
_last = [""]
def _once(f):
    r = f()
    if r is None: pass
    else: _keep(r)
# Makes the result count as used
@noinline
def _keep(r):
    if _last[0] == "never": print(r)
def timeit(stmt, setup=None, timer: (fn() -> float)? = None, number: int = 1000000) -> float:
    if isinstance(stmt, str) or isinstance(setup, str): raise NotImplementedError("timeit takes a function or a lambda, not a text of code: timeit.timeit(lambda: work(5), number=100)")
    else:
        if setup is not None: setup()
        clock = timer ?? _time.perf_counter
        start = clock()
        for _ in range(number): _once(stmt)
        return clock() - start
def repeat(stmt, setup=None, timer: (fn() -> float)? = None, repeat: int = 5, number: int = 1000000) -> list[float]: return [timeit(stmt, setup, timer, number) for _ in range(repeat)]
class Timer[F]:
    _f: F
    def __init__(self, stmt: F, setup=None):
        self._f = stmt
        if isinstance(setup, str): raise NotImplementedError("timeit takes a function or a lambda, not a text of code")
        elif setup is not None: setup()
    def timeit(self, number: int = 1000000) -> float: return timeit(self._f, None, None, number)
    def repeat(self, repeat: int = 5, number: int = 1000000) -> list[float]: return [self.timeit(number) for _ in range(repeat)]
    # A number of calls that takes at least 0.2 seconds, and the time for it
    def autorange(self) -> (int, float):
        n = 1
        while True:
            for k in [1, 2, 5]:
                t = self.timeit(n * k)
                if t >= 0.2: return (n * k, t)
            n *= 10
