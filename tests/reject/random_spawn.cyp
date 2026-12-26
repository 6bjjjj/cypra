# error: spawned code uses the global variable
# The functions of random share one generator, which a task started with spawn cannot see: give it a Random(seed)
import random
def roll(n: int) -> int: return sum(random.randint(1, 6) for _ in range(n))
t = spawn roll(10)
print(t.join())
