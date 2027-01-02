import http, os, time, threading, datetime
from http import net, Request, Response

extern def cys_sleep(seconds: float) threadsafe

def fails(f: fn() -> None) -> str:
    try: f()
    except Exception as e: return f"{type(e)}: {e}"
    return "no error"

def dump(r: Request) -> Response:
    return http.text(f"{r.method} {r.path} {r.query} {r.params} {r.headers.get('Content-Type')} {r.headers.get('X-A')} [{r.text}]")
def broken(r: Request) -> Response: raise KeyError("oops")
def make_app(tag: str) -> http.Server:
    app = http.Server(max_body=1000)
    app.get("/", lambda r: http.html(f"<b>{tag}</b>"))
    for m in ["GET", "POST", "PUT", "PATCH", "DELETE"]: app.route(m, "/dump/{id}", dump)
    app.get("/files/{path...}", dump)
    app.get("/broken", broken)
    app.get("/json", lambda r: http.json("[1, 2]"))
    app.get("/none", lambda r: Response(204))
    app.get("/latin", lambda r: Response(200, b"\xe9", "text/plain; charset=iso-8859-1", {"X-T": tag}))
    app.get("/r/{n}", lambda r: http.redirect("/" if int(r.params["n"]) == 0 else f"../r/{int(r.params['n']) - 1}?x=1"))
    app.get("/loop", lambda r: http.redirect("/loop"))
    app.post("/r303", lambda r: http.redirect("/dump/x", 303))
    app.post("/r307", lambda r: http.redirect("/dump/x", 307))
    app.post("/form", lambda r: http.text(r.form()["b c"]))
    return app
def run(app: http.Server): app.serve_forever()

test "client and server":
    app = make_app("hi")
    t = spawn run(app)
    u = app.url
    r = http.get(u, timeout=20)
    assert r.status == 200 and r.ok and r.reason == "OK" and r.text == "<b>hi</b>" and r.headers["content-type"] == "text/html; charset=utf-8" and r.headers["Date"].endswith(" GMT")
    assert http.get(u + "/dump/a%20b%2Fc?q=1&z=%C3%A9+x", headers={"X-A": "v"}).text == "GET /dump/a b/c {'q': '1', 'z': 'é x'} {'id': 'a b/c'}  v []"
    assert http.get(u + "/dump/é ü", params={"k": "a&b=c d"}).text == "GET /dump/é ü {'k': 'a&b=c d'} {'id': 'é ü'}   []"
    assert http.get(u + "/files/a/b.txt").text.startswith("GET /files/a/b.txt {} {'path': 'a/b.txt'}")
    assert http.post(u + "/dump/1", data="héllo").text == "POST /dump/1 {} {'id': '1'} text/plain; charset=utf-8  [héllo]"
    assert http.put(u + "/dump/1", json="{}").text == "PUT /dump/1 {} {'id': '1'} application/json  [{}]" and http.patch(u + "/dump/1", data=b"xy").text.endswith("[xy]")
    assert http.delete(u + "/dump/1").text.startswith("DELETE") and http.post(u + "/form", data={"a": "1", "b c": "2 & é"}).text == "2 & é"
    assert http.get(u + "/none").content == [] and http.get(u + "/json").text == "[1, 2]" and http.get(u + "/latin").text == "é" and http.get(u + "/latin").headers["X-T"] == "hi"
    h = http.head(u + "/json")
    assert h.status == 200 and h.content == [] and h.headers["Content-Length"] == "6"
    n = http.get(u + "/nope")
    assert n.status == 404 and not n.ok and fails(lambda: n.raise_for_status()) == f"HTTPError: 404 Client Error: Not Found for url: {u}/nope"
    assert http.post(u + "/json").status == 405 and http.post(u + "/json").headers["Allow"] == "GET, HEAD" and http.get(u + "/broken").status == 500
    assert http.post(u + "/dump/1", data="x" * 2000).status == 413
    app.close()
    t.join()
    assert fails(lambda: print(http.get(u, timeout=5))).startswith("ConnectionRefusedError: [Errno ")

test "redirects and sessions":
    app = make_app("yo")
    t = spawn run(app)
    u = app.url
    with http.Session() as s:
        r = s.get(u + "/r/2")
        assert r.text == "<b>yo</b>" and r.url == u + "/" and [x.url for x in r.history] == [u + "/r/2", u + "/r/1?x=1", u + "/r/0?x=1"]
        assert s.get(u + "/r/2", allow_redirects=False).status == 302 and s.head(u + "/r/2").status == 302
        assert s.post(u + "/r303", data="b").text == "GET /dump/x {} {'id': 'x'}   []" and s.post(u + "/r307", data="b").text.endswith("[b]")
        assert fails(lambda: print(s.get(u + "/loop"))) == "HTTPError: exceeded 20 redirects"
        s.headers["X-A"] = "always"
        for i in range(200): assert s.get(f"{u}/dump/{i}").text == f"GET /dump/{i} {{}} {{'id': '{i}'}}  always []"
    app.close()
    t.join()

def fetch(s: http.Session, u: str, k: int) -> int: return sum(1 for i in range(50) if s.get(f"{u}/dump/{k}-{i}").text == f"GET /dump/{k}-{i} {{}} {{'id': '{k}-{i}'}}  tok []")
test "a session with an open connection in several threads":
    app = make_app("s")
    t = spawn run(app)
    with http.Session() as s:
        s.headers["X-A"] = "tok"
        assert s.get(app.url + "/json").text == "[1, 2]"
        tasks = [spawn fetch(s, app.url, k) for k in range(4)]
        assert [x.join() for x in tasks] == [50] * 4
        assert s.get(app.url + "/json").text == "[1, 2]"
    app.close()
    t.join()

# A server that answers every connection with fixed bytes.
def canned(l: net.Listener, answers: list[str], hang: float):
    for a in answers:
        with l.accept() as c:
            while c.readline() not in ["\r\n", ""]: pass
            c.send_text(a)
            cys_sleep(hang)
def answer_of(a: str, n: int = 1, timeout: float = 20, hang: float = 0) -> (net.Listener, Task[None], str):
    l = net.listen()
    return (l, spawn canned(l, [a] * n, hang), f"http://127.0.0.1:{l.port}/x")

