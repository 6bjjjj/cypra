# a def inside of an if at module level, and the order of pairs whose keys differ (both used to be rejected)
if True:
    def f(): return 1
print(f())
