from concurrent.futures import ProcessPoolExecutor
def is_prime(n: int) -> bool:
    if n < 2: return False
    i = 2
    while i * i <= n:
        if n % i == 0: return False
        i += 1
    return True
def bad(n: int) -> int:
    if n == 3: raise ValueError("three")
    return n
with ProcessPoolExecutor(4) as pool:
    print(list(pool.map(is_prime, [2, 4, 999983, 1000003, 25])))
    f = pool.submit(pow, 2, 10)
    print(f.result(), f.done())
    try: print(list(pool.map(bad, [1, 2, 3])))
    except ValueError as e: print("caught", e)
def opt(x: int) -> str?: return None if x else "s"
print(type(opt(0)), type(opt(1)))
