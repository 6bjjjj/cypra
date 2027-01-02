# C calls a function out of a list: the task that it starts could read LIMIT before it has its value
extern "functions_inside.h" def run_all(fs: list[fn() -> int]) -> int
def work() -> int: return LIMIT
tasks: list[Task[int]] = []
def go() -> int:
    tasks.append(spawn work())
    return 1
def choose() -> fn() -> int: return go
run_all([go])
LIMIT = len("1234567")
print(tasks[0].join())
