import contextlib, io, operator, string, time, platform, getpass, gc, sys, os
buf = io.StringIO()
with contextlib.redirect_stdout(buf):
    print("hidden", 1)
    print("too")
print(repr(buf.getvalue()))
with contextlib.ExitStack() as st:
    st.callback(print, "last")
    st.callback(print, "first", "of two")
    print("body")
print(operator.methodcaller("upper")("abc"), operator.methodcaller("split", ",")("a,b"), operator.index(5), operator.iadd([1], [2]), operator.itemgetter(1)([5, 6]))
print(string.Template("$who likes ${what}, $$5").substitute(who="Ali", what=3), string.Template("$a $b").safe_substitute({"a": 1}), string.Template("$a").substitute({"a": 1}, a=2), string.Formatter().format("{}-{x}", 1, x="y"))
try: string.Template("$zz").substitute(a=1)
except KeyError as e: print("KeyError", e)
print(time.process_time() >= 0, time.timezone == -time.localtime(1700000000).tm_gmtoff, time.gmtime(86400), time.gmtime(0)[0], tuple(time.gmtime(5))[5], time.daylight in (0, 1), platform.system() in ("Windows", "Linux", "Darwin"), platform.node() != "", platform.machine() != "", len(platform.python_version().split(".")), getpass.getuser() != "", gc.isenabled(), gc.collect() >= 0)
print(sys.version_info >= (3, 8), sys.version_info[0], sys.version_info.major, sys.version_info[:2] >= (3, 10), sys.maxsize, sys.float_info.max, sys.getrecursionlimit() > 0, sys.stdout.write("x\n"), sys.getsizeof(1) > 0, sys.stdout.encoding.lower())
sys.stdout.reconfigure(encoding="utf-8")
print(platform.platform().split("-")[0] == platform.system())
