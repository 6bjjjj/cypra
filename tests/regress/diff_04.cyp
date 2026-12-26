# expected (Python): 9.0 74.0 29.0 29.0 -1.0 (9.0, 0.09999999999999995) nan
# actual:            10.0 75.0 30.0 30.0 -0.0 (10.0, 0.09999999999999995) inf
# float // is computed as floor(a / b); it must be derived from fmod like CPython's float_divmod, or it disagrees with %.
inf = float("inf")
print(1.0 // 0.1, 7.5 // 0.1, 3.0 // 0.1, 6.0 // 0.2, -5.0 // inf, divmod(1.0, 0.1), inf // 2.0)
