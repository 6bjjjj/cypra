# error: spawned code uses the global variable 'g'
struct P:
    n: int
    def bump(self): self.n += 1
g = P(0)
def reader() -> int: return g.n
def main():
    t = spawn reader()
    g.bump()
    print(t.join())
main()
