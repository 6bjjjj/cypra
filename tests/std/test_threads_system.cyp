# Several threads at the functions of the system that have one place for the whole program in C: who sent a packet, a started program, a signal, a socket that is read and written
import os, signal, socket, subprocess, sys, tempfile, threading, time

def echoes(port: int) -> int:
    s = socket.socket(socket.AF_INET, socket.SOCK_DGRAM)
    s.bind(("127.0.0.1", 0))
    me = socket.socket(socket.AF_INET, socket.SOCK_DGRAM)
    me.bind(("127.0.0.1", 0))
    there, mine = s.getsockname()[1], me.getsockname()[1]
    wrong = 0
    for i in range(3000):
        me.sendto(b"x", ("127.0.0.1", there))
        d, a = s.recvfrom(100)
        if a[1] != mine: wrong += 1
    s.close()
    me.close()
    return wrong

test "each thread learns who sent its packet":
    t = [spawn echoes(i) for i in range(4)]
    assert [x.join() for x in t] == [0, 0, 0, 0]

def back(port: int):
    c = socket.create_connection(("127.0.0.1", port))
    while True:
        d = c.recv(65536)
        if not d: break
        c.sendall(d)
    c.close()

def count(s: socket.socket) -> int:
    n = 0
    while True:
        d = s.recv(65536)
        if not d: return n
        n += len(d)

test "one thread reads from a connection while another one with fibers writes":
    l = socket.socket()
    l.bind(("127.0.0.1", 0))
    l.listen()
    p = spawn back(l.getsockname()[1])
    c, _ = l.accept()
    t = threading.Thread(target=lambda: None)           # from now on there are fibers
    t.start()
    t.join()
    r = spawn count(c)
    block = b"x" * 20000
    for i in range(1000): c.sendall(block)
    c.shutdown(socket.SHUT_WR)
    assert r.join() == 20000000
    p.join()
    c.close()
    l.close()

def sleeper():
    return subprocess.Popen(["cmd.exe", "/c", "ping -n 20 127.0.0.1 >nul"] if os.name == "nt" else ["sleep", "20"])

test "many threads end one program":
    for again in range(5):
        p = sleeper()
        parallel for i in range(8): p.kill()
        code = p.wait()
        parallel for i in range(8): p.kill()            # its number may belong to another program by now
        assert code == (1 if os.name == "nt" else -9), code

def interrupt():
    time.sleep(0.2)
    signal.raise_signal(signal.SIGINT)

test "a signal that another thread raises reaches the main thread":
    begin = time.time()
    t = spawn interrupt()
    got = False
    try: time.sleep(10)
    except KeyboardInterrupt: got = True
    assert got and time.time() - begin < 5
    t.join()

def zones(n: int) -> int:
    good = 0
    for i in range(n):
        if os.environ.get("KEEP", "") == "here" and tempfile.gettempdir() != "" and time.localtime(0).tm_year in [1969, 1970]: good += 1
    return good

test "the environment changes while other threads ask for it, for the time and for the folder of temporary files":
    os.environ["KEEP"] = "here"
    t = [spawn zones(2000) for i in range(3)]
    for i in range(3000):
        os.environ[f"V{i % 50}"] = "x" * (i % 90)
        if i % 3 == 0: del os.environ[f"V{i % 50}"]
    assert [x.join() for x in t] == [2000, 2000, 2000]
    del os.environ["KEEP"]
test "a packet that is longer than what is asked for":
    a, b = socket.socket(socket.AF_INET, socket.SOCK_DGRAM), socket.socket(socket.AF_INET, socket.SOCK_DGRAM)
    a.bind(("127.0.0.1", 0))
    b.bind(("127.0.0.1", 0))
    b.sendto(b"0123456789", a.getsockname())
    data, sender = a.recvfrom(4)
    assert data == b"0123" and sender == b.getsockname()
