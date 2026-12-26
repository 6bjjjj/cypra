# WRONG RESULT: exit() inside try/finally or 'with' does not run the finally block / __exit__.
# expected (Python): prints "cleanup", exit code 5.   actual: prints nothing, exit code 5
def f():
    try:
        exit(5)
    finally:
        print("cleanup")
f()
