# Expected: q's element type is inferred from its first use, as for 'q = []' and 'd = {}'.
# Happens: error: cannot infer the type arguments of 'Queue'
class Queue[T]:
    items: list[T] = []
    def push(self, x: T): self.items.append(x)
q = Queue()
q.push(5)
print(q)
