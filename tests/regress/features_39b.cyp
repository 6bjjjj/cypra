# EXPECTED: 24
# ACTUAL:   error: advancing a shared iterator (the generator is fresh)
def rows(g: list[list[int]]):
    for r in g: yield r
def main():
    g = [[1, 2], [3]]
    t = 0
    parallel for i in range(4):
        for r in rows(g): t += sum(r)
    print(t)
main()
