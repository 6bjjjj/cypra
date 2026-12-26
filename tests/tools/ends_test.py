"""ends_test.py CYPRA [-n RUNS] [-j JOBS] [words]     how programs with threads end: while threads work, while a channel is full, with an exception, by sys.exit in a
thread, by Ctrl+C. Every program is built once and started RUNS times (default 20), several at a time. It must end within its time, with the right exit code and output.
What a right end looks like is what CPython does with daemon threads, or what docs/SPEC.md section 11 says."""
import concurrent.futures as cf, os, re, signal, subprocess, sys, tempfile, threading, time
from pathlib import Path
WIN = os.name == "nt"; CTRL_C = "ctrl-c"

WORK = '''
import sys, time, os
def spin(k: int) -> int:
    n = k
    while True: n = (n * 31 + 7) % 1000003
def make(k: int):
    keep: list[list[str]] = []
    while True:
        keep.append([f"{k} {i} text that is longer than fifteen bytes" for i in range(200)])
        if len(keep) > 50: keep = keep[25:]
def shout(k: int):
    i = 0
    while True:
        print(f"[{k}:{i}]" + "x" * 60 + "|")
        i += 1
def fill(ch: Channel[str]):
    i = 0
    while True:
        ch.send(f"message {i} with enough text for a parcel of its own")
        i += 1
def take(ch: Channel[str]) -> int:
    n = 0
    for s in ch: n += len(s)
    return n
def fails(k: int) -> int:
    if k % 2: raise ValueError(f"no {k}")
    return k
def leaves(k: int, code: int):
    time.sleep(k / 1000)
    sys.exit(code)
'''
# name: (program, exit code, standard output or a function that looks at it, a pattern that the error output must contain or "" for an empty one, seconds, more)
P = {}
def add(name, code, exit=0, out="end\n", err="", limit=20, **more): P[name] = (WORK + code, exit, out, err, limit, more)

