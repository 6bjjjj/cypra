# A function that nobody calls does not count for the race check
struct Material:
    texture: int
TABLE: list[Material] = [Material(1), Material(2)]
def unused(f: fn(int, int) -> float) -> list[float]: return [f(i % 4, i // 4) for i in range(16)]
def work() -> int: return TABLE[1].texture
t = spawn work()
print(t.join())
