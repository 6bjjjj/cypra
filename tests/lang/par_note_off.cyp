# CYPRA_NOTES=off: nothing is said; the result is the same
import os
os.environ["CYPRA_NOTES"] = "off"
def fill(out: list[int]):
    parallel for i in range(-2, 3): out[i] = i
xs = [9] * 4
fill(xs)
print(xs)
