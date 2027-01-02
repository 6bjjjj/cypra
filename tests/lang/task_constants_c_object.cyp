# C calls a function out of an object: the task that it starts could read LIMIT before it has its value
extern "functions_inside.h" def run_held(h: Base) -> int
class Base: pass
class Holder(Base):
    f: fn() -> int
def work() -> int: return LIMIT
tasks: list[Task[int]] = []
def go() -> int:
    tasks.append(spawn work())
    return 1
def choose() -> fn() -> int: return go
run_held(Holder(go))
LIMIT = len("1234567")
print(tasks[0].join())
