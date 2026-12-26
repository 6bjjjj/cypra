# HANG: printing an object graph with cycles takes exponential time (nesting limit 100, two references per level -> 2^50 steps).
# A doubly linked list with 3 nodes or a tree with parent links and 2 children is enough. str(x) and f"{x}" do the same.
# expected: ends; an object that is already being printed is shown as Node(...) (like Python's list repr [...] and dataclasses)
# actual:   endless output
class Node:
    name: str
    parent: Node? = None
    children: list[Node] = []
root = Node("root")
root.children.append(Node("a", root))
root.children.append(Node("b", root))
print(root)
