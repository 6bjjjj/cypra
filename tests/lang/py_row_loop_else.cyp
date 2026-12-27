# for d in WAYS[k] over a table of constant rows becomes a C switch with a loop for each row (few.rs, row_loops). The else of that loop stands inside of the switch:
# a `break` in it has to leave the loop of the program around it, and not only the switch.
WAYS = [[1, 2, 3], [5], [2, 4], [1, 3, 5, 7]]

def turns(k: int, step: int) -> tuple[int, int]:
    n, t = 0, 0
    while n < 50:
        n += 1
        t += step
        for d in WAYS[k]:
            if t % 11 == d: break
        else:
            break
        t += 100
    return n, t

def counted(limit: int) -> list[int]:
    out: list[int] = []
    for i in range(limit):
        x = i * 7 % 10
        for d in WAYS[i % 4]:
            if d == x: break
        else:
            if i > 6: break
            continue
        out.append(i * 10 + x)
    return out

# the loop around it has an else of its own
def nested(xs: list[int]) -> str:
    seen = 0
    for x in xs:
        for d in WAYS[x & 3]:
            if d == x: break
            seen += d
        else: break
        seen += 1000
    else: return f"all {seen}"
    return f"stopped {seen}"

# a break in the loop itself, and return in its else
def found(k: int, x: int) -> int:
    for r in range(5):
        for d in WAYS[k]:
            x += d
            if x > 40: break
        else:
            if r == 3: return -x
            continue
        return x
    return 0

def main():
    for k in range(4): print(k, turns(k, 1), turns(k, 3), turns(k, 7))
    print(counted(5), counted(40))
    print(nested([]), nested([5, 2, 3]), nested([2, 4, 7]), nested([5, 5, 6, 1, 1]), nested([3, 7, 0]))
    print([found(k, x) for k in range(4) for x in (0, 20, 35, 50)])
main()
