# EXPECTED: 1, value error, stop, stop
# ACTUAL:   value error three times: a generator that raised resumes at its last yield
def g():
    yield 1
    raise ValueError("in gen")
def main():
    it = g()
    print(next(it))
    for k in range(3):
        try:
            print("got", next(it))
        except ValueError as e:
            print("value error", e)
        except StopIteration as e:
            print("stop")
main()
