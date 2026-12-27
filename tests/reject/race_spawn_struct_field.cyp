# error: spawned code uses the global variable 'g'
struct P:
    n: int
g = P(0)
def reader() -> int: return g.n
def main():
    t = spawn reader()
    g.n += 1
    print(t.join())
main()
