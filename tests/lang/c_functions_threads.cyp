# What a C function says about threads: `threadsafe`, and `changes` names the lists that it writes into. The functions of math.h need no word.
import os, subprocess
extern "math.h" def cbrt(x: float) -> float
extern "math.h" def tgamma(x: float) -> float
extern "stdlib.h" def llabs(x: int) -> int threadsafe
extern "string.h" def memset(to: ptr, value: i32, n: int) -> ptr threadsafe changes to
extern "string.h" def memcmp(a: ptr, b: ptr, n: int) -> i32 threadsafe
extern "stdlib.h" def atoll(s: cstr) -> int  # no word: for one thread

def fill(n: int) -> int:
    own = [7] * n
    memset(own, i32(0), n * 8)
    return sum(own)
ONE, TWO = [1, 2], [1, 2]
def same_global(k: int) -> bool: return memcmp(ONE if k else TWO, TWO, 16) == 0
def same_list(p: ptr, q: ptr, n: int) -> bool: return memcmp(p, q, n * 8) == 0
def own_address(n: int) -> int:
    own = [3] * n
    p: ptr = own  # the list is made in the round that changes it
    memset(p, i32(0), (n - 1) * 8)
    return sum(own)
def set_all(first: int, n: int) -> int:
    for i in range(first, first + n): os.environ[f"CYPRA_T{i % 40}"] = str(i)
    return n
def look(n: int) -> int:
    found = 0
    for i in range(n):
        if "CYPRA_KEPT" in os.environ and os.getenv("CYPRA_KEPT") == "here": found += 1
    return found

def main():
    threadsafe, changes = 1, 2  # two ordinary names everywhere else
    print(atoll("42"), threadsafe + changes)
    out = [0.0] * 50
    parallel for i in range(50): out[i] = cbrt(float(llabs(-i)))
    print(round(sum(out), 6), parallel [fill(i) for i in range(1, 6)])
    a, b, same = [1, 2, 3], [1, 2, 3], [False] * 20
    parallel for i in range(20): same[i] = memcmp(a, b, 24) == 0
    print(all(same))
    # an address that is only read may go through variables, conditions, functions and named arguments
    compare = memcmp
    parallel for i in range(20): same[i] = memcmp(n=16, b=b, a=a) == 0 and memcmp(a if i % 2 else b, b, 16) == 0 and compare(a, b, 16) == 0 and same_list(a, b, 3)
    print(all(same), (spawn same_global(1)).join(), parallel [own_address(i) for i in range(1, 5)], tgamma(5.0))
    gammas = [0.0] * 6
    parallel for i in range(6): gammas[i] = tgamma(float(i + 1))
    print([round(x, 6) for x in gammas])
    # the environment is there once; the runtime puts its readers and its changes in order
    os.environ["CYPRA_KEPT"] = "here"
    readers = [spawn look(3000) for i in range(3)]
    writers = [spawn set_all(i * 5000, 3000) for i in range(3)]
    for i in range(2000):
        os.environ[f"CYPRA_M{i}"] = "x" * 20
        if i % 3 == 0: del os.environ[f"CYPRA_M{i}"]
    print([t.join() for t in readers], [t.join() for t in writers])
    print(len([k for k in os.environ if k.startswith("CYPRA_M")]), len([k for k in os.environ if k.startswith("CYPRA_T") and k[7:].isdigit()]))
    seen = [False] * 30
    parallel for i in range(30):
        os.environ[f"CYPRA_L{i}"] = str(i)
        seen[i] = os.environ[f"CYPRA_L{i}"] == str(i) and "CYPRA_KEPT" in os.environ
        del os.environ[f"CYPRA_L{i}"]
    print(all(seen), any(k.startswith("CYPRA_L") and k[7:].isdigit() for k in os.environ))
    done = parallel [subprocess.run(f"echo {i}", shell=True, capture_output=True, text=True).stdout.strip() for i in range(4)]
    print(done)
main()
