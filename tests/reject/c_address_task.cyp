# error: the address of a list cannot be sent to another thread
# the list may end before the task looks at it
extern "t.h" def t_sum(p: ptr, n: int) -> int threadsafe
def work(p: ptr, n: int) -> int: return t_sum(p, n)
def make():
    xs = [5] * 1000
    p: ptr = xs
    return spawn work(p, 1000)
print(make().join())
