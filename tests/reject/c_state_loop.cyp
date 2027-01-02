# error: data race: a parallel loop calls the C function 'srand', and its declaration does not say that several threads may call it at the same time
# A C function may keep state that all threads share; only its declaration can tell.
extern "stdlib.h" def srand(seed: u32)
def start(i: int): srand(u32(i))
def main():
    parallel for i in range(8): start(i)
main()
