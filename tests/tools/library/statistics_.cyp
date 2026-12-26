import math, statistics as st, sys
def one(f: str, x: str, y: str) -> str:
    if f == "sumprodi": return str(math.sumprod([int(a) for a in x.split()], [int(b) for b in y.split()]))
    xs, ys = [float(a) for a in x.split()], [float(b) for b in y.split()]
    if f == "mean": return repr(st.mean(xs))
    if f == "fmean": return repr(st.fmean(xs))
    if f == "fmeanw": return repr(st.fmean(xs, ys))
    if f == "geo": return repr(st.geometric_mean(xs))
    if f == "harm": return repr(float(st.harmonic_mean(xs)))
    if f == "harmw": return repr(float(st.harmonic_mean(xs, weights=ys)))
    if f == "var": return repr(st.variance(xs))
    if f == "pvar": return repr(st.pvariance(xs))
    if f == "std": return repr(st.stdev(xs))
    if f == "pstd": return repr(st.pstdev(xs))
    if f == "varc": return f"{st.variance(xs, ys[0])!r} {st.pvariance(xs, ys[0])!r} {st.stdev(xs, ys[0])!r} {st.pstdev(xs, ys[0])!r}"
    if f == "cov": return repr(st.covariance(xs, ys))
    if f == "corr": return repr(st.correlation(xs, ys))
    if f == "rank": return repr(st.correlation(xs, ys, method="ranked"))
    if f == "lin":
        r = st.linear_regression(xs, ys)
        return f"{r.slope!r} {r.intercept!r}"
    if f == "prop":
        r = st.linear_regression(xs, ys, proportional=True)
        return f"{r.slope!r} {r.intercept!r}"
    if f == "med": return f"{st.median(xs)!r} {st.median_low(xs)!r} {st.median_high(xs)!r}"
    if f == "grouped": return f"{st.median_grouped(xs)!r} {st.median_grouped(xs, 5)!r}"
    if f == "quant": return repr(st.quantiles(xs, n=len(ys) + 1))
    if f == "quanti": return repr(st.quantiles(xs, n=len(ys) + 1, method="inclusive"))
    if f == "sumprod": return repr(math.sumprod(xs, ys))
    d = st.NormalDist(xs[0], abs(ys[0]))
    e = st.NormalDist(xs[-1], abs(ys[-1]) + 1.0)
    if f == "inv": return f"{d.inv_cdf(0.3)!r} {d.inv_cdf(1.0 / (3.0 + abs(xs[-1])))!r} {d.quantiles(5)!r} {st.NormalDist().inv_cdf(1e-12)!r} {st.NormalDist().inv_cdf(0.999)!r}"
    if f == "overlap": return f"{d.overlap(e)!r}"
    g = d + e
    h = d * 3.0 - e
    return f"{d.pdf(xs[-1])!r} {d.cdf(xs[-1])!r} {d.zscore(1.5)!r} {g.mean!r} {g.stdev!r} {h.mean!r} {h.stdev!r} {(d / 7.0).stdev!r} {(2.0 - d).mean!r}"
for line in open(sys.argv[1], encoding="utf-8"):
    f = line.rstrip("\n").split("\t")
    try: print(one(f[0], f[1], f[2]))
    except st.StatisticsError as e: print("StatisticsError", e)
    except ValueError as e: print("ValueError", e)
    except (OverflowError, ZeroDivisionError) as e: print(type(e).__name__)
