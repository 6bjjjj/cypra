# error: cannot infer the type argument of 'Box', and here it is shown
class Box[T]:
    items: list[T]
    def __init__(self): self.items = []
print(type(Box()).__name__)        # this one has no type arguments
print(type(Box()))
