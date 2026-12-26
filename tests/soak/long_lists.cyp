# Lists, dicts and texts that become very long, are emptied and start again.
import time, os
END = time.monotonic() + float(os.environ.get("SOAK", "5"))
def go() -> bool: return time.monotonic() < END

class P:
    x: int
    name: str
    def __init__(self, x: int, name: str):
        self.x = x
        self.name = name
def main():
    rounds = 0
    xs: list[int] = []
    names: list[str] = []
    d: dict[int, P] = {}
    queue: list[P] = []
    while go():
        for i in range(400000): xs.append(i ^ rounds)
        for i in range(60000): names.append(f"name number {i} of round {rounds}")
        for i in range(60000): d[(i * 7919 + rounds) % 200000] = P(i, names[-1 - i % 100])
        if len(xs) > 3000000:
            xs.sort()
            if any(xs[i] > xs[i + 1] for i in range(0, len(xs) - 1, 1001)): print("WRONG")
            if rounds % 2: xs.clear()
            else: xs = []
        if len(names) > 400000: names = names[-1000:]
        if len(d) > 150000:
            for k in list(d.keys()):
                if k % 3: del d[k]
        for i in range(1000): queue.append(P(i, "x"))
        while len(queue) > 500: queue.pop(0 if len(queue) % 2 else -1)
        text = ""
        for i in range(20000): text += "ab"
        if len(text) != 40000: print("WRONG")
        rounds += 1
    print("rounds", rounds)
