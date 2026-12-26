# class nodes, freed by the garbage collector
MAXDEPTH = 17                            # BENCH_N
MINDEPTH = 4

class TNode:
    l: TNode? = None
    r: TNode? = None

def make(depth: int) -> TNode:
    if depth == 0: return TNode()
    return TNode(make(depth - 1), make(depth - 1))

def check(n: TNode) -> int:
    if n.l and n.r: return 1 + check(n.l) + check(n.r)
    return 1

def main():
    print(check(make(MAXDEPTH + 1)))     # the stretch tree
    long_lived = make(MAXDEPTH)
    for d in range(MINDEPTH, MAXDEPTH + 1, 2):
        iters = 1 << (MAXDEPTH - d + MINDEPTH)
        print(iters, d, sum(check(make(d)) for _ in range(iters)), sep="\n")
    print(check(long_lived))
main()