test "answers of other servers":
    for a, want in [("HTTP/1.1 200 OK\r\nTransfer-Encoding: chunked\r\n\r\n5;ext=1\r\nhello\r\nA\r\n 0123456 8\r\n0\r\nTrailer: x\r\n\r\n", "hello 0123456 8"),
                    ("HTTP/1.0 200 OK\n\nuntil the end", "until the end"), ("HTTP/1.1 100 Continue\r\n\r\nHTTP/1.1 200\r\ncontent-length: 2\r\n\r\nabc", "ab"),
                    ("HTTP/1.1 200 OK\r\nContent-Length: 0\r\n\r\n", "")]:
        l, t, u = answer_of(a)
        assert http.get(u).text == want, a
        t.join()
        l.close()
    for a, want in [("HTTP/1.1 200 OK\r\nContent-Length: 10\r\n\r\nabc", "ConnectionClosed"), ("nonsense\r\n\r\n", "HTTPError: malformed answer"), ("", "ConnectionClosed: the server closed"),
                    ("HTTP/1.1 200 OK\r\nContent-Length: -1\r\n\r\n", "HTTPError: malformed answer"), ("HTTP/1.1 200 OK\r\nTransfer-Encoding: chunked\r\n\r\nxyz\r\n", "HTTPError: malformed answer")]:
        l, t, u = answer_of(a)
        got = fails(lambda: print(http.get(u)))
        assert got.startswith(want), got
        t.join()
        l.close()
    l, t, u = answer_of("", hang=0.6)
    assert fails(lambda: print(http.get(u, timeout=0.2))) == "TimeoutError: timed out"
    t.join()
    l.close()

def raw(port: int, text: str) -> str:
    with net.connect("127.0.0.1", port, timeout=20) as c:
        c.send_text(text)
        return c.read_all().decode()
test "requests of other clients":
    app = make_app("z")
    t = spawn run(app)
    two = raw(app.port, "GET / HTTP/1.1\r\nHost: x\r\n\r\nGET /json HTTP/1.1\r\nConnection: close\r\n\r\n")
    assert two.count("HTTP/1.1 200 OK") == 2 and two.endswith("[1, 2]")
    assert raw(app.port, "POST /dump/1 HTTP/1.0\r\nTransfer-Encoding: chunked\r\n\r\n3\r\nabc\r\n1\r\nd\r\n0\r\n\r\n").endswith("[abcd]")
    assert raw(app.port, "GET http://h/json?a=b HTTP/1.1\r\nConnection: close\r\n\r\n").endswith("[1, 2]")
    for bad in ["nonsense\r\n\r\n", "GET / HTTP/1.1\r\nno colon\r\n\r\n", "POST / HTTP/1.1\r\nContent-Length: 1x\r\n\r\n", "POST / HTTP/1.1\r\nContent-Length: 1\r\nContent-Length: 2\r\n\r\nab",
                "POST / HTTP/1.1\r\nContent-Length: 3\r\nTransfer-Encoding: chunked\r\n\r\n0\r\n\r\n", "GET / HTTP/1.1\r\nTransfer-Encoding: gzip\r\n\r\n", "GET / HTTP/1.1\r\nA : b\r\n\r\n"]:
        assert raw(app.port, bad).startswith("HTTP/1.1 400 Bad Request"), bad
    assert raw(app.port, "POST /form HTTP/1.1\r\nExpect: 100-continue\r\nContent-Length: 5\r\nConnection: close\r\n\r\nb+c=k").startswith("HTTP/1.1 100 Continue\r\n\r\nHTTP/1.1 200 OK")
    app.close()
    t.join()

# Answers in parts. The generator waits for `go` before its second part: the client can only see the first one before that when it left at once.
def parts_app(go: Channel[int], seen: Channel[str]) -> http.Server:
    app = http.Server(max_body=1000)
    @app.get("/parts")
    def parts(req):
        yield "first é\n"
        go.recv()
        yield "second\r\nthird"
        yield ""
    @app.get("/bytes")
    def raw_parts(req): return http.stream([b"ab", b"", b"\x00c"], "application/x", 201, {"X-P": "1"})
    @app.get("/writer")
    def writer(req):
        def go_on(out: http.Writer):
            for i in range(3): out.write(f"{i},")
            out.write(b"end")
        return http.stream(go_on)
    @app.get("/early")
    def early(req):
        if req.query.get("x", "") == "": raise ValueError("no x")
        yield "never"
    @app.get("/late")
    def late(req):
        yield "one"
        raise ValueError("late")
    @app.get("/endless")
    def endless(req: http.Request):
        n = 0
        while not req.is_disconnected():
            yield f"{n}\n"
            n += 1
            cys_sleep(0.001)
        seen.send("left")
    @app.get("/work")
    def work(req: http.Request):
        # an ordinary handler that takes long
        for i in range(20000):
            if req.is_disconnected():
                seen.send("gave up")
                return "nobody reads this"
            cys_sleep(0.001)
        return "done"
    app.get("/text", lambda req: "plain")
    app.get("/dict", lambda req: {"a": [1, 2]})
    app.get("/binary", lambda req: b"\x01\x02")
    app.post("/in", lambda req: str(len(req.body)))
    return app

test "answers in parts":
    go = Channel[int](4)
    seen = Channel[str](4)
    app = parts_app(go, seen)
    t = spawn run(app)
    u = app.url
    with http.get(u + "/parts", timeout=20, stream=True) as r:
        assert r.status == 200 and r.headers["Transfer-Encoding"] == "chunked" and "Content-Length" not in r.headers and r.headers["Content-Type"] == "text/plain; charset=utf-8"
        it = r.iter_content(None)
        assert next(it).decode() == "first é\n"
        go.send(1)
        assert "".join([x.decode() for x in it]) == "second\r\nthird"
    go.send(1)
    assert http.get(u + "/parts").text == "first é\nsecond\r\nthird"
    go.send(1)
    assert [x.decode() for x in http.get(u + "/parts", stream=True).iter_lines()] == ["first é", "second", "third"]
    go.send(1)
    assert list(http.get(u + "/parts", stream=True).iter_lines(decode_unicode=True)) == ["first é", "second", "third"]
    r = http.get(u + "/bytes")
    assert r.status == 201 and r.content == b"ab\x00c" and r.headers["X-P"] == "1" and r.headers["Content-Type"] == "application/x"
    with http.Session() as s:                   # the connection stays usable after an answer in parts
        for i in range(20): assert s.get(u + "/writer").text == "0,1,2,end" and s.get(u + "/text").text == "plain"
    assert http.head(u + "/endless").status == 200 and http.head(u + "/endless").headers["Transfer-Encoding"] == "chunked"
    assert raw(app.port, "GET /writer HTTP/1.1\r\nConnection: close\r\n\r\n").endswith("\r\n\r\n2\r\n0,\r\n2\r\n1,\r\n2\r\n2,\r\n3\r\nend\r\n0\r\n\r\n")
    old = raw(app.port, "GET /writer HTTP/1.0\r\nConnection: keep-alive\r\n\r\n")
    assert old.endswith("\r\n\r\n0,1,2,end") and "chunked" not in old and "Connection: close" in old
    assert http.get(u + "/early").status == 500 and http.get(u + "/early?x=1").text == "never"
    assert fails(lambda: print(http.get(u + "/late").text)).startswith("HTTPError: malformed answer")
    assert http.get(u + "/dict").json()["a"][1] == 2 and http.get(u + "/binary").content == [1, 2]
    # clients that leave
    r = http.get(u + "/endless", stream=True)
    assert next(r.iter_lines()) == b"0"
    r.close()
    assert seen.recv() == "left"
    c = net.connect("127.0.0.1", app.port, timeout=20)
    c.send_text("GET /work HTTP/1.1\r\nHost: x\r\n\r\n")
    assert not c.poll(0.05)
    c.close()
    assert seen.recv() == "gave up"
    app.close()
    t.join()

