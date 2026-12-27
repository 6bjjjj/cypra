# the function value of the task has another type than the lambda that reads SCALE
def square(x: int) -> int: return x * x
def run(f: fn(int) -> int, n: int) -> int: return sum(f(i) for i in range(n))
t = spawn run(square, 5)
SCALE = t.join() * 2
show: fn(str) -> str = lambda s: s + str(SCALE)
print(show("a"))
