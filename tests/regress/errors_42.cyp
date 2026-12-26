# MISSING: a RecursionError ends the program although 'except Exception' (or a bare except) is around it, 'finally' blocks do not run,
# and its report has no file and line (without --debug). An uncaught MemoryError of a failed allocation has no position either.
# expected (Python): prints "caught recursion"
# actual: "RecursionError: stack overflow", no position, exit code 1
def rec(n: int) -> int: return rec(n + 1) + 1
try:
    rec(1)
except Exception as e:
    print("caught recursion")
finally:
    print("cleanup")
