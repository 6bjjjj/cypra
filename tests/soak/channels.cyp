# Channels that are made, filled, closed and dropped, also with messages that nobody has read.
import time, os
END = time.monotonic() + float(os.environ.get("SOAK", "5"))
def go() -> bool: return time.monotonic() < END

def produce(ch: Channel[(int, str)], n: int):
    try:
        for i in range(n): ch.send((i, f"message number {i} with some more text"))
    except RuntimeError: return
    ch.close()
def pump(a: Channel[list[int]], b: Channel[list[int]]) -> int:
    n = 0
    for xs in a:
        xs.append(n)
        b.send(xs)
        n += 1
    b.close()
    return n
def main():
    rounds = 0
    while go():
        ch = Channel[(int, str)](rounds % 5 + 1)
        t = spawn produce(ch, 300)
        n = 0
        for i, s in ch: n += len(s) - i % 2
        t.join()
        if n < 9000: print("WRONG", n)
        a, b = Channel[list[int]](4), Channel[list[int]](4)
        p = spawn pump(a, b)
        got = 0
        for i in range(100):
            a.send([i] * (i % 40))
            x = b.recv()
            if x is not None: got += len(x)
        a.close()
        if p.join() != 100 or got != 1850: print("WRONG", got)
        left = Channel[(int, str)](50)          # messages that nobody reads
        for i in range(50): left.send((i, "left behind, with a text that is not short"))
        early = Channel[(int, str)](2)          # closed under its sender
        q = spawn produce(early, 1000)
        for i in range(10): early.recv()
        early.close()
        q.join()
        nest = Channel[Channel[int]](3)
        for i in range(3):
            c = Channel[int](1)
            c.send(i)
            nest.send(c)
        rounds += 1
    print("rounds", rounds)
