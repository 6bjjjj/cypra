import sys
F = "mean fmean fmeanw geo harm harmw var pvar std pstd varc cov corr rank lin prop med grouped quant quanti sumprod sumprodi norm inv overlap".split()
def number(R, k):
    return {0: lambda: R.randint(1, 100), 1: lambda: round(R.uniform(0.01, 100), 2), 2: lambda: R.uniform(0, 1), 3: lambda: R.lognormvariate(0, 5), 4: lambda: R.uniform(1e6, 1e6 + 1), 5: lambda: R.choice([1, 2, 3]), 6: lambda: R.uniform(1e-8, 1e8)}[k]()
def cases(R, n):
    for _ in range(n):
        f = R.choice(F); k = R.randint(0, 6); m = R.choice([1, 2, 2, 3, 4, 5, 8, 20, 100])
        xs = [number(R, k) for _ in range(m)]; ys = [number(R, R.randint(0, 6)) for _ in range(m if R.random() > .02 else m + 1)]
        if f not in ("geo", "harm", "harmw", "grouped") and R.random() < .3: xs = [x if R.random() < .5 else -x for x in xs]
        if f in ("harm", "harmw") and R.random() < .1: xs[R.randrange(m)] = R.choice([0, -1])
        if f == "harmw" and R.random() < .2: ys[R.randrange(len(ys))] = 0
        if f == "grouped" or f == "sumprodi": xs = [int(x) % 1000 for x in xs]; ys = [int(y) % 1000 for y in ys]
        yield f"{f}\t{' '.join(repr(float(x)) if f != 'sumprodi' else str(x) for x in xs)}\t{' '.join(repr(float(y)) if f != 'sumprodi' else str(y) for y in ys)}"
def known(case, x, y):
    f = case.split("\t")
    if f[0] in ("norm", "overlap") and sys.version_info < (3, 13):
        a, b = x.split(), y.split()
        if len(a) == len(b) and all(p == q or abs(float(p) - float(q)) < 1e-15 for p, q in zip(a, b)): return "cdf() and overlap() are calculated with erfc, as in 3.13 and later"
