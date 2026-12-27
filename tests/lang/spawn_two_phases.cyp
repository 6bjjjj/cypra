# the second table is not known to the first task
def one() -> int: return len(FIRST)
def two() -> int: return len(FIRST) + len(SECOND)
FIRST = [1, 2, 3]
t = spawn one()
print(t.join())
SECOND = [x * 2 for x in FIRST]
u = spawn two()
print(u.join())
