# EXPECTED: 7, 2
# ACTUAL:   1, 2: 'self' points into the old buffer of the list after it grew; the store is lost
struct S:
    n: int
    def grow(self, xs: list[S]):
        for i in range(1000): xs.append(S(i))
        self.n = 7
def main():
    xs = [S(1)]
    xs[0].grow(xs)
    print(xs[0].n)
    ys = [S(1)]
    ys[0].n += 1
    print(ys[0].n)
main()
