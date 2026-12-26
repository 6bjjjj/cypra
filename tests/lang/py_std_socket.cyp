import socket, threading, asyncio
print(socket.gethostname() != "", socket.gethostbyname("localhost"), socket.inet_ntoa(b"\x7f\x00\x00\x01"), socket.inet_aton("10.0.0.1").hex(), socket.htons(80), socket.htonl(1))
server = socket.socket(socket.AF_INET, socket.SOCK_STREAM)
server.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEADDR, 1)
server.bind(("127.0.0.1", 0))
server.listen(5)
port = server.getsockname()[1]
def handle(conn, addr):
    with conn:
        while True:
            data = conn.recv(1024)
            if not data: break
            conn.sendall(data.upper())
def serve(n):
    for _ in range(n):
        conn, addr = server.accept()
        threading.Thread(target=handle, args=(conn, addr), daemon=True).start()
t = threading.Thread(target=serve, args=(3,))
t.start()
with socket.socket() as s:
    s.connect(("127.0.0.1", port))
    s.sendall(b"hello")
    print(s.recv(1024), s.getpeername() == ("127.0.0.1", port), s.fileno() >= 0)
    s.sendall(b"again")
    print(s.recv(3), s.recv(100))
a, b = socket.create_connection(("127.0.0.1", port), timeout=5), socket.create_connection(("127.0.0.1", port))
b.sendall(b"from b"); a.sendall(b"from a")
print(a.recv(100), b.recv(100))
f = a.makefile("rw")
f.write("line one\nline two\n"); f.flush()
print(f.readline(), f.readline(), end="")
a.settimeout(0.05)
try: a.recv(10)
except socket.timeout as e: print("timeout", e)
a.shutdown(socket.SHUT_WR)
print(a.recv(10))
a.close(); b.close(); t.join(); server.close()
try: socket.create_connection(("127.0.0.1", port), timeout=2)
except OSError as e: print("refused")
u, v = socket.socket(socket.AF_INET, socket.SOCK_DGRAM), socket.socket(socket.AF_INET, socket.SOCK_DGRAM)
u.bind(("127.0.0.1", 0))
v.sendto(b"packet", ("127.0.0.1", u.getsockname()[1]))
d, who = u.recvfrom(1000)
u.sendto(b"back " + d, who)
print(d, v.recvfrom(1000)[0], who[0])
u.close(); v.close()
big = b"x" * 3000000
async def echo(reader, writer):
    n = 0
    while True:
        chunk = await reader.read(65536)
        if not chunk: break
        n += len(chunk)
    writer.write(f"{n} bytes\n".encode())
    await writer.drain()
    writer.close()
async def main():
    srv = await asyncio.start_server(echo, "127.0.0.1", 0)
    p = srv.sockets[0].getsockname()[1]
    async def client(k):
        r, w = await asyncio.open_connection("127.0.0.1", p)
        w.write(big[:len(big) // k])
        await w.drain()
        w.write_eof()
        line = await r.readline()
        w.close()
        return line
    print(await asyncio.gather(client(1), client(2), client(3)))
    srv.close()
asyncio.run(main())
