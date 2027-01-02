# The function itself that atexit gets starts the task
import atexit
def work() -> int: return LIMIT
def bye():
    t = spawn work()
    print("task", t.join())
atexit.register(bye)
LIMIT = 7
