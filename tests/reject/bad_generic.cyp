# error: data race
class P:
    n: int = 0
    xs: list[int] = []
class M:
    p: P? = None
    ps: list[P] = []
    k: int = 0
class Node[T]:
    v: T
def poke(n: Node[list[f64]]): n.v.append(1.0)
shared = Node([1.0])
parallel for i in range(1000): poke(shared)