add("while_they_calculate", '''
ts = [spawn spin(i) for i in range(6)]
time.sleep(0.01)
print("end")
''')
add("while_they_allocate", '''
ts = [spawn make(i) for i in range(6)]
time.sleep(0.03)
print("end")
''')
def whole_lines(t): return t.endswith("end\n") or "end\n" in t and all(re.fullmatch(r"\[\d+:\d+\]x{60}\||end|", l) for l in t.split("\n"))
add("while_they_print", '''
ts = [spawn shout(i) for i in range(4)]
time.sleep(0.02)
print("end")
''', out=whole_lines)
add("while_a_channel_is_full", '''
ch = Channel[str](3)
ts = [spawn fill(ch) for _ in range(4)]
time.sleep(0.01)
print(len(ch))
print("end")
''', out="3\nend\n")
add("while_they_wait_for_messages", '''
ch = Channel[str](3)
ts = [spawn take(ch) for _ in range(4)]
time.sleep(0.01)
print("end")
''')
add("while_messages_flow", '''
ch = Channel[str](3)
a = [spawn fill(ch) for _ in range(3)]
b = [spawn take(ch) for _ in range(3)]
time.sleep(0.02)
print("end")
''')
add("while_they_sleep", '''
def doze(): time.sleep(1000.0)
ts = [spawn doze() for _ in range(4)]
time.sleep(0.01)
print("end")
''')
add("at_once", '''
ts = [spawn make(i) for i in range(8)]
print("end")
''')
add("inside_a_function", '''
def main():
    ts = [spawn make(i) for i in range(4)]
    for i in range(20):
        t = spawn fails(i * 2)
        t.join()
    print("end")
''')
add("many_that_come_and_go", '''
total = 0
for r in range(30):
    ts = [spawn fails(i * 2) for i in range(40)]
    for t in ts: total += t.join()
print(total)
print("end")
''', out="46800\nend\n")
add("exception_in_main", '''
ts = [spawn make(i) for i in range(4)] + [spawn make(9)]
us = [spawn spin(i) for i in range(2)]
time.sleep(0.01)
print("end")
raise ValueError("the main thread fails")
''', exit=1, err="ValueError: the main thread fails")
add("exception_never_joined", '''
t = spawn fails(3)
while not t.done(): time.sleep(0.001)
print("end")
''', err="never joined.*ValueError: no 3")
add("exceptions_joined", '''
ts = [spawn fails(i) for i in range(20)]
n = 0
for t in ts:
    for again in range(2):
        try: n += t.join()
        except ValueError as e: n += 100 if str(e).startswith("no ") else 1000000
print(n)
print("end")
''', out="2180\nend\n")
add("exception_goes_through_main", '''
ts = [spawn make(i) for i in range(3)]
t = spawn fails(7)
print("end")
t.join()
''', exit=1, err="ValueError: no 7")
add("exit_in_main", '''
ts = [spawn make(i) for i in range(4)]
time.sleep(0.01)
print("end")
sys.exit(3)
''', exit=3)
for where, wait in dict(join="t.join()", receive="Channel[int](1).recv()", sleep="time.sleep(1000.0)", calculate="spin(1)", allocate="make(1)", send='fill(Channel[str](2))', parallel="parallel for i in range(4): spin(i)").items():
    add(f"exit_in_a_thread_while_main_waits_{where}", f'''
print("end")
sys.stdout.flush()
t = spawn leaves(10, 4)
{wait}
''', exit=4)
add("exit_in_several_threads", '''
print("end")
ts = [spawn leaves(5, 5) for _ in range(8)]
time.sleep(0.005)
sys.exit(5)
''', exit=5)
add("exit_in_a_parallel_loop", '''
print("end")
us = [spawn make(i) for i in range(2)]
def stop(i: int) -> int:
    if i == 70: sys.exit(6)
    return i
xs = parallel [stop(i) for i in range(1000)]
print("not here")
''', exit=6)
add("exception_in_a_parallel_loop", '''
us = [spawn make(i) for i in range(2)]
n = 0
for r in range(50):
    try: xs = parallel [fails(i * 2 + i // 500) for i in range(1000)]
    except ValueError as e: n += 1
print(n)
print("end")
''', out="50\nend\n")
add("parallel_loops_in_threads", '''
def loops(k: int) -> int:
    n = 0
    for r in range(20):
        parallel for i in range(500): n += i % 7 * k
    return n
ts = [spawn loops(i) for i in range(6)]
us = [spawn loops(i) for i in range(6)]
print([t.join() for t in ts])
print("end")
''', out="[0, 29880, 59760, 89640, 119520, 149400]\nend\n")
for where, call in dict(main="deep(0)", a_thread="(spawn deep(0)).join()", a_parallel_loop="print(parallel [deep(i) for i in range(8)])", several_threads="for t in [spawn deep(i) for i in range(4)]: t.join()").items():
    add(f"too_deep_recursion_in_{where}", f'''
def deep(n: int) -> int: return 0 if n < 0 else deep(n + 1) + n % 3
ts = [spawn make(i) for i in range(2)]
print("end")
{call}
''', exit=1, err="RecursionError: stack overflow", limit=60)
add("no_memory_in_a_thread", '''
def huge(k: int) -> int:
    try:
        xs = [0] * (1 << 45)
        return len(xs)
    except MemoryError: return k
ts = [spawn huge(i) for i in range(4)]
print([t.join() for t in ts])
print("end")
''', out="[0, 1, 2, 3]\nend\n")
add("a_channel_closed_under_the_senders", '''
def push(ch: Channel[str]) -> int:
    n = 0
    try:
        while True:
            ch.send("a text that is longer than fifteen bytes")
            n += 1
    except RuntimeError: return n
n = 0
for r in range(20):
    ch = Channel[str](2)
    ts = [spawn push(ch) for _ in range(3)]
    for _ in range(50): n += len(ch.recv() ?? "")
    ch.close()
    sent = sum([t.join() for t in ts])
    got = 50
    for s in ch: got += 1
    if sent != got: print("lost", sent, got)
print(n)
print("end")
''', out="40000\nend\n")
add("a_thousand_threads", '''
def nap(k: int) -> int:
    time.sleep(0.05)
    return k
ts: list[Task[int]] = []
failed = 0
for i in range(1000):
    try: ts.append(spawn nap(i))
    except RuntimeError: failed += 1
print(sum([t.join() for t in ts]) == sum(range(1000)) or failed > 0)
print("end")
''', out="True\nend\n", limit=60)
add("atexit_and_threads", '''
import atexit
names = ["a", "b"]
def bye():
    names.append("c")
    print(names, sum([len(x) for x in [[1, 2], [3]]]))
atexit.register(bye)
ts = [spawn make(i) for i in range(3)]
time.sleep(0.01)
print("end")
''', out="end\n['a', 'b', 'c'] 3\n")
add("atexit_and_exit_in_a_thread", '''
import atexit
names = ["a", "b"]
def bye():
    for i in range(20000): names.append(f"a longer text {i} for the heap")
    print(len(names))
atexit.register(bye)
print("end")
sys.stdout.flush()
ts = [spawn leaves(3, 7) for _ in range(2)]
while True: names = [n + "x" for n in names][:2]
''', exit=7, out=lambda t: t in ("end\n", "end\n20002\n"))
add("files_open_in_threads", '''
def write(k: int) -> int:
    f = open(f"{os.environ['ENDS_FILE']}{k}", "w")
    for i in range(3000): f.write(f"line {i}\\n")
    return k
ts = [spawn write(i) for i in range(4)]
n = 0
for t in ts: n += t.join()
for i in range(4): n += len(open(f"{os.environ['ENDS_FILE']}{i}").read().split("\\n"))
print(n)
print("end")
''', out="12010\nend\n")
add("the_reader_goes_away", '''
ts = [spawn shout(i) for i in range(3)]
time.sleep(1000.0)
''', exit=None, out=None, err=None, closes=True)
add("daemons_and_others", '''
import threading
seen: list[int] = []
def slow(k: int):
    time.sleep(0.01 * k)
    seen.append(k)
    print("thread", k)
def forever():
    while True: time.sleep(0.001)
for k in range(3): threading.Thread(target=slow, args=(k,)).start()
threading.Thread(target=forever, daemon=True).start()
print("end")
''', out="end\nthread 0\nthread 1\nthread 2\n")
add("asyncio_left_alone", '''
import asyncio
async def worker(k: int):
    while True: await asyncio.sleep(0.001)
async def main():
    ts = [asyncio.create_task(worker(i)) for i in range(5)]
    await asyncio.sleep(0.02)
    ts[0].cancel()
    try: await ts[0]
    except asyncio.CancelledError: print("cancelled")
    print("end")
asyncio.run(main())
''', out="cancelled\nend\n")
add("sockets_in_use", '''
import socket
def serve(ch: Channel[int]):
    s = socket.socket()
    s.bind(("127.0.0.1", 0))
    s.listen(5)
    ch.send(s.getsockname()[1])
    while True:
        c, a = s.accept()
        c.sendall(c.recv(100))
def client(port: int) -> int:
    n = 0
    while True:
        c = socket.create_connection(("127.0.0.1", port))
        c.sendall(b"hello")
        n += len(c.recv(100))
        c.close()
ch = Channel[int](1)
a = spawn serve(ch)
port = ch.recv() ?? 0
b = [spawn client(port) for _ in range(3)]
c = socket.create_connection(("127.0.0.1", port))
c.sendall(b"hello")
print(c.recv(100))
time.sleep(0.03)
print("end")
''', out="b'hello'\nend\n")
NET = '''
import net, threading
# the main thread has fibers now, the spawned one has none
u = threading.Thread(target=lambda: time.sleep(0.001))
u.start()
u.join()
'''
add("a_sender_that_nobody_listens_to", NET + '''
def send(port: int) -> str:
    c = net.connect("127.0.0.1", port)
    c.settimeout(0.3)
    data = b"x" * 1000000
    try:
        for i in range(200): c.send(data)
    except TimeoutError: return "timeout"
    return "sent"
s = net.listen()
t = spawn send(s.port)
c = s.accept()
print(t.join())
print("end")
''', out="timeout\nend\n")
add("a_slow_listener", NET + '''
def send(port: int) -> int:
    c = net.connect("127.0.0.1", port)
    before = time.process_time()
    for i in range(30): c.send(b"x" * 1000000)
    c.close()
    return int((time.process_time() - before) * 1000)
s = net.listen()
t = spawn send(s.port)
c = s.accept()
time.sleep(0.6)
print(len(c.read_all()), t.join() < 450)      # it waited, and did not ask again and again
print("end")
''', out="30000000 True\nend\n")
SERVER = '''
import net, socket, subprocess
def echo(c: net.Connection):
    try: c.send(c.recv(100))
    except OSError: pass
def serve(ch: Channel[int]):
    s = net.listen()
    ch.send(s.port)
    while True: spawn echo(s.accept())          # nobody closes these
ch = Channel[int](1)
server = spawn serve(ch)
port = ch.recv() ?? 0
def ask(text: str) -> str:
    c = net.connect("127.0.0.1", port)
    c.send_text(text)
    return c.recv(100).decode()
'''
add("forgotten_connections", SERVER + '''
n = 0
for i in range(1500): n += len(ask(f"number {i % 10}"))
print(n)
print("end")
''', out="12000\nend\n", files=128, limit=60)
add("forgotten_sockets", SERVER + '''
def old(k: int) -> int:
    s = socket.socket(socket.AF_INET, socket.SOCK_STREAM)
    s.connect(("127.0.0.1", port))
    s.sendall(b"abc")
    u = socket.socket(socket.AF_INET, socket.SOCK_DGRAM)
    return len(s.recv(10)) + (k & 0)
n = 0
for i in range(800): n += old(i)
print(n)
print("end")
''', out="2400\nend\n", files=128, limit=60)
add("forgotten_connections_of_threads", SERVER + '''
def use(c: net.Connection, k: int) -> int:
    c.send_text(f"thread {k % 10}")
    return len(c.recv(100))
def dial() -> net.Connection: return net.connect("127.0.0.1", port)
n = 0
for i in range(300):
    c = net.connect("127.0.0.1", port)
    t = spawn use(c, i)                          # two threads hold it
    if i % 2: n += t.join()
    else: n += use((spawn dial()).join(), i)     # and here one that a thread has made
print(n)
print("end")
''', out="2400\nend\n", files=128, limit=60)
add("a_connection_in_use_is_not_closed", SERVER + '''
def keep(k: int) -> net.Connection:
    c = net.connect("127.0.0.1", port)
    return c
kept = [keep(i) for i in range(20)]
for i in range(300): ask("x")                    # the collector runs in between
junk = [[str(i) * 10 for i in range(1000)] for _ in range(200)]
n = 0
for c in kept:
    c.send_text("still open")
    n += len(c.recv(100))
print(n, len(junk))
print("end")
''', out="200 200\nend\n", files=128, limit=60)
add("forgotten_processes", SERVER + '''
cmd = ["cmd", "/c", "echo hello"] if sys.platform == "win32" else ["echo", "hello"]
n = 0
for i in range(60 if sys.platform == "win32" else 300):
    p = subprocess.Popen(cmd, stdout=subprocess.PIPE, stderr=subprocess.PIPE)
    if i % 3 == 0: n += len(p.stdout.read().strip())
    if i % 3 != 2: p.wait()                      # the others are forgotten while they run
print(n == (100 if sys.platform == "win32" else 500))
print("end")
''', out="True\nend\n", files=64, limit=120)
add("atexit_with_threading", '''
import atexit, threading
atexit.register(print, "goodbye")
def slow():
    time.sleep(0.02)
    print("thread")
threading.Thread(target=slow).start()
atexit.register(print, "last but one")
print("end")
''', out="end\nthread\nlast but one\ngoodbye\n")
# Ctrl+C: the main thread gets KeyboardInterrupt wherever it waits, and in a loop that makes objects
import_net = "import net, queue, threading, asyncio, subprocess, signal"
WAITS = dict(sleeps="time.sleep(1000.0)", allocates="make(1)", joins="(spawn spin(1)).join()", receives="Channel[int](1).recv()", sends="fill(Channel[str](2))", reads="input()",
    runs_a_parallel_loop="while sum(parallel [spun(i) for i in range(100000)]) > 0: pass", accepts="net.listen().accept()", receives_from_a_socket="quiet().recv()", sends_to_a_socket="flood(quiet())",
    polls_a_socket="quiet().poll(1000.0)", waits_for_a_process="subprocess.run(SLOW, stdout=subprocess.DEVNULL)", reads_from_a_process="subprocess.run(SLOW, capture_output=True)", waits_for_popen="subprocess.Popen(SLOW, stdout=subprocess.DEVNULL).wait()",
    reads_a_pipe="subprocess.Popen(SLOW, stdout=subprocess.PIPE).stdout.read()", gets_from_a_queue="queue_get()", joins_a_thread="join_thread()", waits_for_an_event="event_wait()", runs_a_pool="pool()")
