# Averages and regressions are rounded where CPython rounds them; sums of products keep all digits
import math, statistics as st
print(st.harmonic_mean([40, 60]), st.harmonic_mean([40, 60], weights=[5, 30]), st.harmonic_mean([2.5, 3, 10]), st.harmonic_mean([1.5]), st.harmonic_mean([0.1] * 10))
print(st.fmean([0.1, 0.2, 0.3], [0.3, 0.2, 0.1]), st.fmean([1e16, 1.0, -1e16], [1.0, 1.0, 1.0]), st.geometric_mean([54, 24, 36]))
x = [0.1, 0.7, 1.3, 2.9, 4.1, 5.3]
y = [1.1, 0.3, 2.7, 3.1, 7.9, 6.1]
print(st.covariance(x, y), st.correlation(x, y), st.correlation(x, y, method="ranked"))
r = st.linear_regression(x, y)
p = st.linear_regression(x, y, proportional=True)
print(r.slope, r.intercept, p.slope, p.intercept)
print(math.sumprod([10.0, 1e30, 3.0, -1e30], [0.1, 1.0, 1 / 3, 1.0]), math.sumprod([0.1] * 10, [0.1] * 10), math.sumprod([1, 2, 3], [4, 5, 6]), math.sumprod([1, 2], [0.1, 0.2]), math.sumprod([1e200], [1e200]))
d = st.NormalDist(1.5, 0.3) + st.NormalDist(-0.7, 1.1)
print(d.mean, d.stdev, st.NormalDist(10, 2).inv_cdf(0.3), st.NormalDist().quantiles(5))
for f in [lambda: st.harmonic_mean([-1, 2]), lambda: st.harmonic_mean([1, 2], weights=[1]), lambda: st.correlation([1, 1], [1, 2]), lambda: math.sumprod([1.0], [1.0, 2.0])]:
    try: print(f())
    except ValueError as e: print(type(e).__name__, e)
