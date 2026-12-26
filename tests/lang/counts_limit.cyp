# When the sum is too large, the table and the variable stay as they were
def add(d: dict[str, int], k: str, by: int) -> int:
    n = -1
    try:
        n = d.get(k, 0) + by
        d[k] = n
    except OverflowError as e: print("too large", n, e)
    return n

def small(d: dict[int, u8], k: int) -> int:
    seen = 0
    for _ in range(258):
        n = d.get(k, 0) + 1
        d[k] = n
        seen += 1
    return seen

most = 9223372036854775807
d = {"a": most - 2}
for k in ["a", "b", "a", "a", "c"]: print(add(d, k, 1), d)
print(add(d, "b", most), add(d, "z", most), add(d, "z", 1), d)
t: dict[int, u8] = {}
try: small(t, 3)
except OverflowError: print("full", t)
