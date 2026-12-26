# A loop that ends early takes the other threads out of their rounds. They may be inside of the C library then, with the lock of malloc in their hands: a program
# that contains the C library (driver.rs, contains_libc) could not tell and waited for ever. Long texts of errors come from malloc.
def failures(x: int, times: int) -> int:
    t = "x" * 6000 + str(x)
    n = 0
    for i in range(times):
        try: n += int(float(t))
        except ValueError: n += 1
    return n

def first(top: int) -> int:
    r = 0
    for x in range(200):
        v = failures(x, 60 if x <= 1 else 100000)
        r = v + x
        if x >= top: break
    return r

s = 0
for k in range(60): s += first(k % 2)
print(s)
