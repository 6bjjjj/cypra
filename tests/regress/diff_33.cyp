# expected (Python): True False   -- actual: "'odd' is not defined": nested functions cannot call a sibling defined later (mutual recursion)
def f(n):
    def even(k): return True if k == 0 else odd(k - 1)
    def odd(k): return False if k == 0 else even(k - 1)
    return even(n), odd(n)
r = f(4)
print(r[0], r[1])
