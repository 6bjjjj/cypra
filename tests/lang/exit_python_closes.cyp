# What the program still holds of Python at its end is given back: __del__ runs, and a file gets its text
import atexit, os
import python.builtins as b
ns = b.dict()
b.exec("""
import os, tempfile
NAME = os.path.join(tempfile.gettempdir(), "cypra_exit_closes_%d.txt" % os.getpid())
class Loud:
    def __init__(self, n): self.n = n
    def __del__(self): print('closed', self.n)
class Last:
    def __init__(self): self.f = open(NAME, "w"); self.f.write("text that was still in the buffer")
    def __del__(self):
        self.f.close()
        with open(NAME) as f: print(f.read())
        os.remove(NAME)
""", ns)
x = ns["Loud"](1)
y = ns["Last"]()
atexit.register(lambda: print("atexit"))
print("end")
