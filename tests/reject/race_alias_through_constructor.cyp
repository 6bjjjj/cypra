# error: spawned code uses the global variable 'H'
G = [0]
class Holder:
    xs: list[int]
    def __init__(self): self.xs = G
H = Holder()
def work() -> int:
    seen: set[int] = set()
    for _ in range(3000000): seen.add(len(H.xs))
    return len(seen)
def main():
    t = spawn work()
    while not t.done(): G.append(1)
    print("different lengths seen by the task:", t.join())
main()
