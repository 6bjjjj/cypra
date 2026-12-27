# error: spawned code uses the global variable 'PTS'
struct P:
    n: int
    def bump(self): self.n += 1
PTS = [P(0)]
def reader() -> int: return PTS[0].n
def main():
    t = spawn reader()
    PTS[0].bump()
    print(t.join())
main()