MORE = import_net + '''
from concurrent.futures import ThreadPoolExecutor
SLOW = ["ping", "-n", "8", "127.0.0.1"] if sys.platform == "win32" else ["sleep", "8"]
def spun(i: int) -> int:
    n = i
    for k in range(4000): n = (n * 31 + k) % 1000003
    return n
keep: list[net.Listener] = []
def quiet() -> net.Connection:
    keep.append(net.listen())
    return net.connect("127.0.0.1", keep[-1].port)
def flood(c: net.Connection):
    while True: c.send(b"x" * 1000000)
def tick(): 
    while True: time.sleep(0.01)
def queue_get():
    threading.Thread(target=tick, daemon=True).start()
    q: queue.Queue[int] = queue.Queue()
    q.get()
def join_thread():
    t = threading.Thread(target=tick, daemon=True)
    t.start()
    t.join()
def event_wait():
    threading.Thread(target=tick, daemon=True).start()
    threading.Event().wait()
def slow(k: int) -> int:
    time.sleep(0.3)
    return k
def pool():
    with ThreadPoolExecutor(4) as ex:
        fs = [ex.submit(slow, i) for i in range(400)]
        try: print(sum([f.result() for f in fs]))
        except KeyboardInterrupt:
            for f in fs: f.cancel()
            raise
class Guard:
    def __enter__(self) -> Guard: return self
    def __exit__(self): print("with")
'''
for how, wait in WAITS.items():
    add(f"ctrl_c_while_main_{how}", MORE + f'''
def main():
    print("begin")
    try:
        with Guard():
            eprint("ready")
            {wait}
            print("not here")
    except KeyboardInterrupt as e: print("caught", repr(str(e)))
    finally: print("finally")
    print("end")
''', out="begin\nwith\ncaught ''\nfinally\nend\n", err=None, interrupt=True)
add("ctrl_c_not_caught", '''
import atexit
atexit.register(print, "goodbye")
print("begin")
eprint("ready")
try: time.sleep(1000.0)
finally: print("finally")
''', exit=CTRL_C, out="begin\nfinally\ngoodbye\n", err="KeyboardInterrupt", interrupt=True)
add("ctrl_c_not_caught_with_threads", '''
ts = [spawn make(i) for i in range(3)] + [spawn make(5)]
us = [spawn shout(i) for i in range(2)]
eprint("ready")
ts[0].join()
''', exit=CTRL_C, out=None, err="KeyboardInterrupt", interrupt=True)
add("ctrl_c_while_main_calculates", '''
print("printed before")
eprint("ready")
print(spin(3))
''', exit=CTRL_C, out="printed before\n", err=None, interrupt=True, slowly=(1.7, 17))
add("ctrl_c_twice_while_main_calculates", '''
print("printed before")
eprint("ready")
print(spin(3))
''', exit=CTRL_C, out="printed before\n", err=None, interrupt=True, twice=True, slowly=(0, 10))
add("ctrl_c_again_and_again", '''
n = 0
eprint("ready")
while n < 3:
    try: time.sleep(1000.0)
    except KeyboardInterrupt:
        n += 1
        eprint("ready")
print(n)
print("end")
''', out="3\nend\n", err=None, interrupt=True, times=3)
add("ctrl_c_and_asyncio", '''
import asyncio
async def other():
    try: await asyncio.sleep(1000.0)
    except asyncio.CancelledError:
        print("other cancelled")
        raise
async def main():
    t = asyncio.create_task(other())
    await asyncio.sleep(0)
    eprint("ready")
    try: await asyncio.sleep(1000.0)
    except asyncio.CancelledError:
        print("main cancelled")
        raise
    finally: print("finally")
try: asyncio.run(main())
except KeyboardInterrupt: print("interrupt")
print("end")
''', out="main cancelled\nfinally\nother cancelled\ninterrupt\nend\n", err=None, interrupt=True)
add("ctrl_c_with_a_function", '''
import signal
seen: list[str] = []
def stop(number, frame):
    seen.append(signal.Signals(number).name)
    print("function", len(seen))
old = signal.signal(signal.SIGINT, stop)
if sys.platform == "win32": signal.signal(signal.SIGBREAK, stop)
eprint("ready")
before = time.monotonic()
time.sleep(0.5)            # goes on after the function
print(time.monotonic() - before > 0.49, len(seen), seen[0] in ("SIGINT", "SIGBREAK"), old is signal.SIG_DFL)
print("end")
''', out="function 1\nTrue 1 True True\nend\n", err=None, interrupt=True)
add("ctrl_c_with_a_function_that_exits", '''
import signal
def stop(number, frame):
    print("stop")
    sys.exit(3)
for s in [signal.SIGINT, signal.SIGTERM] + ([signal.SIGBREAK] if sys.platform == "win32" else []): signal.signal(s, stop)
eprint("ready")
try: Channel[int](1).recv()
finally: print("finally")
''', exit=3, out="stop\nfinally\n", err=None, interrupt=True)
add("ctrl_c_ignored", '''
import signal
signal.signal(signal.SIGINT, signal.SIG_IGN)
if sys.platform == "win32": signal.signal(signal.SIGBREAK, signal.SIG_IGN)
eprint("ready")
time.sleep(0.4)
print("end")
''', err=None, interrupt=True)
add("a_function_sets_an_event", '''
import signal, threading
stop = threading.Event()
def on(number, frame): stop.set()
signal.signal(signal.SIGINT, on)
if sys.platform == "win32": signal.signal(signal.SIGBREAK, on)
eprint("ready")
stop.wait()                # nobody else could set it: no deadlock, because a signal may come
print("end")
''', err=None, interrupt=True)
add("raise_signal", '''
import signal
def on(number, frame): print("on", number, frame)
signal.signal(signal.SIGTERM, on)
signal.raise_signal(signal.SIGTERM)
try:
    signal.raise_signal(signal.SIGINT)
    time.sleep(1.0)
except KeyboardInterrupt: print("interrupt")
try: signal.signal(1234, on)
except ValueError: print("no such signal")
print("end")
''', out="on 15 None\ninterrupt\nno such signal\nend\n")
if not WIN:
    add("sigterm_with_a_function", '''
import signal
def on(number, frame): sys.exit(5)
signal.signal(signal.SIGTERM, on)
eprint("ready")
try: time.sleep(1000.0)
finally: print("end")
''', exit=5, err=None, interrupt=signal.SIGTERM)
    add("sigterm_without_one", '''
eprint("ready")
time.sleep(1000.0)
''', exit=-15, out="", err=None, interrupt=signal.SIGTERM)

