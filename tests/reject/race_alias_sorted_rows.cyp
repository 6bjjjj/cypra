# error: spawned code uses the global variable 'H'
G = [[2], [1]]
H = sorted(G)
def work() -> int: return len(H[0])
def change(): G[1].append(1)
def main():
    t = spawn work()
    change()
    print(t.join())
main()
