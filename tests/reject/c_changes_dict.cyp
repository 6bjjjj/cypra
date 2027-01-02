# error: a C function changes something that other threads can see
# dicts, too
extern "t.h" def t_dict(d: dict[int, int]) threadsafe changes d
def main():
    d = {1: 2}
    parallel for i in range(100000): t_dict(d)
    print(d)
main()
