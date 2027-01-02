# The right way: the constant has its value before C starts a task, and functions that C calls in a task change nothing that others see
extern "functions_inside.h" def run_all(fs: list[fn() -> int]) -> int threadsafe
extern "functions_inside.h" def run_maybe(f: (fn() -> int)?) -> int threadsafe
extern "functions_inside.h" def run_held(h: Holder) -> int threadsafe
extern "functions_inside.h" def run_result(f: fn() -> fn() -> int) -> int threadsafe
class Holder:
    f: fn() -> int
LIMIT = len("1234567")
def work() -> int: return LIMIT
def two() -> int: return 2 * LIMIT
def go() -> int:
    t = spawn work()
    return t.join()
def choose() -> fn() -> int: return go
print(run_all([go, two]), run_maybe(go), run_maybe(None), run_held(Holder(go)), run_result(choose))
def inside() -> int: return run_all([two, two]) + run_held(Holder(two))
a = spawn inside()
b = spawn inside()
print(a.join() + b.join())
