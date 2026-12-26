# error: int has no attribute 'right'
# Values of unknown type go down through three functions and a recursion: every level asked all levels below a second time, and the check did not end.
class Node:
    def __init__(self, left, right):
        5.right
def make_tree(d):
    return Node((), make_tree(1))
def check_tree(node):
    l, r = node.left, node.right
    if None:
        1
    else:
        check_tree(l) + check_tree(r)
def make_check(itde, make=make_tree, check=check_tree):
    i, d = itde
    return check(make(d))
def main(n):
    depth = 1
    print(make_check((0, depth)))
main(())
