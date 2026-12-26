# EXPECTED: 8
# ACTUAL:   the C compiler rejects the generated code: 'env_' undeclared
def main():
    k = 2
    def f(n: int) -> int:
        if n <= 0: return 1
        s = 0
        parallel for i in range(k):
            s += f(n - 1)
        return s
    print(f(3))
main()
