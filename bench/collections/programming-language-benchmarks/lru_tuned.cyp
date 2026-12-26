# arena, u32 links, a table made for the cache
import sys

struct Node:                             # an entry in the list from the most to the least recently used one
    key: u32
    value: u32
    prev: u32
    next: u32
struct Slot:                             # a place of the hash table; node 0 is not an entry, so 0 means empty
    key: u32
    node: u32
HEAD = 0                                 # the first two nodes are the ends of the list, so that no link is ever missing
TAIL = 1

class LRU:
    size: int
    nodes: list[Node]
    slots: list[Slot]
    mask: int
    shift: int

    def __init__(self, size: int):
        bits = (4 * size - 1).bit_length()               # at most a quarter is in use: nine of ten lookups search for a key that is not there
        self.size = size
        self.nodes = [Node(0, 0, 0, 0)] * 2
        self.nodes[HEAD].next = u32(TAIL)
        self.nodes[TAIL].prev = u32(HEAD)
        self.slots = [Slot(0, 0)] * (1 << bits)
        self.mask = (1 << bits) - 1
        self.shift = 32 - bits

    @inline
    def home(self, key: u32) -> int: return int(key *% 2654435769 >> self.shift)

    # The slot of the key, or the empty one where it would go
    @inline
    def find(self, key: u32) -> int:
        slots, mask = self.slots, self.mask
        i = self.home(key)
        while slots[i].node != 0 and slots[i].key != key: i = (i +% 1) & mask
        return i

    # Empties a slot. Later entries of the same run move back over the hole, so that no marks for removed keys are needed.
    def clear_slot(self, at: int):
        slots, mask = self.slots, self.mask
        hole, i = at, at
        while True:
            i = (i +% 1) & mask
            s = slots[i]
            if s.node == 0: break
            if (i -% self.home(s.key)) & mask >= (i -% hole) & mask:
                slots[hole] = s
                hole = i
        slots[hole].node = 0

    @inline
    def unlink(self, n: u32):
        nodes = self.nodes
        p, q = nodes[n].prev, nodes[n].next
        nodes[p].next = q
        nodes[q].prev = p
    @inline
    def link_front(self, n: u32):
        nodes = self.nodes
        q = nodes[HEAD].next
        nodes[n].prev = u32(HEAD)
        nodes[n].next = q
        nodes[q].prev = n
        nodes[HEAD].next = n

    @inline
    def has(self, key: u32) -> bool:
        n = self.slots[self.find(key)].node
        if n == 0: return False
        self.unlink(n)
        self.link_front(n)
        return True

    @inline
    def put(self, key: u32, value: u32):
        at = self.find(key)
        n = self.slots[at].node
        if n != 0:
            self.nodes[n].value = value
            self.unlink(n)
        elif len(self.nodes) < self.size + 2:
            n = u32(len(self.nodes))
            self.nodes.append(Node(key, value, 0, 0))
            self.slots[at] = Slot(key, n)
        else:                            # the least recently used entry makes room
            n = self.nodes[TAIL].prev
            old = self.find(self.nodes[n].key)
            self.unlink(n)
            self.nodes[n].key = key
            self.nodes[n].value = value
            self.slots[at] = Slot(key, n)
            self.clear_slot(old)
        self.link_front(n)

@inline
def lcg(seed: u32) -> u32: return (seed *% 1103515245 +% 12345) & 0x7FFFFFFF

def main():
    size, n = int(sys.argv[1]), int(sys.argv[2])
    cache = LRU(size)
    keys = u32(size * 10)
    a: u32 = 0
    b: u32 = 1
    hit, missed = 0, 0
    for _ in range(n):
        a = lcg(a)
        cache.put(a % keys, a % keys)
        b = lcg(b)
        if cache.has(b % keys): hit += 1
        else: missed += 1
    print(hit)
    print(missed)
main()
