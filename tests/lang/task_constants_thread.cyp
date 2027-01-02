# A thread runs start() at once, before LIMIT has a value: refused
import threading
def work() -> int: return LIMIT
def hello():
    t = spawn work()
    print("task", t.join())
th = threading.Thread(target=hello)
th.start()
LIMIT = 7
th.join()
