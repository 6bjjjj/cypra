# error: spawned code uses the global variable 'K'
G = [[0]]
H: list[list[int]] = []
def setup(): H.append(G[0])
setup()
K = [H[0]]
def work() -> int: return len(K[0])
def change(): G[0].append(1)
def main():
    t = spawn work()
    change()
    print(t.join())
main()
