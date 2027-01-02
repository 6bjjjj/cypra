# The thread registers the first function of atexit when the main program has ended already; what Python has registered must not get lost
import atexit, threading, time
import python.atexit as theirs
theirs.register(lambda: print("the end of Python"))
def late():
    time.sleep(0.05)
    atexit.register(print, "bye")
    print("late")
threading.Thread(target=late).start()
