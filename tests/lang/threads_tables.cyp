# Tables of a module that the program only looks into are visible to other threads, whatever else the program does: here the module threading calls functions that
# the compiler does not know.
import socket, threading
primes = [2, 3, 5, 7, 11, 13]
names = {1: "one", 2: "two", 3: "three"}
small = {2, 3}
u = threading.Thread(target=lambda: None)
u.start()
u.join()
def total(xs: list[int]) -> int: return sum(xs)
def work(k: int) -> str:
    t = 0
    for p in primes: t += p * k
    return f"{t} {names.get(k) ?? '?'} {k in small} {primes[k]} {len(names)} {total(primes)} {primes[1:3]}"
def connect(port: int) -> str:
    c = socket.create_connection(("127.0.0.1", port))
    c.settimeout(5.0)
    c.sendall(b"hello")
    t = c.recv(10).decode()
    c.close()
    return t
print((spawn work(2)).join())
print([t.join() for t in [spawn work(k) for k in range(1, 4)]])
s = socket.socket()
s.bind(("127.0.0.1", 0))
s.listen(1)
t = spawn connect(s.getsockname()[1])
c, a = s.accept()
c.sendall(c.recv(10).upper())
print(t.join())
