# A list of structs whose elements are changed in place, directly and by a method, is no constant
struct P:
    x: int
    y: int
    def step(self): self.x += 1
struct Q:
    x: int
    y: int
table = [P(1, 2), P(3, 4)]
fixed = [Q(1, 2), Q(3, 4)]
def total() -> int: return sum(p.x * 10 + p.y for p in table) + sum(q.x for q in fixed)
print(total())
table[0].x = 7
table[1].step()
print(total(), table, fixed)
