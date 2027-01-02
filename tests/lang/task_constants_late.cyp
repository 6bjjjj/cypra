# Here a function value of the same type may have started the task before SIZE gets its value
def part(q: Channel[int]): q.send(SIZE)

def quiet(q: Channel[int]) -> int: return 1
def starts(q: Channel[int]) -> int:
    spawn part(q)
    return 2

def first(ways: list[fn(Channel[int]) -> int], q: Channel[int]) -> int: return ways[1](q)

results = Channel[int](1)
n = first([quiet, starts], results)
SIZE = n + 5
print(results.recv())
