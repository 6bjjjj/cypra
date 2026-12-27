# error: spawned code uses the global variable 'X'
# assigned once, but in a function that runs when the task may run already
def work() -> int:
    try: return X
    except NameError: return 0
def later():
    global X
    X = 5
def main():
    t = spawn work()
    later()
    print(t.join())
main()
