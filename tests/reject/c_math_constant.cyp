# error: spawned code uses the global variable 'E0'
# frexp() of math.h writes into its list
extern "math.h" def frexp(x: float, e: ptr) -> float
E0 = [i32(7)]
def work(n: int) -> int:
    bad = 0
    for i in range(n):
        if E0[0] != i32(7): bad += 1
    return bad
t = spawn work(1000)
frexp(4.0, E0)
print(t.join())
