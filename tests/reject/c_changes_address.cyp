# error: 'clear' changes an object that other threads can see
# the address goes through a function of the program
extern "string.h" def memset(to: ptr, value: i32, n: int) -> ptr threadsafe changes to
def clear(p: ptr, n: int): memset(p, i32(0), n * 8)
def main():
    a = [1] * 64
    parallel for i in range(8): clear(a, 64)
    print(a[0])
main()
