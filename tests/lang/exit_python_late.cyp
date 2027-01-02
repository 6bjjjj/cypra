# Python is used for the first time behind atexit.register() and Thread.start(): all of them still run at the end, the threads first, Python last
import atexit, threading, time
def save(): print("saved")
atexit.register(save)
def late():
    time.sleep(0.05)
    atexit.register(print, "registered by the thread")
    print("late")
threading.Thread(target=late).start()
import python.atexit as theirs
theirs.register(lambda: print("the end of Python"))
print("main ends")
