# WRONG RESULT: 'count = count + 1' in a function silently creates a local variable that starts from the global's value.
# expected: a compile error as for 'count += 1': "'count' is a global variable; this would create a local one", hint: add 'global count'
#           (Python: UnboundLocalError)
# actual:   compiles; the last line prints 0
count = 0
def inc():
    count = count + 1
inc()
inc()
print(count)
