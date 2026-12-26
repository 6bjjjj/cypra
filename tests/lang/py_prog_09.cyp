import random
import math

class Particle:
    def __init__(self, x, y, vx, vy):
        self.x = x
        self.y = y
        self.vx = vx
        self.vy = vy

    def step(self, dt):
        self.x += self.vx * dt
        self.y += self.vy * dt
        if self.x < 0 or self.x > 10:
            self.vx = -self.vx
        if self.y < 0 or self.y > 10:
            self.vy = -self.vy

    def energy(self):
        return 0.5 * (self.vx ** 2 + self.vy ** 2)

ps = [Particle(i, 10 - i, math.cos(i), math.sin(i)) for i in range(5)]
for step in range(100):
    for p in ps:
        p.step(0.1)
print(f"{sum(p.energy() for p in ps):.6f}")
print(f"{ps[2].x:.4f} {ps[2].y:.4f}")

def bank(balance, rate, years):
    history = []
    for year in range(1, years + 1):
        balance *= 1 + rate / 100
        history.append((year, round(balance, 2)))
    return history

for y, b in bank(1000, 5, 4):
    print(y, b)

def collatz(n):
    steps = 0
    while n != 1:
        n = n // 2 if n % 2 == 0 else 3 * n + 1
        steps += 1
    return steps

print(max(range(1, 1000), key=collatz))

def simulate(n):
    state = 12345
    hits = 0
    for _ in range(n):
        state = (state * 1103515245 + 12345) % 2147483648
        x = state / 2147483648
        state = (state * 1103515245 + 12345) % 2147483648
        y = state / 2147483648
        if x * x + y * y <= 1:
            hits += 1
    return 4 * hits / n

print(simulate(10000))
queue = [3, 1, 2]
queue.sort(reverse=True)
print(queue, sorted(queue), queue[0])
def newton(f, df, x0, tol=1e-10):
    x = x0
    for i in range(50):
        fx = f(x)
        if abs(fx) < tol:
            return x, i
        x = x - fx / df(x)
    return None
print(newton(lambda x: x ** 2 - 2, lambda x: 2 * x, 1.0))
