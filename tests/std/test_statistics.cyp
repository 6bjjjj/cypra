import statistics as st

def err(f) -> str:
    try: f()
    except Exception as e: return f"{type(e)}: {e}"
    return "nothing raised"
def near(a: float, b: float, eps: float = 1e-14) -> bool: return abs(a - b) <= eps * max(abs(a), abs(b), 1e-300)

wild = [0.1, 1e16, -3.7, 2.5e-9, 1e16, -1e16, 12345.678, -2e16, 1.0 / 3.0, 7.25]
data = [float((i * 7919) % 1009) / 7.0 for i in range(500)]
other = [x * 0.5 + float((i * 31) % 17) for i, x in enumerate(data)]

test "fsum and means":
    assert st.fsum([0.1] * 10) == 1.0 and st.fsum([1e100, 1.0, -1e100]) == 1.0 and st.fsum([0][:0]) == 0.0 and st.fsum([1e16, 1.0, 1e-16]) == 10000000000000002.0
    assert st.fsum(wild) == -9999999999987650.0 and st.fsum([1, 2, 3]) == 6.0
    assert st.mean([1, 2, 4]) == 7 / 3 and st.mean(x for x in [1.5, 2.5]) == 2.0 and st.mean({3}) == 3.0 and st.fmean([1, 2, 3], weights=[3, 2, 1]) == 10 / 6
    assert near(st.geometric_mean([54, 24, 36]), 36.0) and near(st.harmonic_mean([40, 60]), 48.0) and st.harmonic_mean([0, 1]) == 0.0
    assert err(lambda: st.mean([0][:0])) == "StatisticsError: mean requires at least one data point"
    assert err(lambda: st.fmean([1], weights=[1, 2])) == "StatisticsError: data and weights must be the same length"
    assert err(lambda: st.geometric_mean([0, 1])).startswith("StatisticsError") and err(lambda: st.harmonic_mean([-1])) == "StatisticsError: harmonic mean does not support negative values"

test "medians, modes, quantiles":
    assert st.median([5, 1, 3]) == 3.0 and st.median([1, 3, 5, 7]) == 4.0 and st.median_low([1, 3, 5, 7]) == 3 and st.median_high([1, 3, 5, 7]) == 5 and st.median_low([7]) == 7
    assert st.median_grouped([1, 2, 2, 3, 4, 4, 4, 4, 4, 5]) == 3.7 and st.median_grouped([52, 52, 53, 54]) == 52.5 and st.median_grouped([1, 3, 3, 5, 7], interval=2) == 3.5
    assert st.mode([1, 1, 2, 3, 3, 3, 3, 4]) == 3 and st.mode(["red", "blue", "blue"]) == "blue" and st.multimode("aabbbbccddddeeffffgg") == ["b", "d", "f"] and st.multimode("") == []
    assert st.quantiles([1, 2, 3, 4, 5]) == [1.5, 3.0, 4.5] and st.quantiles([1, 2, 3, 4, 5], n=4, method="inclusive") == [2.0, 3.0, 4.0] and st.quantiles([1, 2], n=10)[0] == 0.3
    assert err(lambda: st.median([0][:0])) == "StatisticsError: no median for empty data" and err(lambda: st.quantiles([1, 2], n=0)) == "StatisticsError: n must be at least 1"
    assert err(lambda: st.mode("")).startswith("StatisticsError") and err(lambda: st.quantiles([1, 2], method="x")) == "ValueError: Unknown method: 'x'"

test "variance":
    assert near(st.variance([2.75, 1.75, 1.25, 0.25, 0.5, 1.25, 3.5]), 1.3720238095238095) and st.pvariance([1, 2, 3, 4]) == 1.25 and st.pstdev([1, 1, 1]) == 0.0
    assert near(st.variance([1e9 + 4, 1e9 + 7, 1e9 + 13, 1e9 + 16]), 30.0) and st.variance([1, 2, 3], 2) == 1.0 and near(st.stdev([1, 2, 3, 4]), 1.2909944487358056)
    assert near(st.variance(data), 1733.9537412784753) and near(st.stdev(data), 41.64077018113949) and near(st.pvariance(wild), 6.900000000000247e+31) and near(st.mean(data), 71.92685714285714, 0.0)
    assert err(lambda: st.variance([1])) == "StatisticsError: variance requires at least two data points" and err(lambda: st.pstdev([0][:0])).startswith("StatisticsError")

test "two variables":
    assert near(st.covariance([1, 2, 3, 4, 5, 6, 7, 8, 9], [1, 2, 3, 1, 2, 3, 1, 2, 3]), 0.75) and near(st.correlation([1, 2, 3], [3, 2, 1]), -1.0)
    assert near(st.correlation(data, other), 0.9731580909859925) and near(st.covariance(data, other), 865.251419737434) and near(st.correlation(data, other, method="ranked"), 0.9743383293533174, 1e-13)
    r = st.linear_regression(data, other)
    assert near(r.slope, 0.49900490372913214) and near(r.intercept, 8.071574147318103, 1e-13)
    assert near(st.linear_regression([1, 2, 3], [2, 4, 7], proportional=True).slope, 31 / 14)
    assert err(lambda: st.linear_regression([1, 1], [1, 2])) == "StatisticsError: x is constant" and err(lambda: st.covariance([1], [1, 2])).startswith("StatisticsError: covariance requires that both")

test "NormalDist":
    d = st.NormalDist(100, 15)
    assert near(d.pdf(110), 0.021296533701490147) and near(d.cdf(130), 0.9772498680518208) and near(st.NormalDist().inv_cdf(0.975), 1.9599639845400536)
    assert all(near(st.NormalDist().inv_cdf(p), v, 1e-13) for p, v in [(1e-300, -37.0470962993612), (1e-9, -5.9978070150076865), (0.01, -2.3263478740408408), (0.3, -0.5244005127080407), (0.5000001, 2.506628273311649e-07), (0.9999, 3.7190164854557084)])
    assert near(st.NormalDist(2.4, 1.6).overlap(st.NormalDist(3.2, 2.0)), 0.8035050657330205) and near(st.NormalDist(1, 2).overlap(st.NormalDist(3, 2)), 0.6170750774519738)
    e = d * 2 + 3 - st.NormalDist(3, 40)
    assert e.mean == 200 and near(e.stdev, 50.0) and d.zscore(130) == 2.0 and (1 - d).mean == -99 and (d / 3).stdev == 5
    assert [round(q, 6) for q in d.quantiles()] == [89.882654, 100.0, 110.117346] and d.variance == 225 and d.median == 100
    f = st.NormalDist.from_samples([1, 2, 3, 4])
    assert f.mean == 2.5 and near(f.stdev, 1.2909944487358056)
    assert err(lambda: st.NormalDist(0, -1)) == "StatisticsError: sigma must be non-negative" and err(lambda: d.inv_cdf(1.0)) == "StatisticsError: p must be in the range 0.0 < p < 1.0"
