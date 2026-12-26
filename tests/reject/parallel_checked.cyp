# error: data race
# A variable that only some rounds assign is read through a check: it is still the same list.
def add(xs: list[int], i: int):
    for j in range(2):
        if j == 0: also = xs
        also.append(i)
def main():
    total: list[int] = []
    parallel for i in range(200000): add(total, i)
    print(len(total))
main()
