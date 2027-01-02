# What atexit gets is called when the main program has ended, so RESULT has its value by then, also for a function of the same type that starts a task
import atexit
def bye(): print("bye")
atexit.register(bye)
RESULT = 7
def work() -> int: return RESULT
def start():
    t = spawn work()
    print(t.join())
jobs = {"start": start, "stop": bye}
jobs["start"]()
