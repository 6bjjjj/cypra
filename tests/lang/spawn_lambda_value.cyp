def square(x: int) -> int: return x * x
def run(f: fn(int) -> int, n: int) -> int: return sum(f(i) for i in range(n))
t = spawn run(square, 5)
r = t.join()
scale = r * 2
show: fn(str) -> str = lambda s: s + str(scale)
print(show("a"))
