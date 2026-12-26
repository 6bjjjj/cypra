# EXPECTED: <1> <A> <2.5> <3> <q> / ['<x>', '<Y>']
# ACTUAL:   error: expected int for parameter 'v' of Loud() but got str
class Box[T]:
    v: T
    def show(self) -> str: return f"<{self.v}>"
class Loud[T](Box[T]):
    def show(self) -> str: return super().show().upper()
def main():
    print(Box(1).show(), Loud("a").show(), Box(2.5).show(), Loud(3).show(), Box("q").show())
    xs: list[Box[str]] = [Box("x"), Loud("y")]
    print([x.show() for x in xs])
main()
