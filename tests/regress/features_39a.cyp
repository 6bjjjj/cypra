# EXPECTED: [9, 8, 7, 6, 5, 4, 3, 2, 1, 0]
# ACTUAL:   error: data race (only a local list is changed)
class P:
    x: int
def main():
    ps = [P(i) for i in range(10)]
    out = [0] * 10
    parallel for i in range(10):
        best: list[P] = []
        for p in ps:
            if p.x > i: best.append(p)
        out[i] = len(best)
    print(out)
main()
