# Two functions that pass a number on after `if n < 0: n = 0`. gcc 16.2 -O2 took it for one of 0, 1, 8 and 9 and stopped the filling early.
def spread(d: list[int], have: int, n: int):
    while have < n:
        d[have] = d[have - 1]
        have += 1
def fill(d: list[int], v: int, n: int):
    if n == 0: return
    head = n if n < 32 else 32
    for i in range(head): d[i] = v
    spread(d, head, n)
def first(d: list[int], v: int, n: int):
    if n < 0: n = 0
    fill(d, v, n)
def second(d: list[int], v: int, n: int):
    if n < 0: n = 0
    fill(d, v, n)
    d[63] = v
def main():
    a, b = [0] * 64, [0] * 64
    first(a, 38, 40)
    first(b, 5, 12)
    first(b, 9, 4)
    second(b, 17, 9)
    print(a.count(38), b, [38] * 40 == [38 for _ in range(40)], sum([7] * 33), sum([9] * 9))
main()
