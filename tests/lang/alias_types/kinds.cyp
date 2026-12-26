struct Box[T]:
    x: T
struct Pair[A, B]:
    a: A
    b: B
type Whole = Box[int]
type Both = Pair[int, str]