test "a body with a known length in pieces":
    l, t, u = answer_of("HTTP/1.1 200 OK\r\nContent-Length: 10\r\n\r\nabcdefghij", 4)
    assert [len(x) for x in http.get(u, stream=True).iter_content(4)] == [4, 4, 2]
    assert http.get(u, stream=True).text == "abcdefghij"
    assert [x.decode() for x in http.get(u).iter_content(6)] == ["abcdef", "ghij"]
    r = http.get(u, stream=True)
    assert r.content == b"abcdefghij" and r.content == b"abcdefghij" and list(r.iter_content(20)) == [b"abcdefghij"]
    t.join()
    l.close()
    l, t, u = answer_of("HTTP/1.1 200 OK\r\nContent-Length: 10\r\n\r\nabc")
    assert fails(lambda: print(http.get(u, stream=True).text)).startswith("ConnectionClosed")
    t.join()
    l.close()

test "a body that is too large gets its answer":
    app = make_app("big")
    t = spawn run(app)
    # the client is still sending while the server answers
    assert [http.post(app.url + "/form", data="x" * 20_000_000).status for _ in range(3)] == [413] * 3
    app.close()
    t.join()

test "own answers to errors":
    app = make_app("own")
    @app.on_error
    def failure(req: http.Request, status: int, reason: str):
        if status == 404: return http.html(f"<h1>{req.path}?</h1>", 404)
        return http.json(f'{{"status": {status}, "reason": "{reason}"}}', status)
    t = spawn run(app)
    u = app.url
    assert http.get(u + "/no").text == "<h1>/no?</h1>" and http.get(u + "/no").status == 404
    r = http.post(u + "/json")
    assert r.status == 405 and r.headers["Allow"] == "GET, HEAD" and r.json()["reason"] == "POST is not allowed here"
    assert http.get(u + "/broken").json()["reason"] == "KeyError: 'oops'" and http.get(u + "/broken").status == 500
    r = http.post(u + "/form", data="x" * 5000)
    assert r.status == 413 and r.json()["status"] == 413 and r.headers["Content-Type"] == "application/json"
    assert raw(app.port, "nonsense\r\n\r\n").endswith('{"status": 400, "reason": "malformed request line"}')
    app.close()
    t.join()

test "silent clients":
    app = http.Server(timeout=0.2)
    app.get("/", lambda req: "hi")
    t = spawn run(app)
    assert raw(app.port, "") == "" and raw(app.port, "GET / HTTP/1.1\r\nHost").startswith("HTTP/1.1 408 Request Timeout")
    assert raw(app.port, "GET / HTTP/1.1\r\n\r\n").endswith("hi")           # and then nothing: the server closes
    app.close()
    t.join()

test "a client of 1996":
    app = http.Server(timeout=2)
    app.get("/", lambda req: "hi")
    app.get("/last", lambda req: http.Response(200, b"bye", "text/plain", {"Connection": "close"}))
    t = spawn run(app)
    c = net.connect("127.0.0.1", app.port, 5)
    for i in range(2):
        c.send_text("GET / HTTP/1.0\r\nConnection: Keep-Alive\r\n\r\n")
        head = c.read_until(b"\r\n\r\n").decode()
        assert "Connection: keep-alive\r\n" in head and c.read_exactly(2).decode() == "hi"
    c.close()
    assert "Connection: close" in raw(app.port, "GET / HTTP/1.0\r\n\r\n")
    said = raw(app.port, "GET /last HTTP/1.0\r\nConnection: Keep-Alive\r\n\r\n")
    assert "Connection: close" in said and "keep-alive" not in said and said.endswith("bye")
    app.close()
    t.join()

test "a visitor who is silent for a while":
    app = http.Server()
    words = [f"word {i}" for i in range(2000)]
    app.get("/", lambda req: http.text(",".join(words)))
    app.post("/", lambda req: req.text + req.headers["Content-Length"])
    t = spawn run(app)
    c = net.connect("127.0.0.1", app.port, 5)
    for pause in [0.0, 0.12, 0.0, 0.2, 0.06]:                               # after 0.05 s the client waits with the other silent ones
        c.send_text("GET / HTTP/1.1\r\nHost: x\r\n\r\n")
        head = c.read_until(b"\r\n\r\n").decode()
        n = int(head.split("Content-Length: ")[1].split("\r\n")[0])
        assert c.read_exactly(n).decode() == ",".join(words)
        time.sleep(pause)
        c.send_text("POST / HTTP/1.1\r\nContent-Length: 5\r\n\r\nhel")
        time.sleep(pause)                                                   # in the middle of a request, too
        c.send_text("lo")
        assert "Content-Length: 6" in c.read_until(b"\r\n\r\n").decode() and c.read_exactly(6).decode() == "hello5"
    c.close()
    app.close()
    t.join()

def answer(k: net.Connection) -> str:
    head = k.read_until(b"\r\n\r\n").decode()
    return k.read_exactly(int(head.split("Content-Length: ")[1].split("\r\n")[0])).decode()

test "what a handler remembers for its client":
    app = http.Server()
    seen, names = [0], {"first": 1}
    def count(req):
        seen[0] += 1
        names[f"visit {seen[0]}"] = seen[0]
        return f"{seen[0]} {len(names)}"
    app.get("/count", count)
    app.get("/look", lambda req: f"{seen[0]} {len(names)}")
    files: list[File] = []
    def lines(req):                                                         # an open file cannot go to another thread, so this client keeps its own
        if not files: files.append(open("http_lines.txt"))
        return files[0].readline().strip()
    app.get("/lines", lines)
    with open("http_lines.txt", "w") as f: f.write("one\ntwo\nthree\n")
    t = spawn run(app)
    a, b = net.connect("127.0.0.1", app.port, 5), net.connect("127.0.0.1", app.port, 5)
    for i, pause in enumerate([0.0, 0.15, 0.0, 0.15, 0.15]):                # whether the client was silent in between makes no difference
        time.sleep(pause)
        a.send_text("GET /count HTTP/1.1\r\n\r\n")
        assert answer(a) == f"{i + 1} {i + 2}"
        b.send_text("GET /look HTTP/1.1\r\n\r\n")
        assert answer(b) == "0 1"                                           # another client has another copy
    for word in ["one", "two", "three"]:
        b.send_text("GET /lines HTTP/1.1\r\n\r\n")
        assert answer(b) == word
        time.sleep(0.12)
    a.close()
    b.close()
    app.close()
    t.join()
    time.sleep(0.1)
    os.remove("http_lines.txt")

