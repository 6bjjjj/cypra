# error: a C function changes something that other threads can see
# objects change like lists
class Box:
    n: int = 0
extern "t.h" def t_obj(b: Box) threadsafe changes b
def main():
    b = Box()
    parallel for i in range(100000): t_obj(b)
    print(b.n)
main()
