# error: spawned code uses the global variable 'H'
G = [[0], [1]]
def rows():
    for r in G: yield r
H = list(rows())
def work() -> int: return len(H[0])
def change(): G[0].append(1)
def main():
    t = spawn work()
    change()
    print(t.join())
main()