class Node:
    name: str
    n: int
    next: Node? = None
struct Point:
    x: int
    name: str
# Something of every kind that a handler can change, and the ways to do it
class State:
    zeros: list[int]
    texts: list[str]
    table: dict[str, int]
    seen: set[int]
    grid: list[list[int]]
    points: list[Point]
    ring: Node
    raw: list[u8]
    count: int = 0
    share: float = 0.5
    note: str = "a note that is too long to lie inside of the text itself"
    maybe: int? = None
    def __init__(self):
        self.zeros = [0] * 40
        self.texts = ["short", "a text that is too long to lie inside of the list", ""]
        self.table = {f"key {i}": i for i in range(300)}
        self.seen = {1, 2, 3}
        self.grid = [[0] * 5 for _ in range(5)]
        self.points = [Point(0, "p"), Point(1, "q")]
        self.ring = Node("first", 1, Node("second", 2))
        last = self.ring.next
        if last is not None: last.next = self.ring
        self.raw = [u8(0)] * 9
    def change(self, k: int):
        if k == 0: self.zeros[39] = 7                       # behind zeros, the length stays
        elif k == 1: self.zeros.append(0)
        elif k == 2: self.texts[1] = self.texts[1].upper()
        elif k == 3: self.texts[1] += "!"
        elif k == 4: self.table["key 299"] = -1
        elif k == 5: self.table["another"] = 1
        elif k == 6: self.table.pop("key 7", 0)
        elif k == 7: self.seen.add(4)
        elif k == 8: self.seen.discard(2)
        elif k == 9: self.grid[4][4] = 1
        elif k == 10: self.grid[0] = self.grid[1]
        elif k == 11: self.points[1] = Point(1, "r")
        elif k == 12:
            n = self.ring.next
            if n is not None: n.n = 3                       # reached only through another object
        elif k == 13: self.ring = Node("alone", 0)
        elif k == 14: self.raw[8] = 1
        elif k == 15: self.count += 1
        elif k == 16: self.share = -0.0
        elif k == 17: self.note = self.note[:-1] + "F"
        elif k == 18: self.maybe = 0
        elif k == 19: self.zeros.clear()
        elif k == 20: self.texts.reverse()
        elif k == 21:                                       # as before in the end
            self.zeros.append(5)
            self.zeros.pop()
            self.count += 1
            self.count -= 1
    def show(self) -> str:
        n = self.ring.next
        return f"{self.zeros} {self.texts} {self.table} {sorted(list(self.seen))} {self.grid} {self.points} {self.ring.name} {self.ring.n} {n.name if n else ''} {n.n if n else 0} {self.raw} {self.count} {self.share} {self.note} {self.maybe}"
_CHANGES = 22

test "every change stays with its client":
    x = State()
    app = http.Server()
    app.get("/show", lambda req: x.show())
    @app.get("/change/{k}")
    def change(req):
        x.change(int(req.params["k"]))
        return "changed"
    app.get("/waste", lambda req: str(len([f"{i} {req.path}" for i in range(20000)])))    # makes the garbage collector run
    t = spawn run(app)
    def ask(c: net.Connection, path: str) -> str:
        c.send_text(f"GET {path} HTTP/1.1\r\n\r\n")
        return answer(c)
    first = State().show()
    others = [net.connect("127.0.0.1", app.port, 20) for _ in range(3)]
    for k in range(_CHANGES):
        c = net.connect("127.0.0.1", app.port, 20)
        y = State()
        assert ask(c, "/show") == first
        for again in range(2):
            y.change(k)
            assert ask(c, f"/change/{k}") == "changed"
            for o in others: assert ask(o, "/show") == first, f"change {k} is seen by somebody else"
            assert ask(others[again], "/waste") == "20000"
            assert ask(c, "/show") == y.show(), f"change {k} is lost"
            assert again > 0 or (y.show() == first) == (k in (10, 21)), f"change {k} is none"
        c.close()
    for o in others:
        assert ask(o, "/show") == first
        o.close()
    app.close()
    t.join()

test "what nobody has changed is known to be the same":
    x = State()
    app = http.Server()
    app.get("/{k}", lambda req: x.show())
    def shared() -> http._Shared: return http._Shared(app._routes, app.max_body, app.timeout, app._on_error)
    first = Channel[http._Shared](1)
    first.send(shared())
    assert http._own(first, shared(), 0) is None
    for k in range(_CHANGES):
        x = State()
        assert http._own(first, shared(), 0) is None        # other objects, but nothing in them is different
        x.change(k)
        if k != 21: assert http._own(first, shared(), 0) is not None, f"change {k} is not noticed"
    x = State()
    q = http.cys_crowd_new()                                # the same for a thread of the crew, which remembers what its copy looked like
    http.cys_crowd_join(q)
    hand = http.cys_crowd_begin(q)
    for _ in range(5):
        s = http.cys_chan_look(first, hand)
        assert s is not None
        if s is not None:
            assert len(s.routes) == 1 and http._own(first, s, hand) is None
            waste = [str(i) for i in range(20000)]
            assert len(waste) == 20000 and http._own(first, s, hand) is None
            s.routes.append(s.routes[0])
            assert http._own(first, s, hand) is not None
            s.routes.pop()
            s.max_body += 1
            assert http._own(first, s, hand) is not None
            s.max_body -= 1
            assert http._own(first, s, hand) is None
    http.cys_crowd_end(q, hand)
    http.cys_crowd_leave(q)
    http.cys_crowd_close(q)
    app.close()

test "a server that changes while it runs":
    app = http.Server()
    state = {"n": 0}
    app.get("/", lambda req: str(state["n"]))
    threading.Thread(target=app.serve_forever, daemon=True).start()         # it shares `state` with this thread
    time.sleep(0.01)
    state["n"] = 60
    def visit(port: int) -> list[str]:
        c = net.connect("127.0.0.1", port, 5)
        out: list[str] = []
        for pause in [0.0, 0.15, 0.15]:                                     # a connection keeps what the server had when it came
            time.sleep(pause)
            c.send_text("GET / HTTP/1.1\r\n\r\n")
            out.append(answer(c))
        c.close()
        return out
    t = spawn visit(app.port)
    while not t.done(): time.sleep(0.01)
    assert t.join() == ["60", "60", "60"]
    app.close()
    time.sleep(0.2)

