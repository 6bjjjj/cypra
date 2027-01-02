# error: a C function changes something that other threads can see
# a list of lists leads to all of them
extern "t.h" def t_lladd(a: list[list[int]]) threadsafe changes a
def main():
    xs = [0] * 4
    parallel for i in range(100000): t_lladd([xs])
    print(xs)
main()
