# error: a C function changes a list that other threads can see
# also when the list may be missing
extern "t.h" def t_ladd(a: list[int]?) threadsafe changes a
def main():
    xs = [0] * 4
    parallel for i in range(100000): t_ladd(xs)
    print(xs)
main()
