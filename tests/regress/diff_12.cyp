# expected (Python): 3 3.0   -- actual: compile error "unsupported operand types for '&': int and float"
# same cause as bug_11; with a positive literal (i & 5) it compiles
i = 7
x: float = i & -5
print(int(x), float(i & -5))
