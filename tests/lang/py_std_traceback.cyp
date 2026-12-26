import atexit, traceback, sys, io
atexit.register(print, "bye", 1)
@atexit.register
def last(): print("last registered, first to run")
def bad(): raise ValueError("oops")
try: bad()
except ValueError:
    s = traceback.format_exc()
    print(s.splitlines()[0], s.splitlines()[-1], "bad" in s)
    buf = io.StringIO()
    traceback.print_exc(file=buf)
    print(buf.getvalue() == s)
try: {}["k"]
except KeyError as e:
    print(traceback.format_exception_only(e), "".join(traceback.format_exception(e)).splitlines()[-1])
    t, v, tb = sys.exc_info()
    print(t.__name__, v)
class Mine(Exception): pass
try: raise Mine("custom")
except Exception as e: print(traceback.format_exc().splitlines()[-1].split(".")[-1])
print("end")
