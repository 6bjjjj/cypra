# class Node with a dict[str, Node], deque
#
# The primes up to 5,000,000 from the sieve of Atkin, put into a trie of their decimal digits, and those that start with 32338.
from collections import deque
from notify import notify, notify_with_pid

UPPER_BOUND = 5000000
PREFIX = 32338

class Node:
    children: dict[str, Node] = {}
    terminal: bool = False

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

def generate_trie(numbers: list[int]) -> Node:
    root = Node()
    for n in numbers:
        head = root
        for ch in str(n):
            if ch not in head.children: head.children[ch] = Node()
            head = head.children[ch]
        head.terminal = True
    return root

def find(upper_bound: int, prefix: int) -> list[int]:
    sieve = Sieve(upper_bound)
    sieve.calc()
    head = generate_trie(sieve.to_list())
    for ch in str(prefix): head = head.children[ch]
    queue = deque([(head, str(prefix))])
    result: list[int] = []
    while queue:
        top, text = queue.popleft()
        if top.terminal: result.append(int(text))
        for ch, node in top.children.items(): queue.append((node, text + ch))
    result.sort()
    return result

def main():
    assert find(100, 2) == [2, 23, 29]
    notify_with_pid("Cypra")
    results = find(UPPER_BOUND, PREFIX)
    notify("stop")
    print(results)
