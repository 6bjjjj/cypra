# error: giving a function value to a C function
# the C function may call what it gets
extern "t.h" def t_call(f: fn() -> int) -> int threadsafe
def main():
    xs = [0]
    def add() -> int:
        xs[0] += 1
        return xs[0]
    parallel for i in range(100000): t_call(add)
    print(xs[0])
main()
