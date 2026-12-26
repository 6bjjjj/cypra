# CY_LEVELS in a C header: the version for this processor gives what the simple loop in Cypra gives
import os
extern "wide_header.h" def wh_brighten(p: ptr, n: int, by: int)
extern "wide_header.h" def wh_bits(p: ptr, n: int) -> int
extern "wide_header.h" def wh_sum(p: ptr, n: int) -> float
extern "wide_header.h" def wh_level() -> int
extern "wide_header.h" def wh_described() -> int

def main():
    for n in list(range(70)) + [1000]:
        a = [u8(i * 37 % 256) for i in range(n)]
        b = a[:]
        wh_brighten(a, n, 100)
        if any(int(a[i]) != min(int(b[i]) + 100, 255) for i in range(n)): print("brighten", n)
        w = [u64(i) *% 0x9E3779B97F4A7C15 for i in range(n)]
        if wh_bits(w, n) != sum(bin(int(x >> 32)).count("1") + bin(int(x & 0xFFFFFFFF)).count("1") for x in w): print("bits", n)
        f = [f32(i) for i in range(n)]
        if wh_sum(f, n) != n * (n - 1) / 4: print("sum", n)
    most = {"basic": 1, "v2": 2, "v3": 3}.get(os.environ.get("CYPRA_CPU", ""), 4)
    print(1 <= wh_level() <= most, wh_described())
main()
