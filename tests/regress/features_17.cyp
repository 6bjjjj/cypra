# EXPECTED: compile error
# ACTUAL:   compiles; 196481 instead of 3000001: recursive function that swaps its parameters
def f(a: list[int], b: list[int], n: int):
    if n == 0:
        a.append(1)
    else:
        f(b, a, n - 1)
def main():
    shared = [1]
    parallel for i in range(3000000):
        f([0], shared, 1)
    print(len(shared), "expected 3000001")
main()
