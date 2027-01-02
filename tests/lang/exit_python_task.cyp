# The program ends while a task still reads a large list of the main thread. Python is taken down first; the memory of the list has to stay until the process ends
import python.math as math
ROWS = [[i, 1] for i in range(3000000)]
def work() -> int:
    n = 0
    for k in range(100000):
        for r in ROWS: n += r[0] + len(r)
        if n < 0: print("odd")
    return n
t = spawn work()
print(math.sqrt(4.0))