def start(exe, more, name, k):
    env = dict(os.environ, ENDS_FILE=str(exe) + f"_{k}_")
    flags = dict(creationflags=subprocess.CREATE_NEW_PROCESS_GROUP) if WIN else {}
    if not WIN:
        import resource
        def before():
            signal.signal(signal.SIGINT, signal.SIG_DFL)       # a shell lets the jobs that it starts with & ignore it
            if "files" in more: resource.setrlimit(resource.RLIMIT_NOFILE, (more["files"], more["files"]))
        flags["preexec_fn"] = before
    return subprocess.Popen([str(exe)], stdin=subprocess.PIPE if more.get("interrupt") else subprocess.DEVNULL, stdout=subprocess.PIPE, stderr=subprocess.PIPE, env=env, cwd=exe.parent, **flags)
def one(exe, name, k):
    code, want, out, err, limit, more = P[name]
    p = start(exe, more, name, k); t0 = time.time(); got = {}
    if more.get("closes"):
        p.stdout.read(2000); p.stdout.close()
        try: p.wait(limit); e = p.stderr.read().decode("utf-8", "replace"); return "" if p.returncode in (0, 1, -13) and "internal" not in e else f"exit {p.returncode} {e[:300]}"
        except subprocess.TimeoutExpired: p.kill(); p.wait(); return f"does not end after {limit} s"
    rs = [threading.Thread(target=lambda: got.__setitem__("o", p.stdout.read()), daemon=True)]; rs[0].start()      # a full pipe would stop the program
    if more.get("interrupt"):
        kind = signal.CTRL_BREAK_EVENT if WIN else signal.SIGINT if more["interrupt"] is True else more["interrupt"]
        for _ in range(more.get("times", 1)): p.stderr.readline(); time.sleep(0.03 + k % 7 * 0.013); t0 = time.time(); p.send_signal(kind)
        if more.get("twice"): time.sleep(0.3); p.send_signal(kind)
    rs.append(threading.Thread(target=lambda: got.__setitem__("e", p.stderr.read()), daemon=True)); rs[1].start()
    try: p.wait(limit)
    except subprocess.TimeoutExpired: p.kill(); p.wait(); [r.join(5) for r in rs]; return f"does not end after {limit} s; output {got.get('o', b'')[-200:]!r} {got.get('e', b'')[-200:]!r}"
    [r.join(5) for r in rs]; o, e = (got.get(x, b"").decode("utf-8", "replace").replace("\r\n", "\n") for x in "oe"); bad = []
    if more.get("interrupt") and p.stdin: p.stdin.close()
    if "slowly" in more and not more["slowly"][0] <= time.time() - t0 <= more["slowly"][1]: bad.append(f"ended after {time.time() - t0:.1f} s")
    if want == CTRL_C: ok = p.returncode in ((0xC000013A, 0xC000013A - (1 << 32)) if WIN else (-2,))
    else: ok = want is None or p.returncode == want
    if not ok: bad.append(f"exit {p.returncode} instead of {want}")
    if callable(out) and not out(o) or isinstance(out, str) and o != out: bad.append(f"output {o[-300:]!r}")
    if err == "" and e or err and not re.search(err, e, re.S): bad.append(f"errors {e[-400:]!r}")
    return "; ".join(bad)
