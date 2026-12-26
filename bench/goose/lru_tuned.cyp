# arena, u32 links, open addressing
from rng import xs_next, xs_mod
N = 8000000                              # BENCH_N
CAP = N // 8
KEYS = CAP * 2

struct Node:                             # an entry in the list from the most to the least recently used one
    key: u32
    val: i32
    prev: u32
    next: u32
struct Slot:                             # a place of the hash table; node 0 is not an entry, so 0 means empty
    key: u32
    node: u32
HEAD = 0                                 # the first two nodes are the ends of the list, so that no link is ever missing
TAIL = 1

@inline
def home(key: u32, mask: int) -> int: return int(u64(key) *% 0x9E3779B97F4A7C15 >> 24) & mask

# The slot of the key, or the empty one where it would go
@inline
def find(slots: list[Slot], mask: int, key: u32) -> int:
    i = home(key, mask)
    while slots[i].node != 0 and slots[i].key != key: i = (i +% 1) & mask
    return i

# Empties a slot. Later entries of the same run move back over the hole, so that no marks for removed keys are needed.
def clear_slot(slots: list[Slot], mask: int, at: int):
    hole, i = at, at
    while True:
        i = (i +% 1) & mask
        s = slots[i]
        if s.node == 0: break
        if (i -% home(s.key, mask)) & mask >= (i -% hole) & mask:
            slots[hole] = s
            hole = i
    slots[hole].node = 0

@inline
def unlink(nodes: list[Node], n: u32):
    p, q = nodes[n].prev, nodes[n].next
    nodes[p].next = q
    nodes[q].prev = p

@inline
def link_front(nodes: list[Node], n: u32):
    q = nodes[HEAD].next
    nodes[n].prev = u32(HEAD)
    nodes[n].next = q
    nodes[q].prev = n
    nodes[HEAD].next = n

def main():
    size = 1 << (CAP * 2 - 1).bit_length()
    mask = size - 1
    slots = [Slot(0, 0)] * size
    nodes = [Node(0, 0, 0, 0)] * (CAP + 2)
    nodes[HEAD].next = u32(TAIL)
    used: u32 = 2                        # nodes from here on have never been in use
    free: u32 = 0                        # the first node of those that are free again, linked by next
    count, hits, misses, removes = 0, 0, 0, 0
    r: u64 = 12345
    for _ in range(N):
        r = xs_next(r)
        a = xs_mod(r, KEYS)
        key = u32(a * a // KEYS)         # small keys are more frequent
        at = find(slots, mask, key)
        n = slots[at].node
        if xs_mod(r >> 40, 16) == 0:     # an entry becomes invalid
            if n != 0:
                unlink(nodes, n)
                clear_slot(slots, mask, at)
                nodes[n].next = free
                free = n
                count -= 1
                removes += 1
        elif n != 0:
            nodes[n].val += 1
            unlink(nodes, n)
            link_front(nodes, n)
            hits += 1
        else:
            misses += 1
            if count == CAP:             # the least recently used entry makes room
                n = nodes[TAIL].prev
                unlink(nodes, n)
                clear_slot(slots, mask, find(slots, mask, nodes[n].key))
                at = find(slots, mask, key)      # entries may have moved
            else:
                count += 1
                if free != 0:
                    n = free
                    free = nodes[n].next
                else:
                    n = used
                    used += 1
            nodes[n].key = key
            nodes[n].val = i32(key % 1000)
            link_front(nodes, n)
            slots[at] = Slot(key, n)

    walk: u64 = 0
    total = 0
    n = nodes[HEAD].next
    while n != TAIL:
        walk = walk *% 31 +% u64(nodes[n].key)
        total += nodes[n].val
        n = nodes[n].next
    print(hits)
    print(misses)
    print(removes)
    print(count)
    print(walk)
    print(total)
main()
