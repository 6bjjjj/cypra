# x = (x * A + C) % M with sized numbers: values made ahead only where nothing can overflow; errors stay where they are
def u(n: int, x: u32) -> u32:
    M: u32 = 139968
    s: u32 = 0
    for _ in range(n):
        x = (x * 3877 + 29573) % M
        s ^= x
    return s

def i(n: int, x: i32) -> i32:
    M: i32 = 6075
    s: i32 = 0
    for _ in range(n):
        x = (x * 106 + 1283) % M
        s ^= x
    return s

def wide(n: int, x: u32) -> int:
    s = 0
    for _ in range(n):
        x = u32((int(x) * 3877 + 29573) % 139968)
        s += x
    return s

def too_much(n: int, x: i32) -> int:
    M: i32 = 139968
    k = 0
    try:
        for _ in range(n):
            x = (x * 38770 + 29573) % M
            k += 1
    except OverflowError as e:
        print("overflow after", k, x)
    return k

def small(n: int, x: u16) -> int:
    M: u16 = 251
    s = 0
    for _ in range(n):
        x = (x * 6 + 7) % M
        s = s * 3 % 1000003 + x
    return s

print(u(1000, 42), u(1, 42), u(64, 0), i(1000, 1), i(500, -20), wide(1000, 42), small(1000, 5))
print(too_much(1000, 1))
try:
    print(u(10, 4000000000))
except OverflowError as e:
    print("overflow")
