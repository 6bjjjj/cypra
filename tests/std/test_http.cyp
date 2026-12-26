import http
from http import net, Request, Response

extern def cys_sleep(seconds: float)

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
    assert http.post(u + "/json").status == 405 and http.post(u + "/json").headers["Allow"] == "GET" and http.get(u + "/broken").status == 500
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
    assert r.status == 405 and r.headers["Allow"] == "GET" and r.json()["reason"] == "POST is not allowed here"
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
