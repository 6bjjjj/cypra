# out[-1] and out[len(out) - 1] are one element
def fill(out: list[int], a: int, b: int):
    parallel for i in range(a, b):
        out[i] = i
xs = [0] * 6
fill(xs, 0, 6)
print(xs)
fill(xs, -3, 0)
print(xs)
fill(xs, -2, 5)
print(xs)
