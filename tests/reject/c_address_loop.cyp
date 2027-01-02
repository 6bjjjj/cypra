# error: a C function changes a list that other threads can see
# an address leads to its list, also in a variable
extern "t.h" def t_add(p: ptr, n: int) threadsafe changes p
xs = [0] * 4
p: ptr = xs
parallel for i in range(100000): t_add(p, 4)
print(xs)