def main():
    a = sys.argv[1:]; runs, jobs = 20, 8
    if "-n" in a: i = a.index("-n"); runs = int(a[i + 1]); del a[i:i + 2]
    if "-j" in a: i = a.index("-j"); jobs = int(a[i + 1]); del a[i:i + 2]
    if not a: sys.exit(__doc__)
    cypra, words = str(Path(a[0]).resolve()), a[1:]; names = [n for n in P if not words or any(w in n for w in words)]; failed = 0
    with tempfile.TemporaryDirectory(prefix="ends", ignore_cleanup_errors=True) as d, cf.ThreadPoolExecutor(jobs) as pool:
        def build(n):
            f = Path(d) / f"{n}.cyp"; f.write_text(P[n][0], encoding="utf-8"); exe = f.with_suffix(".exe" if WIN else ""); r = subprocess.run([cypra, "build", str(f), "-o", str(exe)], capture_output=True, text=True, encoding="utf-8", errors="replace"); return exe, r
        built = dict(zip(names, pool.map(build, names)))
        for n in names:
            exe, r = built[n]
            if r.returncode: print(f"FAIL {n}: not built: {r.stderr[-600:]}", flush=True); failed += 1; continue
            t0 = time.time(); res = [x for x in pool.map(lambda k: one(exe, n, k), range(runs)) if x]; kinds = {}
            for x in res: kinds.setdefault(re.sub(r"\d+", "#", x)[:80], []).append(x)
            if res: failed += 1; print(f"FAIL {n}: {len(res)} of {runs}\n" + "\n".join(f"      {len(v)} x {v[0][:700]}" for v in kinds.values()), flush=True)
            else: print(f"ok   {n} {time.time() - t0:.1f} s", flush=True)
    print(f"{len(names) - failed} of {len(names)} passed"); sys.exit(failed > 0)
if __name__ == "__main__": main()
