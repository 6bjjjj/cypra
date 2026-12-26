# Small text functions inside of parallel loops: every thread has variables of its own for their arguments
def quote(s: str) -> str: return "<" + s + ">"
def pair(k: str, v: int) -> str: return f"{k}={v}"
def main():
    n = 3000
    parts = parallel [f"{quote(str(i * 3))}{pair('i', i % 11)}" + quote("p" + str(i)) for i in range(n)]
    print(len("".join(parts)), parts[0], parts[-1])
    size = 0
    xs = [0] * n
    parallel for i in range(n):
        t = f"{quote(str(i))}{pair('x' + str(i), i % 10)}"
        size += len(t)
        xs[i] = len(t + quote(t))
        for k in range(3): size += len("a" + quote(t + str(k)))
    print(size, sum(xs))
    plain = 0
    for i in range(n):
        t = "<" + str(i) + ">" + "x" + str(i) + "=" + str(i % 10)
        plain += len(t) + 3 * (len(t) + 4)
        if xs[i] != 2 * len(t) + 2: print("wrong", i)
        if parts[i] != "<" + str(i * 3) + ">i=" + str(i % 11) + "<p" + str(i) + ">": print("wrong part", i)
    print(plain == size)
main()
