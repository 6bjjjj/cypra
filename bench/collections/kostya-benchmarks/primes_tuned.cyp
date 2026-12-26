# nodes in one list, the children of a node are linked
#
# The primes up to 5,000,000 from the sieve of Atkin, put into a trie of their decimal digits, and those that start with 32338.
from notify import notify, notify_with_pid

UPPER_BOUND = 5000000
PREFIX = 32338

struct Node:                             # node 0 is the root; a link of 0 means that there is no node
    first: u32                           # its first child
    next: u32                            # the next child of its parent
    digit: u8                            # how it is reached from its parent
    terminal: bool

class Sieve:
    def __init__(self, limit: int):
        self.limit = limit
        self.prime = [False] * (limit + 1)

    def to_list(self) -> list[int]:
        return [2, 3] + [p for p in range(5, self.limit + 1) if self.prime[p]]

    def omit_squares(self):
        r = 5
        while r * r < self.limit:
            if self.prime[r]:
                for i in range(r * r, self.limit, r * r): self.prime[i] = False
            r += 1

    def flip(self, n: int): self.prime[n] = not self.prime[n]

    def step1(self, x: int, y: int):
        n = 4 * x * x + y * y
        if n <= self.limit and (n % 12 == 1 or n % 12 == 5): self.flip(n)
    def step2(self, x: int, y: int):
        n = 3 * x * x + y * y
        if n <= self.limit and n % 12 == 7: self.flip(n)
    def step3(self, x: int, y: int):
        n = 3 * x * x - y * y
        if x > y and n <= self.limit and n % 12 == 11: self.flip(n)

    def calc(self):
        x = 1
        while x * x < self.limit:
            y = 1
            while y * y < self.limit:
                self.step1(x, y)
                self.step2(x, y)
                self.step3(x, y)
                y += 1
            x += 1
        self.omit_squares()

def child(trie: list[Node], n: int, digit: u8) -> int:
    k = int(trie[n].first)
    while k != 0 and trie[k].digit != digit: k = int(trie[k].next)
    return k

def generate_trie(numbers: list[int]) -> list[Node]:
    trie = [Node(0, 0, 0, False)]
    digits: list[u8] = [0] * 20
    for n in numbers:
        at = len(digits)
        while n > 0:
            at -= 1
            digits[at] = u8(n % 10)
            n //= 10
        head = 0
        for i in range(at, len(digits)):
            k = child(trie, head, digits[i])
            if k == 0:
                k = len(trie)
                trie.append(Node(0, trie[head].first, digits[i], False))
                trie[head].first = u32(k)
            head = k
        trie[head].terminal = True
    return trie

struct Entry:                            # a node to visit and the number that leads to it
    node: u32
    number: u32

def find(upper_bound: int, prefix: int) -> list[int]:
    sieve = Sieve(upper_bound)
    sieve.calc()
    trie = generate_trie(sieve.to_list())
    head = 0
    for ch in str(prefix): head = child(trie, head, u8(int(ch)))
    queue = [Entry(u32(head), u32(prefix))]
    result: list[int] = []
    for e in queue:                      # the queue grows while the loop walks it
        if trie[e.node].terminal: result.append(int(e.number))
        k = trie[e.node].first
        while k != 0:
            queue.append(Entry(k, e.number * 10 + trie[k].digit))
            k = trie[k].next
    result.sort()
    return result

def main():
    assert find(100, 2) == [2, 23, 29]
    notify_with_pid("Cypra")
    results = find(UPPER_BOUND, PREFIX)
    notify("stop")
    print(results)
