# The same with numbers of a fixed size, with sums that do not fit and with places that do not exist, see cgen/remainders.rs. After an error the list holds
# what the rounds before it have added.
def small(a: list[u32], n: int, u: u32):
    for j in range(n): a[0] += u32(j) % u

def narrow(a: list[int], n: int, u: u8):
    for j in range(n): a[0] += int(u8(j) % u)

def signed(a: list[i8], n: int, u: int):
    for j in range(n): a[0] += i8(j % u)

def full(a: list[int], n: int, u: int, i: int):
    for j in range(n): a[i] += j % u

def show_small(n: int, u: u32, start: u32):
    a = [start]
    try: small(a, n, u)
    except OverflowError: print("too large")
    print(a)

def show_narrow(n: int, u: u8):
    a = [0]
    try: narrow(a, n, u)
    except OverflowError: print("no u8")
    print(a)

def show_signed(n: int, u: int, start: i8):
    a = [start]
    try: signed(a, n, u)
    except OverflowError: print("no i8")
    print(a)

def show_full(n: int, u: int, start: int, i: int):
    a = [start, 2]
    try: full(a, n, u, i)
    except OverflowError: print("no int")
    except IndexError: print("no place")
    except ZeroDivisionError: print("zero")
    print(a)

def main():
    show_small(10000, 40, 0)
    show_small(1000, 7, 4294967000)
    show_small(300, 1, 4294967295)
    show_small(10, 3, 1)
    show_small(1000, 40, 4294960000)
    show_narrow(256, 9)
    show_narrow(257, 9)
    show_narrow(1000, 200)
    show_signed(1000, 1, 5)
    show_signed(1000, 200, -100)
    show_signed(300, 2, -100)
    show_signed(260, 100, -128)
    show_full(1000, 40, 9223372036854775807, 0)
    show_full(1000, 40, 9223372036854765807, 0)
    show_full(1000, 40, 9223372036854745807, 0)
    show_full(1000, 1, 9223372036854775807, 0)
    show_full(1000, 7, 1, 1)
    show_full(1000, 7, 1, 2)
    show_full(0, 7, 1, 2)
    show_full(1000, 7, 1, -2)
    show_full(1000, 7, 1, -3)
    show_full(1000, 0, 1, 0)
    show_full(1000, -7, 1, 0)

main()
