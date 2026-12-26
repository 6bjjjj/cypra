# error: cannot infer the type argument of 'Box', and here it is shown
# (nothing settles T; every type gives the same program, except where its name is printed)
class Box[T]:
    items: list[T]
    def __init__(self): self.items = []
print(Box())
