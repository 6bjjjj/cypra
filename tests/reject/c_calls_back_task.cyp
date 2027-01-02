# error: a function value, which may be 'rand', and that calls the C function 'rand'
# the C function may call what it gets, also another C function
extern "t.h" def t_call(f: fn() -> i32) -> int threadsafe
extern "stdlib.h" def rand() -> i32
def work(n: int) -> int:
    for i in range(n): t_call(rand)
    return n
t = spawn work(1000)
print(t.join())
