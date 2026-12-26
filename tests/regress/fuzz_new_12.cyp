# race not seen: a function or closure called in the loop reads the list (or the sum) that the loop is writing.
# Written directly, both loops are compile errors; behind a call they are accepted. SPEC 11: "A list written this way may not
# be used in any other way in the loop". Memory stays intact, but the result depends on the scheduling.
# expected: compile errors
# happens:  accepted; the first number differs from run to run (sequential Python: 1500000), the second is 100001 (Python overflows)
out = [0] * 1000000
def rd(k: int) -> int: return out[k]
parallel for i in range(1000000): out[i] = rd(999999 - i) + 1
print(sum(out))
n = 1
def g() -> int: return n
parallel for i in range(100000): n += g()
print(n)
def go():
    a = [0] * 1000000
    f = lambda k: a[k]
    parallel for i in range(1000000): a[i] = f(999999 - i) + 1
    print(sum(a))
go()
