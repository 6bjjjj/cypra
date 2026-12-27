# error: data race
struct C:
    n: int
def main():
    shared = [(C(0), 1)]
    parallel for i in range(1000000):
        shared[0][0].n += 1
    print(shared[0][0].n)
