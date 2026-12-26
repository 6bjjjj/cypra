# A server with its own clients: a thread for each connection, connections that end early, big and small messages.
import time, os
END = time.monotonic() + float(os.environ.get("SOAK", "5"))
def go() -> bool: return time.monotonic() < END

import net
def echo(c: net.Connection):
    try:
        while True:
            n = int.from_bytes(c.read_exactly(4), "little")
            c.send(c.read_exactly(n))
    except (net.ConnectionClosed, OSError): pass
    c.close()
def client(port: int, k: int) -> int:
    n = 0
    while go():
        try: c = net.connect("127.0.0.1", port)
        except OSError:                     # Windows keeps the ports of closed connections for a while
            time.sleep(0.05)
            continue
        for i in range(k + 1):
            data = bytes([i % 256]) * (1 + (i * 977 + n) % 30000)
            c.send(len(data).to_bytes(4, "little") + data)
            if c.read_exactly(len(data)) != data: print("WRONG")
            n += 1
        if n % 3 == 0: c.send(b"\x10\x00\x00\x00half")      # goes away in the middle of a message
        if n % 2 == 0: c.close()            # the others are forgotten
        time.sleep(0.004)
    return n
def serve(s: net.Listener):
    while True: spawn echo(s.accept())
def main():
    s = net.listen()
    t = spawn serve(s)
    ts = [spawn client(s.port, k * 5) for k in range(4)]
    print("rounds", sum([t.join() for t in ts]))
