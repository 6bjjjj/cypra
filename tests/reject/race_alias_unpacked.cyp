# error: spawned code uses the global variable 'G'
G = [[0], [1]]
A, B = G
def work() -> int:
    seen: set[int] = set()
    for _ in range(3000000): seen.add(len(G[0]))
    return len(seen)
def main():
    t = spawn work()
    while not t.done(): A.append(1)
    print("different lengths seen by the task:", t.join())
main()
