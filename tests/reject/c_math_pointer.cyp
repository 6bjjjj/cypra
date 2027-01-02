# error: data race: a parallel loop calls the C function 'modf'
# the functions of math.h need no word to be called by several threads, but one that gets an address may write there
extern "math.h" def modf(x: float, whole: ptr) -> float
def main():
    xs = [i + 0.5 for i in range(1000)]
    out = [0.0] * 1000
    w = [0.0]
    parallel for i in range(1000):
        f = modf(xs[i], w)
        out[i] = f + w[0]
    print(sum(out))
main()
