# error: which may be 'dice', and that calls the C function 'rand'
extern "stdlib.h" def rand() -> i32
def dice() -> int: return int(rand()) % 6
def one() -> int: return 1
def work(f: fn() -> int) -> int: return f()
def main():
    a, b = spawn work(one), spawn work(dice)
    print(a.join(), b.join())
main()
