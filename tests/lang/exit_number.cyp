import atexit, sys, threading
class Room:
    def __enter__(self): return self
    def __exit__(self, *a): print("room is left")
def quiet(): raise SystemExit(99)       # ends the thread only
atexit.register(print, "last")
@atexit.register
def wrong(): sys.exit(8)                # is reported and changes nothing
t = threading.Thread(target=quiet)
t.start()
t.join()
print("thread is over", t.is_alive())
def leave():
    try:
        with Room(): raise SystemExit(5)
    except ValueError: print("never")
    finally: print("finally")
try: leave()
except Exception: print("never")
print("never")
