# C calls a function out of an object in two tasks: both tasks would change the same list
extern "functions_inside.h" def run_held(h: Holder) -> int threadsafe
class Holder:
    f: fn() -> int
total = [0]
def add() -> int:
    for _ in range(1000): total[0] += 1
    return 1
def work() -> int: return run_held(Holder(add))
a = spawn work()
b = spawn work()
print(a.join() + b.join(), total[0])
