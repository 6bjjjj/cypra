# C calls the function that another one gives back: the task that it starts could read LIMIT before it has its value
extern "functions_inside.h" def run_result(f: fn() -> fn() -> int) -> int
def work() -> int: return LIMIT
tasks: list[Task[int]] = []
def go() -> int:
    tasks.append(spawn work())
    return 1
def choose() -> fn() -> int: return go
run_result(choose)
LIMIT = len("1234567")
print(tasks[0].join())
