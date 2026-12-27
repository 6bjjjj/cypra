# error: spawned code uses the global variable 'H'
class Keep:
    def __init__(self): self.xs: list[list[int]] = []
    def take(self, v: list[int]): self.xs.append(v)
G = [[0]]
H = Keep()
H.take(G[0])
def work() -> int: return len(H.xs[0])
def change(): G[0].append(1)
def main():
    t = spawn work()
    change()
    print(t.join())
main()
