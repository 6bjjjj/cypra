# A list of numbers, structs or tuples without references is passed to C as the address of its first element.
extern "list_pointers.h" def lp_sum(p: ptr, n: int) -> float
extern "list_pointers.h" def lp_move(p: ptr, n: int, dx: f32)
extern "list_pointers.h" def lp_pairs(p: ptr, n: int) -> int

struct Point:
    x: f32
    y: f32
struct Body:
    at: Point
    id: i32
    on: bool = False

bodies = [Body(Point(1, 2), 3), Body(Point(4, 5), 6, True)]
print(lp_sum(bodies, len(bodies)))
lp_move(bodies, len(bodies), 0.5)
print(bodies)
print(lp_pairs([(1, 2.0), (3, 4.0)], 2))
def total(b: list[Body]) -> float:
    b.append(Body(Point(0, 0), 1000))
    return lp_sum(b, len(b))
print(total(bodies), len(bodies))
print(__itemsize(bodies), __itemsize([1.5]), __itemsize([u8(1)]), __itemsize([(True, 2)]), __itemsize([Point(1, 2)]))
