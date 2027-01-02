# error: 'put' changes an object that other threads can see
# an address leads to its list, also in a function of the program
extern "t.h" def t_add(p: ptr, n: int) threadsafe changes p
def put(q: ptr, n: int): t_add(q, n)
def main():
    xs = [0] * 4
    parallel for i in range(100000): put(xs, 4)
    print(xs)
main()