test "many silent clients":
    app = http.Server(timeout=20)
    words = [f"word {i}" for i in range(100)]
    app.get("/{n}", lambda req: http.text(req.params["n"] + words[7]))
    app.on_error(lambda req, status, reason: http.text(f"{status} {reason}", status))
    t = spawn run(app)
    c = [net.connect("127.0.0.1", app.port, 20) for _ in range(150)]
    for i, k in enumerate(c):
        if i % 3 > 0: k.send_text(f"GET /{i} HTTP/1.1\r\nHo"[:12 if i % 3 == 1 else 99])
    time.sleep(0.3)
    for i, k in enumerate(c): k.send_text(f"GET /{i} HTTP/1.1\r\nHost: x\r\n\r\n"[0 if i % 3 == 0 else 12 if i % 3 == 1 else len(f"GET /{i} HTTP/1.1\r\nHo"):])
    for i, k in enumerate(c): assert answer(k) == f"{i}word 7"
    time.sleep(0.1)
    # two requests and a half in one packet, and the rest of the third one letter at a time
    c[0].send_text("GET /a HTTP/1.1\r\n\r\nGET /b HTTP/1.1\r\nX: y\r\n\r\nGET /c HT")
    assert answer(c[0]) == "aword 7" and answer(c[0]) == "bword 7"
    for x in "TP/1.1\r\n\r\n":
        time.sleep(0.06)
        c[0].send_text(x)
    assert answer(c[0]) == "cword 7"
    # what is wrong gets its answer at once, also in the middle of a request
    c[1].send_text("GET /a HTTP/1.1\r\nno colon\r\n")
    assert answer(c[1]) == "400 malformed header line 'no colon'" and c[1].recv() == b""
    c[4].send_text("GET /a HTTP/1.1\r\nHost: x\r\n\r\nGET /b")
    time.sleep(0.1)
    c[4].shutdown()                                                         # the end in the middle of the second one
    assert answer(c[4]) == "aword 7" and answer(c[4]) == "400 malformed request line"
    c[2].close()
    time.sleep(0.1)
    app.close()
    t.join()
    assert c[3].recv() == b""                                               # those who wait are sent home

test "handlers that wait for something":
    app = http.Server()
    def slow(req):
        time.sleep(0.3)
        return f"slow {req.params['n']}"
    app.get("/slow/{n}", slow)
    app.get("/quick", lambda req: "quick")
    port = app.port
    app.get("/ask", lambda req: "it said " + http.get(f"http://127.0.0.1:{port}/quick", timeout=10).text)     # the server asks itself
    t = spawn run(app)
    c = [net.connect("127.0.0.1", app.port, 20) for _ in range(120)]        # more than any computer has processors to spare
    start = time.perf_counter()
    for i, k in enumerate(c): k.send_text(f"GET /{f'slow/{i}' if i % 4 else 'ask'} HTTP/1.1\r\n\r\n")
    for i, k in enumerate(c): assert answer(k) == (f"slow {i}" if i % 4 else "it said quick")
    assert time.perf_counter() - start < 15                                 # one after the other they would take 27 seconds on one thread
    for k in c: k.send_text("GET /quick HTTP/1.1\r\n\r\n")
    for k in c: assert answer(k) == "quick"
    app.close()
    t.join()

test "handlers that calculate for long":
    app = http.Server()
    def busy(req):
        end = time.perf_counter() + 3
        n = 0
        while time.perf_counter() < end: n += 1
        return "done" if n > 0 else ""
    app.get("/busy", busy)
    app.get("/quick", lambda req: "quick")
    def nap(req):
        time.sleep(0.2)
        return "awake"
    app.get("/nap", nap)
    t = spawn run(app)
    c = [net.connect("127.0.0.1", app.port, 60) for _ in range((os.cpu_count() ?? 4) + 2)]
    for k in c: k.send_text("GET /busy HTTP/1.1\r\n\r\n")                    # they take all processors, and still somebody else gets his answer
    time.sleep(0.2)
    start = time.perf_counter()
    assert http.get(app.url + "/quick", timeout=60).text == "quick" and time.perf_counter() - start < 2.5
    naps = [net.connect("127.0.0.1", app.port, 60) for _ in range(40)]
    for k in naps: k.send_text("GET /nap HTTP/1.1\r\n\r\n")                  # who only waits needs no processor
    for k in naps: assert answer(k) == "awake"
    assert time.perf_counter() - start < 2.6
    for k in c: assert answer(k) == "done"
    app.close()
    t.join()

test "what a handler leaves behind":
    app = http.Server()
    page = http.text("the same page", 200)
    app.get("/page", lambda req: page)                                      # a Response made once
    def note(req):
        open("http_note.txt", "a").write("x")                               # forgotten to close
        return "noted"
    app.get("/note", note)
    app.post("/up", lambda req: str(len(req.body)))
    t = spawn run(app)
    c = net.connect("127.0.0.1", app.port, 20)
    for i in range(3):
        c.send_text("GET /page HTTP/1.1\r\n\r\n")
        head = c.read_until(b"\r\n\r\n").decode()
        assert head.count("Date: ") == 1 and head.count("Content-Length: 13\r\n") == 1 and c.read_exactly(13).decode() == "the same page"
        c.send_text("GET /note HTTP/1.1\r\n\r\n")
        assert answer(c) == "noted"
        time.sleep(0.1)
        assert open("http_note.txt").read() == "x" * (i + 1)                # it is in the file although the server goes on
    c.send_text("POST /up HTTP/1.1\r\nContent-Length: 3000000\r\n\r\n")
    c.send([u8(65)] * 3000000)
    assert answer(c) == "3000000"
    for x in "GET /page HTTP/1.1\r\nLong: abcdefghij\r\n\r\n":              # letter by letter
        c.send_text(x)
        time.sleep(0.002)
    assert answer(c) == "the same page"
    c.close()
    app.close()
    t.join()
    time.sleep(0.1)
    os.remove("http_note.txt")

