# UNSOUND (data race): spawned code may assign a global variable of an immutable type.
# expected: compile error: spawned code uses the global variable 'g', which other threads may change (SPEC section 11)
# actual:   compiles; two threads write 'g' at the same time. Reading a mutable global is rejected, assigning one is not.
g = 0
def work(n: int):
    global g
    for i in range(n):
        g = i
t = spawn work(1000000)
g = -1
t.join()
print(g)
