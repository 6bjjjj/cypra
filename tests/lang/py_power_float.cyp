# base ** n next to a float: n may be negative, and the result may be larger than an int
def scale(x: float, n: int) -> float: return x * 10 ** n
def scale2(x: float, n: int) -> float: return x * pow(10, n)
def share(n: int) -> float: return 1 / 2 ** n
def alone(b: int, n: int) -> float: return 1.0 * b ** n
print([scale(2.5, n) for n in range(-5, 6)], scale(1.0, 25), scale(3.0, -30))
print([scale2(1.5, n) for n in (-2, 0, 2, 19, 20, 22)], [share(n) for n in (-3, 0, 5, 62, 63, 64, 100)])
print(alone(2, -1), alone(-2, -3), alone(-1, -5), alone(0, 0), alone(7, 25), alone(-3, 41), alone(3, 39), alone(10, 18))
for b, n in ((0, -1), (10, 400), (0, -2)):
    try: print(alone(b, n))
    except ZeroDivisionError as e: print("ZeroDivisionError", e)
    except OverflowError as e: print("OverflowError")
total = 0.0
for k in range(6): total += 9 ** -k
print(total, 2 ** 10, 1.0 + 2 ** 3, 2 ** 3 / 4, 10 ** -2)
def square(x: float, n: int) -> float: return x + n ** 2
print(square(0.5, 3), square(0.0, 4000000000), square(1.0, -5), [0.5 * k ** 3 for k in range(-3, 4)], 0.25 * 3 ** 60)