# The system tells a server once of what has come, the end of the connection included
test "what comes in one piece with the end, and pieces that fill the room of one read":
    app = http.Server(timeout=30)
    app.get("/{n}", lambda req: "<" + req.params["n"] + ">")
    t = spawn run(app)
    start = time.perf_counter()
    for i in range(60):
        c = net.connect("127.0.0.1", app.port, 20)
        if i % 3 == 0:                                                      # half a request, and gone
            c.send_text("GET /half HTTP/1.1\r\nHo")
            c.shutdown()
            c.read_all()
        elif i % 3 == 1:                                                    # a whole one, and gone
            c.send_text(f"GET /{i} HTTP/1.1\r\nHost: x\r\n\r\n")
            c.shutdown()
            assert answer(c) == f"<{i}>" and c.recv() == b""
        else:                                                               # 4096 bytes are read at a time: one request of just as many, and another one behind it
            first = f"GET /{i} HTTP/1.1\r\nX: "
            c.send_text(first + "y" * (4096 - len(first) - 4) + "\r\n\r\n" + "GET /behind HTTP/1.1\r\n\r\n")
            assert answer(c) == f"<{i}>" and answer(c) == "<behind>"
        c.close()
    assert time.perf_counter() - start < 15                                 # nobody has waited until the time was up
    app.close()
    t.join()

class Growing(Response):
    log: list[int]
    def __init__(self, log: list[int]):
        super().__init__(200, b"")
        self.log = log
    @property
    def content(self) -> list[u8]:
        self.log.append(1)
        return ("x" * len(self.log)).encode()
test "an answer that makes its body anew each time":
    app = http.Server()
    app.get("/", lambda req: Growing([1, 1]))
    t = spawn run(app)
    c = net.connect("127.0.0.1", app.port, 20)
    for _ in range(3):
        c.send_text("GET / HTTP/1.1\r\n\r\n")
        assert answer(c) == "xxx"                                           # the length is that of the body which is sent
    c.close()
    app.close()
    t.join()

# Requests are taken apart in one pass where nothing is special; every line must mean the same as when it is cut into words and compared
test "one pass over the bytes of a request":
    def words(b: list[u8]) -> str:
        try:
            method, target, version = http._request_line(http._line(b))
            if "://" in target.split("?")[0]: target = http.parse_url(target).target
            path, _, query = target.partition("?")
            return repr((method, path, query, version))
        except ValueError as e: return e.message
    def header(b: list[u8]) -> str:
        h = http.Headers()
        try:
            name, colon, value = http._line(b).partition(":")
            if not colon: return "no colon"
            h.add(name, value.strip(" \t"))
            return repr(h)
        except ValueError as e: return e.message
    n = 0
    lines = [b"", b" ", b"GET", b"/", b"/a?b=c", b"HTTP/1.1", b"HTTP/2", b"http://h/x", b":", b"\r", b"\r\n", b"\x00", b"\xc3\xa9", b"\xff", b"a-word-too-long-for-a-short-text"]
    for a in lines:
        for b in lines:
            for c in lines:
                for x in [a + b + c, a + b" " + b + b" " + c, b"GET /" + a + b + b" HTTP/1.1" + c]:
                    m, p, q, v = http._plain_request(x, 0, len(x))
                    if m:
                        assert repr((m, p, q, v)) == words(x), f"{x}"
                        n += 1
                for x in [a + b + c, a + b":" + b + c, b"Host" + a + b":" + b + c]:
                    h = http.Headers()
                    if http._plain_header(x, 0, len(x), h):
                        assert repr(h) == header(x), f"{x}"
                        n += 1
                    else: assert len(h) == 0
    assert n > 1000

# ---------------------------------------------------------------- attacks
# What another server in front of this one could understand differently must not become a second request (request smuggling), nor what a visitor sends a line of an answer
test "requests that are not quite right":
    app = http.Server(timeout=5)
    app.post("/echo", lambda req: f"[{len(req.body)}]")
    app.get("/hidden", lambda req: "hidden")
    app.get("/reason", lambda req: Response(200, b"x", "text/plain", reason=req.query["x"]))
    app.get("/header", lambda req: Response(200, b"x", "text/plain", {"X": req.query["x"]}))
    app.post("/fields", lambda req: str(len(req.form())))
    t = spawn run(app)
    hidden = "GET /hidden HTTP/1.1\r\nHost: x\r\n\r\n"
    chunks = f"{len(hidden):x}\r\n{hidden}\r\n0\r\n\r\n"
    n = len(hidden)
    for head, body in [(f"Content-Length\t: {n}", hidden), (f"Content-Length : {n}", hidden), (f"Content-Length: +{n}", hidden), ("Content-Length: ٤٠", hidden), (f"Content-Length: 0\r\nContent-Length: {n}", hidden),
                       (f"Content-Length: 0, {n}", hidden), (f"Content-Length(): {n}", hidden), (f"X: a\r\n Content-Length: {n}", hidden), ("Transfer-Encoding: identity\r\nContent-Length: 0", hidden),
                       ("Transfer-Encoding\t: chunked", chunks), ("Transfer-Encoding: identity\r\nTransfer-Encoding: chunked", chunks), ("Transfer-Encoding: chunked\r\nTransfer-Encoding: chunked", chunks),
                       ("Transfer-Encoding: chunked, identity", chunks), ("Transfer-Encoding: xchunked", chunks), ("Transfer-Encoding: chunked\r\nContent-Length: 4", chunks), ("Host: a\r\nHost: b\r\nContent-Length: 0", ""),
                       ("Transfer-Encoding: chunked", "5\nhello\n0\n\n"), ("Transfer-Encoding: chunked", "5;a\nb\r\nhello\r\n0\r\n\r\n"), ("Transfer-Encoding: chunked", "0x5\r\nhello\r\n0\r\n\r\n"),
                       ("Transfer-Encoding: chunked", "3\r\nhello\r\n0\r\n\r\n"), ("Transfer-Encoding: chunked", "5\r\nhello\r\n0\r\nX: y\n\r\n"), ("Transfer-Encoding: chunked", "0\r\n" + "T: x\r\n" * 20000 + "\r\n")]:
        said = raw(app.port, f"POST /echo HTTP/1.1\r\n{head}\r\n\r\n{body}")
        assert said.startswith("HTTP/1.1 400 ") and said.count("HTTP/1.1 ") == 1, f"{head!r}: {said!r}"
    for line in ["GET /hid\0den HTTP/1.1", "GET /hid\rden HTTP/1.1", "GET /hid\tden HTTP/1.1", "GET /hid\x1bden HTTP/1.1", "G\x01T /hidden HTTP/1.1", "G(T /hidden HTTP/1.1", "GET /hidden HTTP/1.x", "GET /hidden HTTP/1.10", "GET /hid%00den HTTP/1.1"]:
        assert raw(app.port, line + "\r\n\r\n").startswith("HTTP/1.1 400 "), f"{line!r}"
    said = raw(app.port, "POST /echo HTTP/1.0\r\nConnection: keep-alive\r\nTransfer-Encoding: chunked\r\n\r\n1\r\nx\r\n0\r\n\r\n" + hidden)
    assert "[1]" in said and "hidden" not in said
    said = raw(app.port, f"POST /echo HTTP/1.1\r\nConnection: x, close\r\nContent-Length: 1\r\n\r\nx{hidden}")
    assert "[1]" in said and "hidden" not in said
    said = raw(app.port, "GET /reason?x=a%0D%0ASet-Cookie:%20b=1 HTTP/1.1\r\nConnection: close\r\n\r\n")
    assert said.startswith("HTTP/1.1 200 OK\r\n") and "Set-Cookie" not in said
    said = raw(app.port, "GET /header?x=a%0D%0ASet-Cookie:%20b=1 HTTP/1.1\r\nConnection: close\r\n\r\n")
    assert said.startswith("HTTP/1.1 500 ") and "Set-Cookie" not in said
    assert http.post(app.url + "/fields", data="&".join([f"{i}=" for i in range(9999)])).text == "9999" and http.post(app.url + "/fields", data="a&" * 10000).status == 413
    app.close()
    t.join()

