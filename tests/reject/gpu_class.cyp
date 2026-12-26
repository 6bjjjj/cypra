# error: make the class a struct
class Ball:
    x: f32 = 0.0
@gpu
def f(a: list[Ball]):
    parallel for i in range(len(a)): a[i].x += 1.0
f([Ball()])
