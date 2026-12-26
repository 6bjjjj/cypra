# Expected: bounds checks of r[i + j] are hoisted out of the inner loop when i does not change in it (convolutions, big number
# multiplication, a[i * n + j] matrices), as they are for r[j + 1].
# Happens: every access is checked, which also prevents vectorisation; 'cypra run --emit-c bug_12.cyp' shows cy_index_nn in the
# only version of the inner loop. BigInt works around it by shifting its accumulator (see _row2 in std/bigint.cyp).
def conv(a: list[int], b: list[int]) -> list[int]:
    r = [0] * (len(a) + len(b))
    for i in range(len(a)):
        x = a[i]
        for j in range(len(b)): r[i + j] = r[i + j] +% x *% b[j]
    return r
print(sum(conv([1, 2, 3], [4, 5])))
