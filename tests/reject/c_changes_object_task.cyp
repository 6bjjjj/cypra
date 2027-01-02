# error: spawned code uses the global variable 'B'
# a C function without a word may change the object that it gets
class Box:
    n: int = 0
extern "t.h" def t_obj(b: Box)
B = Box()
def work() -> int: return B.n
t = spawn work()
t_obj(B)
print(t.join())
