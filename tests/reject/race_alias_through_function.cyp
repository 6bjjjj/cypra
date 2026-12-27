# error: spawned code uses the global variable 'H'
G = [[0]]
def make(): return [G[0]]
H = make()
def work() -> int:
    seen: set[int] = set()
    for _ in range(3000000): seen.add(len(H[0]))
    return len(seen)
def main():
    t = spawn work()
    while not t.done(): G[0].append(1)
    print("different lengths seen by the task:", t.join())
main()
