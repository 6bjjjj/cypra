ADD, SUB, NEG = range(3)
LOW, MID, HIGH = range(10, 40, 10)
THREE, TWO, ONE = range(3, 0, -1)
A, *B = range(4)
X, Y = 5, 6
P, Q = [7, 8]
def step(op: int, x: int) -> int:
    if op == ADD: return x + 1
    elif op == SUB: return x - 1
    elif op == NEG: return -x
    return x + LOW * MID - HIGH
print([step(k, 5) for k in range(5)], A, B, X + Y, P * Q, THREE, TWO, ONE, LOW, HIGH)
def early() -> int: return LATE
LATE, LATER = range(2)
print(early(), LATER)
N = 77
try: M, N = range(3)
except ValueError as e: print("unpack")
def late() -> int: return N
print(late())
R, S = range(2)
R, S = range(5, 7)
def rs() -> int: return R * 10 + S
print(rs())
T, U = range(3, 5)
T += 1
def tu() -> int: return T * 10 + U
print(tu())
for V, W in [(1, 2), (3, 4)]: pass
def vw() -> int: return V + W
print(vw())
def loc() -> int:
    a, b, c = range(3)
    b += 5
    return a + b * c
print(loc())
