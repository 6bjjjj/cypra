# Python calls go(), which starts a task that reads LIMIT, before LIMIT has a value: refused, also when another function value is called on the way
import python.functools as functools
def work() -> int: return LIMIT
def go(a: int, b: int) -> int:
    t = spawn work()
    print("the task reads", t.join())
    return a + b
ways: list[fn(str) -> str] = [lambda s: s + "!"]
def main():
    print(functools.reduce(go, [1, 2, 3]))
    print(ways[0]("x"))
main()
LIMIT = len(ways[0]("abc"))
print(LIMIT)
