# error: 'f' has no parallel loop for the graphics card
@gpu
def f(n: int) -> int: return n * 2
print(f(3))
