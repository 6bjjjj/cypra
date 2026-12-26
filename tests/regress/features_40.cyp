# EXPECTED: [0, 1, 2]
# ACTUAL:   error: it takes 1 parameter(s) but will be called with 0
def main():
    fs: list[fn() -> int] = []
    for i in range(3): fs.append(lambda i=i: i)
    print([f() for f in fs])
main()
