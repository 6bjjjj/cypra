# error: spawned code uses the global variable 'H'
G: list[list[int]] = []
H = [[0], [1]]
def work() -> int: return len(H[0])
def change():
    G.append(H[0])
    G[-1].append(5)
def main():
    t = spawn work()
    change()
    print(t.join())
main()
