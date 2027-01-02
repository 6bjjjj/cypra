import net

extern def cys_sleep(seconds: float) threadsafe

def fails(f: fn() -> None) -> str:
    try: f()
    except Exception as e: return f"{type(e)}: {e}"
    return "no error"
def echo(c: net.Connection):
    for line in c:
        if line == "quit\n": return
        if line == "crash\n": raise ValueError("crash")
        c.send_text(">" + line)
def serve_echo(s: net.Listener): s.serve(echo)
def one_client(port: int, id: int) -> int:
    ok = 0
    with net.connect("127.0.0.1", port, timeout=20) as c:
        for i in range(50):
            c.send_text(f"{id}:{i}\n")
            if c.readline() == f">{id}:{i}\n": ok += 1
    return ok

test "echo server with many clients":
    s = net.listen()
    assert s.port > 0 and s.is_open()
    t = spawn serve_echo(s)
    clients = [spawn one_client(s.port, i) for i in range(8)]
    assert [c.join() for c in clients] == [50] * 8
    with net.connect("localhost", s.port, timeout=20) as c:
        c.send_text("a\nb\r\nlast")
        assert c.readline() == ">a\n" and c.readline() == ">b\r\n" and c.local_port > 0
        c.send_text("\nquit\n")
        assert list(c) == [">last\n"] and c.readline() == "" and c.recv() == []
    s.close()
    t.join()
    assert not s.is_open() and fails(lambda: print(net.connect("127.0.0.1", s.port, timeout=5))).startswith("ConnectionRefusedError: [Errno ")

def send_parts(s: net.Listener, parts: list[str], pause: float):
    with s.accept() as c:
        for p in parts:
            c.send_text(p)
            cys_sleep(pause)
test "buffered reading":
    with net.listen() as s:
        t = spawn send_parts(s, ["ab", "cd\nxy", "z\nrest", "123456"], 0.02)
        with net.connect("127.0.0.1", s.port, timeout=20) as c:
            assert c.read_exactly(3) == b"abc" and c.readline() == "d\n" and c.read_until(b"yz") == b"xyz"
            assert c.recv(1) == b"\n" and c.read_exactly(5) == b"rest1" and c.read_all() == b"23456" and c.recv() == []
            assert fails(lambda: print(c.read_exactly(1))) == "ConnectionClosed: connection closed after 0 of 1 bytes"
        t.join()
        t = spawn send_parts(s, ["x" * 5000], 0)
        with net.connect("127.0.0.1", s.port, timeout=20) as c:
            assert fails(lambda: print(c.readline(limit=100))) == "ValueError: line longer than 100 bytes"
        t.join()

def one_line(port: int) -> str:
    with net.connect("127.0.0.1", port, timeout=20) as c: return c.readline()
test "a crowd of clients before the first accept":
    with net.listen() as s:
        clients = [spawn one_line(s.port) for _ in range(150)]
        cys_sleep(0.1)
        for _ in clients:
            with s.accept() as c: c.send_text("ok\n")
        assert all(c.join() == "ok\n" for c in clients)

def send_big(s: net.Listener, n: int):
    with s.accept() as c:
        assert c.readline() == "go\n"
        c.send([u8(i & 255) for i in range(n)])
test "large transfer and timeout":
    with net.listen() as s:
        n = 5_000_000
        t = spawn send_big(s, n)
        with net.connect("127.0.0.1", s.port, timeout=0.3) as c:
            assert fails(lambda: print(c.recv())) == "TimeoutError: timed out"
            c.send_text("go\n")
            data = c.read_all()
            assert len(data) == n and data[1000] == 1000 & 255 and data[-1] == (n - 1) & 255
        t.join()
    assert fails(lambda: c.send(b"x")).startswith("OSError")