# Nobody who sends or reads slowly keeps a thread, and a letter now and then does not buy time
test "slow clients":
    app = http.Server(timeout=60, max_body=9_000_000)
    big = "0123456789abcdef" * 300_000                                       # 4.8 MB, more than a connection holds
    app.get("/big", lambda req: big)
    app.get("/quick", lambda req: "quick")
    app.post("/sum", lambda req: f"{len(req.body)} {sum([int(b) for b in req.body])}")
    t = spawn run(app)
    def quick():
        start = time.perf_counter()
        assert http.get(app.url + "/quick", timeout=20).text == "quick" and time.perf_counter() - start < 5
    body = "".join([chr(65 + i % 26) for i in range(30000)])
    want = f"30000 {sum([int(b) for b in body.encode()])}"
    senders = [net.connect("127.0.0.1", app.port, 20) for _ in range(60)]
    chunked = f"POST /sum HTTP/1.1\r\nTransfer-Encoding: chunked\r\n\r\n2710\r\n{body[:10000]}\r\n4e20;x=y\r\n{body[10000:]}\r\n0\r\nT: x\r\n\r\nGET /quick HTTP/1.1\r\n\r\n"
    whole = f"POST /sum HTTP/1.1\r\nContent-Length: 30000\r\n\r\n{body}GET /quick HTTP/1.1\r\n\r\n"
    readers = [net.connect("127.0.0.1", app.port, 20) for _ in range(40)]
    for i, c in enumerate(readers): c.send_text("GET /big HTTP/1.1\r\n\r\n" + ("GET /quick HTTP/1.1\r\n\r\n" if i % 2 == 0 else ""))
    cuts = [0, 1, 30, 52, 60, 63, 66, 67, 68, 10069, 10072, 10079, 10082, 29000, len(whole)]
    for a, b in zip(cuts, cuts[1:]):                                        # in pieces that end at every kind of place
        for i, c in enumerate(senders): c.send_text((chunked if i % 2 == 0 else whole)[a:b if b < len(whole) else 1 << 20])
        time.sleep(0.03)
        quick()
    for i, c in enumerate(readers):                                         # the next request comes while the answer to the first one is still on its way
        if i % 2 == 1: c.send_text("GET /quick HTTP/1.1\r\n\r\n")
    for c in senders: assert answer(c) == want and answer(c) == "quick"      # what came behind the body is the next request
    for c in readers: assert answer(c) == big and answer(c) == "quick"
    late = net.connect("127.0.0.1", app.port, 20)                           # the connection ends when all has been read, not before
    late.send_text("GET /big HTTP/1.1\r\nConnection: close\r\n\r\n")
    time.sleep(0.5)
    assert answer(late) == big and late.recv() == b""
    for c in senders + readers + [late]: c.close()
    app.close()
    t.join()
    app = http.Server(timeout=2)
    app.get("/quick", lambda req: "quick")
    app.post("/sum", lambda req: "whole")
    t = spawn run(app)
    letters = net.connect("127.0.0.1", app.port, 20)
    start = time.perf_counter()
    letters.send_text("GET /quick HTTP/1.1\r\nX: ")
    try:
        while not letters.poll(0.3): letters.send_text("y")
        assert answer(letters).startswith("408 ")
    except OSError: pass
    assert 1.5 < time.perf_counter() - start < 15
    letters.close()
    half = net.connect("127.0.0.1", app.port, 20)                           # half a body, and then nothing
    half.send_text("POST /sum HTTP/1.1\r\nContent-Length: 100\r\n\r\nabc")
    start = time.perf_counter()
    assert half.read_until(b"\r\n").decode().startswith("HTTP/1.1 408 ") and time.perf_counter() - start < 15
    half.close()
    app.close()
    t.join()

test "close() while clients wait for their turn":
    app = http.Server()
    def slow(req):
        time.sleep(0.2)
        return f"slow {req.params['n']}"
    app.get("/{n}", slow)
    t = spawn run(app)
    c = [net.connect("127.0.0.1", app.port, 20) for _ in range(80)]
    silent = net.connect("127.0.0.1", app.port, 20)
    time.sleep(0.2)
    for i, k in enumerate(c): k.send_text(f"GET /{i} HTTP/1.1\r\n\r\n")
    time.sleep(0.1)
    app.close()
    for i, k in enumerate(c): assert answer(k) == f"slow {i}"               # whoever has asked gets his answer
    assert silent.recv() == b""
    t.join()

test "the date of an answer is that of its second":
    app = http.Server()
    app.get("/", lambda req: "x")
    t = spawn run(app)
    seen: list[str] = []
    for i in range(2):
        before = datetime.datetime.utcnow().replace(microsecond=0) - datetime.timedelta(seconds=1)
        d = http.get(f"http://127.0.0.1:{app.port}/").headers["Date"]
        at = datetime.datetime.strptime(d, "%a, %d %b %Y %H:%M:%S GMT")
        assert before <= at <= datetime.datetime.utcnow()
        assert at.strftime("%a, %d %b %Y %H:%M:%S GMT") == d
        seen.append(d)
        time.sleep(1.1)
    assert seen[0] != seen[1]                                               # the next second has its own
    app.close()
    t.join()

