# EXPECTED: [6, 8, 10]
# ACTUAL:   error: data race
def main():
    xs = [3, 4, 5]
    out = [0] * 3
    parallel for i, x in enumerate(xs):
        out[i] = x * 2
    print(out)
main()
