import warnings, timeit
with warnings.catch_warnings(record=True) as caught:
    warnings.simplefilter("always")
    warnings.warn("old")
    warnings.warn("older", DeprecationWarning)
print(len(caught), str(caught[0].message), str(caught[1].message))
with warnings.catch_warnings():
    warnings.simplefilter("ignore")
    warnings.warn("hidden")
with warnings.catch_warnings():
    warnings.simplefilter("error")
    try: warnings.warn("strict", RuntimeWarning)
    except RuntimeWarning as e: print("raised", e)
def work(): return sum(range(100))
print(timeit.timeit(work, number=10) >= 0, len(timeit.repeat(work, number=5, repeat=3)), timeit.timeit(lambda: 1, number=3) >= 0)
t = timeit.Timer(work)
print(t.timeit(5) >= 0, timeit.default_timer() > 0)
