# map() with a method beside a list in zip(): the method gives the field another list, and the loop goes on with the old one
class Pool:
    def __init__(self) -> None:
        self.free = [k for k in range(5000)]
        self.size = 5000
    def refill(self, k: int) -> int:
        self.free = [-k] * (5000 + k)
        self.size = len(self.free)
        return self.size

def use(p: Pool) -> str:
    out = ""
    for slot, size in zip(p.free, map(p.refill, range(1, 7))):
        out += f"{slot}/{size} "
    return out

pool = Pool()
print(use(pool))
print(pool.size, pool.free[0], pool.free[-1])
