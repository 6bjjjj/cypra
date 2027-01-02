# C calls a function out of a list in two tasks: both tasks would change the same list
extern "functions_inside.h" def run_all(fs: list[fn() -> int]) -> int threadsafe
total = [0]
def add() -> int:
    for _ in range(1000): total[0] += 1
    return 1
def work() -> int: return run_all([add])
a = spawn work()
b = spawn work()
print(a.join() + b.join(), total[0])
