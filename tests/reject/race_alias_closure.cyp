# error: spawned code uses the global variable 'H'
G = [[0]]
def outer():
    row = G[0]
    def inner() -> list[int]: return row
    return [inner()]
H = outer()
def work() -> int: return len(H[0])
def change(): G[0].append(1)
def main():
    t = spawn work()
    change()
    print(t.join())
main()
