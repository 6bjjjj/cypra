# error: spawned code uses the global variable 'P'
# an address is never a constant: its list may change
extern "t.h" def t_sum(p: ptr, n: int) -> int threadsafe
G = [1, 2, 3]
P: ptr = G
def work() -> int: return t_sum(P, 3)
t = spawn work()
G[0] = 7
print(t.join())
