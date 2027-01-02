# error: data race: spawned code calls the C function 'rand', and its declaration does not say that several threads may call it at the same time
extern "stdlib.h" def rand() -> i32
def work() -> int: return int(rand())
def main():
    t = spawn work()
    print(rand() >= 0, t.join() >= 0)
main()
