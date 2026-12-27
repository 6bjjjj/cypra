# error: spawned code uses the global variable 'H'
class N:
    def __init__(self, v: int): self.v = v
A = N(1)
H = [A]
def work() -> int: return H[0].v
def change(): A.v += 1
def main():
    t = spawn work()
    change()
    print(t.join())
main()
