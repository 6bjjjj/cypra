# error: data race: a C function changes a list that other threads can see inside a parallel loop
extern "string.h" def memset(to: ptr, value: i32, n: int) -> ptr threadsafe changes to
def main():
    a = [0] * 64
    parallel for i in range(8): memset(a, i32(0), 64)
    print(a[0])
main()
