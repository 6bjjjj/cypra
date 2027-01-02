# error: spawned code uses the global variable 'TABLE', which other threads may change
# A global list is no constant when a C function writes into it, also by its address.
extern "string.h" def memset(to: ptr, value: i32, n: int) -> ptr threadsafe changes to
TABLE = [1, 2, 3, 4]
def work() -> int:
    n = 0
    for i in range(1000): n += TABLE[i & 3]
    return n
def main():
    t = spawn work()
    memset(TABLE, i32(0), 32)
    print(t.join())
main()
