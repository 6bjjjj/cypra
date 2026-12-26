class Node:
    def __init__(self, value, next=None):
        self.value = value
        self.next = next

class LinkedList:
    def __init__(self):
        self.head = None
        self.size = 0

    def push(self, value):
        self.head = Node(value, self.head)
        self.size += 1

    def pop(self):
        if self.head is None:
            raise IndexError("pop from empty list")
        v = self.head.value
        self.head = self.head.next
        self.size -= 1
        return v

    def reverse(self):
        prev = None
        cur = self.head
        while cur:
            nxt = cur.next
            cur.next = prev
            prev = cur
            cur = nxt
        self.head = prev

    def __iter__(self):
        cur = self.head
        while cur is not None:
            yield cur.value
            cur = cur.next

    def __len__(self):
        return self.size

    def __str__(self):
        return " -> ".join(str(v) for v in self)

ll = LinkedList()
for i in range(5):
    ll.push(i * i)
print(ll, len(ll))
ll.reverse()
print(ll)
print(ll.pop(), ll.pop(), ll)
try:
    e = LinkedList()
    e.pop()
except IndexError as err:
    print("error:", err)

class Tree:
    def __init__(self, key):
        self.key = key
        self.left = None
        self.right = None
    def insert(self, key):
        if key < self.key:
            if self.left is None:
                self.left = Tree(key)
            else:
                self.left.insert(key)
        else:
            if self.right is None:
                self.right = Tree(key)
            else:
                self.right.insert(key)
    def inorder(self):
        if self.left:
            yield from self.left.inorder()
        yield self.key
        if self.right:
            yield from self.right.inorder()
    def height(self):
        l = self.left.height() if self.left else 0
        r = self.right.height() if self.right else 0
        return 1 + max(l, r)

root = Tree(50)
for k in [30, 70, 20, 40, 60, 80, 10]:
    root.insert(k)
print(list(root.inorder()), root.height())
