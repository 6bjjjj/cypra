# error: cannot tell the type of this value yet
# the task calls a function value, and that one reads TABLE, which gets its value while the task is running
def size() -> int: return len(TABLE)
def work(f: fn() -> int) -> int: return f()
t = spawn work(size)
TABLE: list[int] = [1, 2, 3]
print(t.join())
