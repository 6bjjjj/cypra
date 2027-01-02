# error: uses the global variable 'N'
# the C function may call what it gets, and that changes a global list
extern "t.h" def t_call(f: fn() -> int) -> int threadsafe
N = [0]
def add() -> int:
    N[0] += 1
    return N[0]
def work(n: int) -> int:
    for i in range(n): t_call(add)
    return n
t = spawn work(1000)
print(t.join())