test "routes and their parameters":
    app = http.Server()
    app.get("/a/{x}/b", lambda req: f"x={req.params['x']} {len(req.params)}")
    app.post("/a/{x}/b", lambda req: f"posted {req.params['x']} {len(req.body)} {req.body.decode()}")
    app.get("/f/{rest...}", lambda req: req.params["rest"])
    app.get("/a/{x}/{y}", lambda req: f"{req.params['x']},{req.params['y']} {len(req.params)}")
    app.get("/q", lambda req: f"{len(req.query)} {req.query} {len(req.body)} {len(req.params)} {req.headers.get('X-Given', 'none')}")
    t = spawn run(app)
    u = f"http://127.0.0.1:{app.port}"
    s = http.Session()
    for again in range(2):                                              # the same connection: nothing is left of the request before
        assert s.get(u + "/a/1/b").text == "x=1 1"
        assert s.get(u + "/a/1/c").text == "1,c 2"
        assert s.post(u + "/a/2/b", data="hello").text == "posted 2 5 hello"
        assert s.get(u + "/q").text == "0 {} 0 0 none"
        assert s.get(u + "/q?a=1&b=2", headers={"X-Given": "yes"}).text == "2 {'a': '1', 'b': '2'} 0 0 yes"
        assert s.get(u + "/f/p/q/r").text == "p/q/r"
        assert s.get(u + "/a//b").status == 404
        r = s.put(u + "/a/2/b")
        assert r.status == 405 and r.headers["Allow"] == "GET, HEAD, POST"
    s.close()
    app.close()
    t.join()

test "clients come and go while others stay":
    app = http.Server(timeout=0.5)
    app.get("/", lambda req: "hi")
    t = spawn run(app)
    stays = net.connect("127.0.0.1", app.port, 20)
    for i in range(300):
        c = net.connect("127.0.0.1", app.port, 20)
        c.send_text("GET / HTTP/1.1\r\n\r\n"[:26 if i % 3 else 9])
        if i % 3: assert answer(c) == "hi"
        if i % 2: c.close()                                                 # the others are forgotten: the server has to find out by itself
        if i % 50 == 0:
            stays.send_text("GET / HTTP/1.1\r\n\r\n")
            assert answer(stays) == "hi"
    time.sleep(0.8)
    assert stays.recv() == b""                                              # his time was up
    assert http.get(app.url + "/").text == "hi"
    app.close()
    t.join()

test "urls and headers":
    assert fails(lambda: print(http.get("ftp://localhost/"))) == "ValueError: cannot open 'ftp://localhost/': only http and https URLs are supported"
    assert str(http.parse_url("https://a.b/c?d")) == "https://a.b/c?d" and http.parse_url("https://a.b").port == 443 and str(http.parse_url("https://a.b:80/")) == "https://a.b:80/"
    assert fails(lambda: print(http.get("localhost"))).startswith("ValueError: invalid URL") and fails(lambda: print(http.get("ftp://x"))).startswith("ValueError")
    assert fails(lambda: print(http.get("http://a:99999/"))).startswith("ValueError") and fails(lambda: print(http.get("http:///x"))).startswith("ValueError")
    assert fails(lambda: print(http.request("GET /x", "http://localhost"))) == "ValueError: invalid method 'GET /x'"
    p = http.parse_url("http://[::1]:81?q=a b#frag")
    assert (p.host, p.port, p.target) == ("::1", 81, "/?q=a%20b") and str(p) == "http://[::1]:81/?q=a%20b" and str(http.parse_url("HTTP://h")) == "http://h/"
    assert http.quote("a b/é&") == "a%20b/%C3%A9%26" and http.unquote("a%20b%2f%C3%A9%zz%4") == "a b/é%zz%4" and http.unquote("%e9") == "é"
    assert http.urlencode({"a b": "1&2", "c": "é"}) == "a+b=1%262&c=%C3%A9" and http.parse_query("a+b=1%262&c=%C3%A9&d&=x&&") == {"a b": "1&2", "c": "é", "d": "", "": "x"}
    h = http.Headers()
    h.add("Set-Cookie", "a")
    h.add("set-cookie", "b")
    h["X"] = "1"
    h["x"] = "2"
    assert h.get_all("SET-COOKIE") == ["a", "b"] and h["X"] == "2" and len(h) == 3 and "x" in h and h.get("no", "d") == "d" and list(h) == ["Set-Cookie", "set-cookie", "x"]
    assert fails(lambda: h.add("a", "b\r\nc: d")).startswith("ValueError") and fails(lambda: print(h["no"])).startswith("KeyError")

test "long texts of the handlers are shared by the threads":
    # nobody can change a text, so the threads read the one that the server began with; what they make of it is their own
    big = "".join([f"line {i} of a long text\n" for i in range(20000)])
    parts = {"big": big, "end": big[-30:], "other": "x" * 5000}
    by_text = {big: "found", "small": "no"}
    app = http.Server(timeout=20)
    app.get("/big", lambda req: big)
    app.get("/part/{a}/{b}", lambda req: parts["big"][int(req.params["a"]):int(req.params["b"])])
    app.get("/longer", lambda req: parts["big"] + req.query["x"])
    app.get("/upper", lambda req: parts["other"].upper() + str(len(parts["big"].split("\n"))))
    app.get("/find", lambda req: by_text[parts["big"]] + str(parts["big"] == big) + str(hash(big) == hash(parts["big"])))
    @app.get("/thread")
    def thread(req):                                                        # another thread gets its own
        t = spawn count(parts["big"], parts["end"])
        return t.join()
    calls: list[str] = []
    @app.get("/keep")
    def keep(req):                                                          # data that is changed goes from thread to thread with the client
        calls.append(parts["big"][10 * len(calls):10 * len(calls) + 10])
        return "|".join(calls)
    task = spawn run(app)
    def visitor(url: str, big: str, k: int) -> bool:
        with http.Session() as s:
            for i in range(30):
                a = 37 * (k + i)
                assert s.get(url + f"/part/{a}/{a + 5000}", timeout=20).text == big[a:a + 5000]
                assert s.get(url + "/longer?x=end", timeout=20).text == big + "end"
                assert s.get(url + "/find", timeout=20).text == "foundTrueTrue"
                assert s.get(url + "/thread", timeout=20).text == f"20001 {big[-30:]}"
            assert s.get(url + "/upper", timeout=20).text == "X" * 5000 + "20001" and s.get(url + "/big", timeout=20).text == big
        return True
    tasks = [spawn visitor(app.url, big, k) for k in range(6)]
    assert all([t.join() for t in tasks])
    app.close()
    task.join()
def count(big: str, end: str) -> str: return f"{len(big.split(chr(10)))} {end}"

test "handlers that wait do not take all the memory":
    app = http.Server(timeout=30)
    @app.get("/wait")
    def wait(req):
        time.sleep(0.5)
        return "waited"
    task = spawn run(app)
    cs = [net.connect("127.0.0.1", app.port, 30) for _ in range(300)]
    for c in cs: c.send_text("GET /wait HTTP/1.1\r\nConnection: close\r\n\r\n")
    for c in cs: assert c.read_all().decode().endswith("waited")
    for c in cs: c.close()
    app.close()
    task.join()
