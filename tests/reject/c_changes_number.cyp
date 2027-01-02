# error: 'changes n' says nothing
# a number is copied
extern "t.h" def t_add(p: ptr, n: int) threadsafe changes n
xs = [0] * 4
t_add(xs, 4)
