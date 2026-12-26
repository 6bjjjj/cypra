# BAD MESSAGE: calling a variable that is an optional object.
# expected: a value of type Node? cannot be called.   actual: error: this function may be None; hint: check it first: if f is not None: f()
class Node:
    v: int = 0
head: Node? = Node()
head(3)
