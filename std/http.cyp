# HTTP/1.1: a client in the style of `requests` and a small server.
#
#     r = http.get("http://localhost:8000/items", params={"q": "tea & milk"}, timeout=5)
#     print(r.status, r.headers["Content-Type"], r.text)
#
#     app = http.Server(port=8000)
#     app.get("/", lambda req: http.html("<h1>Hello</h1>"))
#     @app.get("/users/{id}")
#     def user(req): return f"user {req.params['id']}"
#     @app.get("/count")
#     def count(req):                             # a generator: every part leaves at once
#         for i in range(5):
#             yield f"{i}\n"
#             time.sleep(1)
#     app.serve_forever()
#
# https works for clients with the TLS of the operating system (see net.connect_tls); servers speak only http. Bodies are bytes (`content`) or text (`text`); for JSON use the module json:
# http.post(url, json=json.dumps(x)) and json.loads(r.text).
# The server runs every connection on a thread of its own with a copy of the routes and of what the handlers captured: handlers
# cannot share mutable data. Send it through a Channel to a thread that owns it. The number of connections is not limited, so put
# a proxy in front of a server on the internet.

import net
import json as _json
import datetime as _dt

extern def cys_time_mono() -> float

class RequestException(OSError):
    _response: Response? = None
    # The answer that raise_for_status() complained about
    @property
    def response(self) -> Response: return self._response!
class HTTPError(RequestException):
    status: int = 0
    url: str = ""

# ---------------------------------------------------------------- headers

# Names are compared without regard to case. A name may occur several times (Set-Cookie).
class Headers:
    _items: list[(str, str)] = []
    # The first value, or KeyError.
    def __getitem__(self, name: str) -> str:
        k = name.lower()
        for n, v in self._items:
            if n.lower() == k: return v
        raise KeyError(name)
    def get(self, name: str, default: str = "") -> str:
        k = name.lower()
        for n, v in self._items:
            if n.lower() == k: return v
        return default
    def get_all(self, name: str) -> list[str]: return [v for n, v in self._items if n.lower() == name.lower()]
    # Replaces all values with that name.
    def update(self, d: dict[str, str]):
        for k, v in d.items(): self[k] = v
    def __setitem__(self, name: str, value: str):
        del self[name]
        self.add(name, value)
    def __delitem__(self, name: str):
        k = name.lower()
        self._items = [x for x in self._items if x[0].lower() != k]
    def add(self, name: str, value: str):
        if any(c < " " and c != "\t" for c in name + value) or not name or any(c == " " or c == ":" for c in name): raise ValueError(f"invalid header {name!r}: {value!r}")
        self._items.append((name, value))
    def __contains__(self, name: str) -> bool: return any(n.lower() == name.lower() for n, _ in self._items)
    def __iter__(self) -> Iterator[str]:
        for n, _ in self._items: yield n
    def __len__(self) -> int: return len(self._items)
    def items(self) -> list[(str, str)]: return self._items[:]
    def __repr__(self) -> str: return f"Headers({self._items})"

def _headers(d: dict[str, str]) -> Headers:
    h = Headers()
    for k, v in d.items(): h.add(k, v)
    return h

# ---------------------------------------------------------------- URLs

_SAFE = "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-._~"

# %XX for everything but letters, digits, "-._~" and the characters in `safe`.
def quote(s: str, safe: str = "/") -> str:
    out: list[str] = []
    for c in s:
        if c in _SAFE or c in safe: out.append(c)
        else: out.extend([f"%{b:02X}" for b in c.encode()])
    return "".join(out)
def unquote(s: str) -> str:
    if "%" not in s: return s
    b = s.encode()
    out: list[u8] = []
    i = 0
    while i < len(b):
        hi, lo = _digit(b[i + 1]) if i + 2 < len(b) and b[i] == 37 else -1, _digit(b[i + 2]) if i + 2 < len(b) else -1
        if hi >= 0 and lo >= 0:
            out.append(u8(hi * 16 + lo))
            i += 3
        else:
            out.append(b[i])
            i += 1
    try: return out.decode()
    except ValueError: return "".join([chr(int(x)) for x in out])         # not UTF-8: read it as Latin-1
def _digit(b: u8) -> int: return int(b) - 48 if 48 <= b <= 57 else int(b | 32) - 87 if 97 <= (b | 32) <= 102 else -1
# {"a": "1", "b": "x y"} to a=1&b=x+y and back; of repeated names the last one counts.
def urlencode(d: dict[str, str]) -> str: return "&".join([f"{quote(k, '')}={quote(v, '')}".replace("%20", "+") for k, v in d.items()])
def parse_query(s: str) -> dict[str, str]:
    out: dict[str, str] = {}
    for part in s.split("&"):
        k, _, v = part.partition("=")
        if part: out[unquote(k.replace("+", " "))] = unquote(v.replace("+", " "))
    return out

struct Url:
    host: str
    port: int
    target: str                 # path and query, starting with "/"
    tls: bool = False           # https
    def __str__(self) -> str: return f"http{'s' if self.tls else ''}://{self.netloc()}{self.target}"
    def netloc(self) -> str: return (f"[{self.host}]" if ":" in self.host else self.host) + (f":{self.port}" if self.port != (443 if self.tls else 80) else "")

def parse_url(url: str) -> Url:
    scheme, sep, rest = url.strip().partition("://")
    if not sep: raise ValueError(f"invalid URL {url!r}: no scheme supplied, perhaps you meant http://{url}?")
    if scheme.lower() not in ["http", "https"]: raise ValueError(f"cannot open {url!r}: only http and https URLs are supported")
    tls = scheme.lower() == "https"
    rest = rest.split("#")[0]
    end = min([i for i in [rest.find("/"), rest.find("?"), len(rest)] if i >= 0])
    auth = rest[:end]
    target = rest[end:]
    if "@" in auth: raise ValueError("user names and passwords in URLs are not supported, send an Authorization header")
    port = 443 if tls else 80
    colon = auth.rfind(":")
    if colon > auth.rfind("]"):
        digits = auth[colon + 1:]
        if digits and (not digits.isdigit() or len(digits) > 5 or int(digits) > 65535): raise ValueError(f"invalid port in URL {url!r}")
        if digits: port = int(digits)
        auth = auth[:colon]
    host = auth.strip("[]")
    if not host or any(c <= " " for c in host): raise ValueError(f"invalid URL {url!r}: no host given")
    if not target.startswith("/"): target = "/" + target
    # Characters that must not appear in a request line are encoded; what is encoded already stays.
    return Url(host, port, quote(target, "%/?#[]@!$&'()*+,;=:"), tls)

# The URL that a link on page `base` leads to.
def _join(base: Url, link: str) -> str:
    if "://" in link.split("?")[0]: return link
    if link.startswith("//"): return ("https:" if base.tls else "http:") + link
    path = base.target.split("?")[0]
    if link.startswith("?"): return str(Url(base.host, base.port, path + link, base.tls))
    p, mark, query = (link if link.startswith("/") else path[:path.rfind("/") + 1] + link).partition("?")
    out: list[str] = []
    for part in p.split("/")[1:]:
        if part == "..":
            if out: out.pop()
        elif part != ".": out.append(part)
    if p.endswith("/..") or p.endswith("/."): out.append("")
    return str(Url(base.host, base.port, "/" + "/".join(out) + mark + query, base.tls))

# ---------------------------------------------------------------- messages

# The answer of a server; server handlers create one with Response(...), text(), html(), json(), redirect() or stream().
class Response:
    status: int
    headers: Headers
    reason: str
    url: str = ""                   # where it came from in the end
    history: list[Response] = []    # the redirects that led there
    _content: list[u8]
    _rest: _Body? = None            # of a request with stream=True: the body, until somebody reads it
    _open: net.Connection? = None   # and the connection
    def __init__(self, status: int = 200, content: list[u8] = b"", content_type: str = "", headers: dict[str, str] = {}, reason: str = ""):
        self.status = status
        self._content = content
        self.headers = _headers(headers)
        if content_type: self.headers["Content-Type"] = content_type
        self.reason = reason if reason else reason_phrase(status)
        self.url = ""
        self.history = []
    # The body as bytes
    @property
    def content(self) -> list[u8]:
        rest = self._rest
        if rest is not None:
            self._rest = None
            while True:
                part = rest.read(1 << 62, False)
                if not part: break
                self._content.extend(part)
        return self._content
    @content.setter
    def content(self, data: list[u8]): self._content = data
    # The body piece by piece, for requests with stream=True: pieces of chunk_size bytes, or as they arrive when the server sends
    # chunks. None: always as they arrive.
    def iter_content(self, chunk_size: int? = 1) -> Iterator[list[u8]]:
        size = chunk_size ?? 65536
        if size < 1: raise ValueError("chunk_size must be positive")
        rest = self._rest
        self._rest = None
        if rest is not None:
            while True:
                part = rest.read(size, chunk_size is not None)
                if not part: break
                yield part
        else:
            for i in range(0, len(self._content), size): yield self._content[i:i + size]
    # The lines without their ends, as bytes; with decode_unicode=True as texts.
    def iter_lines(self, chunk_size: int = 512, decode_unicode=None):
        line: list[u8] = []
        cr = False                      # the last byte was \r: a \n belongs to the same line end
        for part in self.iter_content(None):
            for b in part:
                if b == 10 or b == 13:
                    if b == 13 or not cr:
                        yield _line_as(line, decode_unicode)
                        line = []
                else: line.append(b)
                cr = b == 13
        if line: yield _line_as(line, decode_unicode)
    # Ends a request with stream=True whose body is not wanted any more
    def close(self):
        c = self._open
        if c is not None: c.close()
        self._rest = None
    def __enter__(self) -> Response: return self
    def __exit__(self): self.close()
    @property
    def ok(self) -> bool: return self.status < 400
    @property
    def status_code(self) -> int: return self.status        # the name in requests
    # The body as JSON; JSONDecodeError when it is something else.
    def json(self) -> _json.Value: return _json.loads(self.text)
    # The body as text: UTF-8, or Latin-1 when the server says so or the bytes are not UTF-8.
    @property
    def text(self) -> str: return _text(self.content, self.headers)
    def raise_for_status(self):
        if self.status >= 400: raise HTTPError(f"{self.status} {'Client' if self.status < 500 else 'Server'} Error: {self.reason} for url: {self.url}", self, status=self.status, url=self.url)
    def __repr__(self) -> str: return f"<Response [{self.status}]>"

def _line_as(line: list[u8], decode=None):
    if decode is None: return line
    else: return line.decode()

# The part of a body that has not been read yet
class _Body:
    c: net.Connection
    chunked: bool
    left: int                       # bytes to the end of the body or of the current chunk; -1: until the connection ends
    fresh: bool = True              # no chunk has been read
    # Up to n bytes: with `full` exactly n of a body of known length, else what is there. Empty at the end.
    def read(self, n: int, full: bool) -> list[u8]:
        if self.chunked and self.left == 0:
            try:
                if not self.fresh and _line(self.c.read_until(b"\n", 16)): raise ValueError("malformed chunk")
                self.fresh = False
                self.left = _chunk_size(self.c)
                if self.left == 0: _skip_trailers(self.c)
            except ValueError as e: raise HTTPError(e.message)
        if self.left == 0:
            self.c.close()
            return []
        k = n if self.left < 0 else min(n, self.left)
        part = self.c.read_exactly(k) if full and not self.chunked and self.left > 0 else self.c.recv(k)
        if not part:
            self.c.close()
            if self.left > 0: raise net.ConnectionClosed(f"connection closed, {self.left} bytes are missing")
        if self.left > 0: self.left -= len(part)
        return part

def _text(b: list[u8], h: Headers) -> str:
    kind = h.get("Content-Type").lower()
    if "iso-8859-1" not in kind and "latin-1" not in kind:
        try: return b.decode()
        except ValueError: pass
    return "".join([chr(int(x)) for x in b])

def reason_phrase(status: int) -> str:
    match status:
        case 200: return "OK"
        case 201: return "Created"
        case 202: return "Accepted"
        case 204: return "No Content"
        case 206: return "Partial Content"
        case 301: return "Moved Permanently"
        case 302: return "Found"
        case 303: return "See Other"
        case 304: return "Not Modified"
        case 307: return "Temporary Redirect"
        case 308: return "Permanent Redirect"
        case 400: return "Bad Request"
        case 401: return "Unauthorized"
        case 403: return "Forbidden"
        case 404: return "Not Found"
        case 405: return "Method Not Allowed"
        case 408: return "Request Timeout"
        case 409: return "Conflict"
        case 411: return "Length Required"
        case 413: return "Content Too Large"
        case 415: return "Unsupported Media Type"
        case 422: return "Unprocessable Content"
        case 429: return "Too Many Requests"
        case 431: return "Request Header Fields Too Large"
        case 500: return "Internal Server Error"
        case 501: return "Not Implemented"
        case 502: return "Bad Gateway"
        case 503: return "Service Unavailable"
        case _: return "Unknown"

def _read_headers(c: net.Connection) -> Headers:
    h = Headers()
    size = 0
    while True:
        raw = c.read_until(b"\n", 65536)
        size += len(raw)
        if size > 65536 or len(h) > 200: raise ValueError("too many headers")
        if not raw or raw[-1] != 10: raise net.ConnectionClosed("connection closed inside the headers")
        line = _line(raw)
        if not line: return h
        name, colon, value = line.partition(":")
        if not colon: raise ValueError(f"malformed header line {line!r}")
        h.add(name, value.strip(" \t"))
# Bytes to text without the line end; header bytes that are not UTF-8 are read as Latin-1.
def _line(raw: list[u8]) -> str:
    n = len(raw)
    if n > 0 and raw[n - 1] == 10: n -= 1
    if n > 0 and raw[n - 1] == 13: n -= 1
    return _text(raw[:n], Headers())

# None when the body goes on until the connection closes.
def _body_length(h: Headers) -> int?:
    all = h.get_all("Content-Length")
    if not all: return None
    if any(x != all[0] for x in all) or not all[0].isdigit() or len(all[0]) > 18: raise ValueError(f"invalid Content-Length {all[0]!r}")
    return int(all[0])
def _chunked(h: Headers) -> bool:
    te = h.get("Transfer-Encoding").lower().strip()
    if te and te != "chunked" and te != "identity": raise ValueError(f"unsupported Transfer-Encoding {te!r}")
    return te == "chunked"
def _chunk_size(c: net.Connection) -> int:
    size = _line(c.read_until(b"\n", 4096)).split(";")[0].strip()
    if not size or len(size) > 15 or any(_digit(b) < 0 for b in size.encode()): raise ValueError(f"malformed chunk size {size!r}")
    return int(size, 16)
def _skip_trailers(c: net.Connection):
    while _line(c.read_until(b"\n", 65536)): pass
def _read_chunks(c: net.Connection, limit: int) -> list[u8]:
    out: list[u8] = []
    while True:
        n = _chunk_size(c)
        if n == 0: break
        if len(out) + n > limit: raise _TooLarge("body too large")
        out.extend(c.read_exactly(n))
        if _line(c.read_until(b"\n", 16)): raise ValueError("malformed chunk")
    _skip_trailers(c)
    return out

class _TooLarge(ValueError): pass
_NO_LIMIT = 1 << 62

# Header lines and body in one piece, so that small messages travel in one packet.
def _send(c: net.Connection, first: str, h: Headers, body: list[u8]):
    out = (first + "\r\n" + "".join([f"{k}: {v}\r\n" for k, v in h.items()]) + "\r\n").encode()
    out.extend(body)
    c.send(out)

# ---------------------------------------------------------------- client

# Sends requests over connections that stay open: faster than the functions below for many requests to the same server.
# `headers` are sent with every request. A Session may be handed to spawned functions: each copy opens its own connections.
class Session:
    headers: Headers = _headers({"User-Agent": "cypra-http/0.1", "Accept": "*/*"})
    timeout: float = 30
    max_redirects: int = 20
    verify: bool = True             # False accepts invalid certificates of https servers
    _pool: dict[str, net.Connection] = {}
    _owner: int = 0                 # id() of the session that opened the connections in _pool

    # `data` is a body as bytes or text, or a dict that is sent as a form; `json` is a JSON text. With stream=True the answer is
    # there as soon as its headers are: read the body with iter_content() or iter_lines() while the server still sends it.
    def request(self, method: str, url: str, params: dict[str, str] = {}, data=b"", json: str = "", headers: dict[str, str] = {},
                timeout: float? = None, allow_redirects: bool = True, stream: bool = False) -> Response:
        if not method.isalpha(): raise ValueError(f"invalid method {method!r}")
        u = parse_url(url)
        if params: u.target += ("&" if "?" in u.target else "?") + urlencode(params)
        h = Headers(self.headers.items())
        body: list[u8] = json.encode()
        if json: h["Content-Type"] = "application/json"
        if isinstance(data, dict):
            if data:
                body = urlencode(data).encode()
                h["Content-Type"] = "application/x-www-form-urlencoded"
        elif isinstance(data, str):
            if data:
                body = data.encode()
                h["Content-Type"] = "text/plain; charset=utf-8"
        elif data: body = data
        for k, v in headers.items(): h[k] = v
        return self._follow(method.upper(), u, h, body, timeout ?? self.timeout, allow_redirects, stream)

    def _follow(self, method: str, u: Url, h: Headers, body: list[u8], timeout: float, redirects: bool, stream: bool) -> Response:
        history: list[Response] = []
        while True:
            r = self._exchange(method, u, h, body, timeout, stream)
            r.url = str(u)
            r.history = history[:]
            if not redirects or r.status not in [301, 302, 303, 307, 308] or "Location" not in r.headers: return r
            r.close()
            if len(history) >= self.max_redirects: raise HTTPError(f"exceeded {self.max_redirects} redirects", status=r.status, url=r.url)
            history.append(r)
            to = parse_url(_join(u, r.headers["Location"]))
            if to.host != u.host or to.port != u.port or to.tls != u.tls:   # do not hand secrets to another server
                del h["Authorization"]
                del h["Cookie"]
            u = to
            if r.status == 303 or (r.status < 303 and method == "POST"):
                if method != "HEAD": method = "GET"
                body = []
                del h["Content-Type"]

    def _exchange(self, method: str, u: Url, h: Headers, body: list[u8], timeout: float, stream: bool) -> Response:
        key = f"{u.tls} {u.host} {u.port} {timeout} {self.verify}"
        self._own_pool()
        old = self._pool.get(key)
        if old is not None:
            del self._pool[key]
            # The server may have closed an idle connection: then, and only then, the request is repeated on a new one.
            try: return self._talk(old, key, method, u, h, body, stream)
            except _Stale: old.close()
        try: return self._talk(net.connect_tls(u.host, u.port, timeout, self.verify) if u.tls else net.connect(u.host, u.port, timeout), key, method, u, h, body, stream)
        except _Stale as e: raise net.ConnectionClosed(e.message)

    # Copied to another thread, a session must not use the connections of the original: answers would get mixed up.
    def _own_pool(self):
        if self._owner != id(self): self._pool.clear()
        self._owner = id(self)

    def _talk(self, c: net.Connection, key: str, method: str, u: Url, h: Headers, body: list[u8], stream: bool) -> Response:
        done = False
        try:
            out = Headers([("Host", u.netloc())] + h.items())
            if body or method in ["POST", "PUT", "PATCH"]: out["Content-Length"] = str(len(body))
            first: list[u8] = []
            try:
                _send(c, f"{method} {u.target} HTTP/1.1", out, body)
                first = c.read_until(b"\n", 65536)
            except net.TimeoutError as e: raise e
            except OSError as e: raise _Stale(e.message)
            if not first: raise _Stale("the server closed the connection without an answer")
            r = _read_response(c, first, method, stream)
            if r._rest is not None:
                done = True                     # the connection belongs to the answer
                return r
            done = r.headers.get("Connection").lower() != "close" and not _until_close(r, method) and not c.closed
            if done: self._pool[key] = c
            return r
        except ValueError as e: raise HTTPError(f"malformed answer from {u.netloc()}: {e.message}", url=str(u))
        finally:
            if not done: c.close()

    def get(self, url: str, params: dict[str, str] = {}, headers: dict[str, str] = {}, timeout: float? = None, allow_redirects: bool = True, stream: bool = False) -> Response:
        return self.request("GET", url, params, headers=headers, timeout=timeout, allow_redirects=allow_redirects, stream=stream)
    def head(self, url: str, params: dict[str, str] = {}, headers: dict[str, str] = {}, timeout: float? = None, allow_redirects: bool = False) -> Response:
        return self.request("HEAD", url, params, headers=headers, timeout=timeout, allow_redirects=allow_redirects)
    def delete(self, url: str, params: dict[str, str] = {}, headers: dict[str, str] = {}, timeout: float? = None) -> Response:
        return self.request("DELETE", url, params, headers=headers, timeout=timeout)
    def post(self, url: str, data=b"", json: str = "", params: dict[str, str] = {}, headers: dict[str, str] = {}, timeout: float? = None, stream: bool = False) -> Response:
        return self.request("POST", url, params, data, json, headers, timeout, stream=stream)
    def put(self, url: str, data=b"", json: str = "", params: dict[str, str] = {}, headers: dict[str, str] = {}, timeout: float? = None) -> Response:
        return self.request("PUT", url, params, data, json, headers, timeout)
    def patch(self, url: str, data=b"", json: str = "", params: dict[str, str] = {}, headers: dict[str, str] = {}, timeout: float? = None) -> Response:
        return self.request("PATCH", url, params, data, json, headers, timeout)
    def close(self):
        self._own_pool()
        for c in self._pool.values(): c.close()
        self._pool.clear()
    def __enter__(self) -> Session: return self
    def __exit__(self): self.close()

class _Stale(HTTPError): pass

def _no_body(status: int, method: str) -> bool: return method == "HEAD" or status == 204 or status == 304 or status < 200
def _until_close(r: Response, method: str) -> bool: return not _no_body(r.status, method) and "Content-Length" not in r.headers and "Transfer-Encoding" not in r.headers

def _read_response(c: net.Connection, first: list[u8], method: str, stream: bool) -> Response:
    while True:
        version, _, rest = _line(first).partition(" ")
        if not version.startswith("HTTP/1.") or not rest[:3].isdigit(): raise ValueError(f"status line {_line(first)[:60]!r}")
        r = Response(int(rest[:3]), reason=rest[4:].strip())
        r.headers = _read_headers(c)
        if r.status >= 200 or r.status == 101: break
        first = c.read_until(b"\n", 65536)              # 100 Continue: the real answer follows
    if not _no_body(r.status, method):
        n = _body_length(r.headers)
        chunked = _chunked(r.headers)
        if stream:
            r._rest = _Body(c, chunked, 0 if chunked else n ?? -1)
            r._open = c
        else: r.content = _read_chunks(c, _NO_LIMIT) if chunked else c.read_all() if n is None else c.read_exactly(n)
    if version == "HTTP/1.0" and "Connection" not in r.headers: r.headers["Connection"] = "close"
    return r

# One request on a connection of its own. See Session.request for the arguments.
def request(method: str, url: str, params: dict[str, str] = {}, data=b"", json: str = "", headers: dict[str, str] = {}, timeout: float = 30,
            allow_redirects: bool = True, stream: bool = False) -> Response:
    with Session() as s: return s.request(method, url, params, data, json, headers, timeout, allow_redirects, stream)
def get(url: str, params: dict[str, str] = {}, headers: dict[str, str] = {}, timeout: float = 30, allow_redirects: bool = True, stream: bool = False) -> Response:
    return request("GET", url, params, headers=headers, timeout=timeout, allow_redirects=allow_redirects, stream=stream)
def head(url: str, params: dict[str, str] = {}, headers: dict[str, str] = {}, timeout: float = 30, allow_redirects: bool = False) -> Response:
    return request("HEAD", url, params, headers=headers, timeout=timeout, allow_redirects=allow_redirects)
def delete(url: str, params: dict[str, str] = {}, headers: dict[str, str] = {}, timeout: float = 30) -> Response:
    return request("DELETE", url, params, headers=headers, timeout=timeout)
def post(url: str, data=b"", json: str = "", params: dict[str, str] = {}, headers: dict[str, str] = {}, timeout: float = 30, stream: bool = False) -> Response:
    return request("POST", url, params, data, json, headers, timeout, stream=stream)
def put(url: str, data=b"", json: str = "", params: dict[str, str] = {}, headers: dict[str, str] = {}, timeout: float = 30) -> Response:
    return request("PUT", url, params, data, json, headers, timeout)
def patch(url: str, data=b"", json: str = "", params: dict[str, str] = {}, headers: dict[str, str] = {}, timeout: float = 30) -> Response:
    return request("PATCH", url, params, data, json, headers, timeout)

# ---------------------------------------------------------------- server

def text(s: str, status: int = 200) -> Response: return Response(status, s.encode(), "text/plain; charset=utf-8")
def html(s: str, status: int = 200) -> Response: return Response(status, s.encode(), "text/html; charset=utf-8")
# From a JSON text, such as json.dumps(x).
def json(s: str, status: int = 200) -> Response: return Response(status, s.encode(), "application/json")
def redirect(url: str, status: int = 302) -> Response: return Response(status, headers={"Location": url})

# An answer that leaves in parts, each part at once (Transfer-Encoding: chunked). `parts` is a generator or another iterable of
# texts or bytes, or a function that is called with a Writer. The status and the headers leave with the first part, so that an
# error before it still gives status 500; an empty part sends them alone. An error after it cuts the answer off.
#     http.stream(rows(), "text/csv")      http.stream(lambda out: export(out))      http.stream(events(), "text/event-stream")
def stream(parts, content_type: str = "text/plain; charset=utf-8", status: int = 200, headers: dict[str, str] = {}) -> Response:
    r = _Stream(parts if callable(parts) else lambda out: _write_all(out, parts))
    r.status = status
    r.headers = _headers(headers)
    if content_type and "Content-Type" not in r.headers: r.headers["Content-Type"] = content_type
    r.reason = reason_phrase(status)
    return r
def _write_all(out: Writer, parts):
    for p in parts: out.write(p)

class _Stream(Response):
    run: fn(Writer) -> None
    def __init__(self, run: fn(Writer) -> None):
        super().__init__()
        self.run = run

# Sends the parts of an answer.
class Writer:
    _c: net.Connection
    _head: list[u8]                 # the status line and the headers, until they have been sent
    _chunked: bool
    # Sends a text or bytes. Raises net.ConnectionClosed when the client has left.
    def write(self, part):
        if isinstance(part, str): self._put(part.encode())
        else: self._put(part)
    def _put(self, data: list[u8]):
        out = self._head
        self._head = []
        if data and self._chunked:
            out.extend(f"{len(data):x}\r\n".encode())
            out.extend(data)
            out.extend(b"\r\n")
        else: out.extend(data)
        self._send(out)
    def _end(self):
        out = self._head
        if self._chunked: out.extend(b"0\r\n\r\n")
        self._send(out)
    def _send(self, out: list[u8]):
        try:
            if out: self._c.send(out)
        except OSError as e: raise _Gone(e.message)
    # Has the client closed the connection?
    def is_disconnected(self) -> bool: return self._c.at_eof()
class _Gone(net.ConnectionClosed): pass

class Request:
    method: str
    path: str                       # decoded, without the query
    query: dict[str, str]
    headers: Headers
    body: list[u8]
    params: dict[str, str] = {}     # what the {names} in the route stand for
    _c: net.Connection? = None
    @property
    def text(self) -> str: return _text(self.body, self.headers)
    # The fields of a posted form.
    def form(self) -> dict[str, str]: return parse_query(self.text)
    # Has the client closed the connection? Does not wait: a handler that works for long can ask now and then and give up.
    def is_disconnected(self) -> bool:
        c = self._c
        return c is not None and c.at_eof()

type Handler = fn(Request) -> Response
struct _Route:
    method: str
    parts: list[str]
    handler: Handler

# What a handler returned as an answer: a Response, a text, bytes, a dict (sent as JSON) or parts for stream().
def _answer(x) -> Response:
    if isinstance(x, Response): return x
    elif isinstance(x, str): return text(x)
    elif isinstance(x, list[u8]): return Response(200, x, "application/octet-stream")
    elif isinstance(x, (_json.Value, dict)): return json(_json.dumps(x))
    elif isinstance(x, (int, float, bool)):
        a_handler_returns_a_Response_a_text_a_dict_or_parts: Response = x      # an error at compile time
        return a_handler_returns_a_Response_a_text_a_dict_or_parts
    else: return stream(x)

type _ErrorHandler = fn(Request, int, str) -> Response
# What the threads of the connections need
class _Shared:
    routes: list[_Route]
    max_body: int
    timeout: float
    on_error: _ErrorHandler? = None

# Binds its port at once; port 0 picks a free one (see `port`). The host "" accepts connections from other computers.
class Server:
    host: str
    port: int
    max_body: int                   # larger request bodies are refused with status 413
    timeout: float                  # seconds that a client may stay silent, also between two requests; 0 waits forever
    _listener: net.Listener
    _routes: list[_Route]
    _on_error: _ErrorHandler?
    def __init__(self, host: str = "127.0.0.1", port: int = 0, max_body: int = 16 << 20, timeout: float = 60):
        self._listener = net.listen(port, host)
        self.host = host
        self.port = self._listener.port
        self.max_body = max_body
        self.timeout = timeout
        self._routes = []
        self._on_error = None
    # {name} in a pattern matches one part of the path, {name...} at the end the whole rest. Routes are tried in order.
    # The handler gets a Request and returns a Response, a text, bytes, a dict for JSON, or an iterator of texts or bytes that
    # is sent part by part (see stream). If it raises, the client gets status 500 and the error is printed.
    # app.get(pattern, f) and the like are short for route("GET", pattern, f); without a function they are decorators.
    def route(self, method: str, pattern: str, handler):
        if not pattern.startswith("/"): raise ValueError(f"route {pattern!r} must start with '/'")
        self._routes.append(_Route(method.upper(), pattern.split("/")[1:], lambda req: _answer(handler(req))))
        return handler
    def get(self, pattern: str, handler=None):
        if handler is None: return lambda f: self.route("GET", pattern, f)
        else: self.route("GET", pattern, handler)
    def post(self, pattern: str, handler=None):
        if handler is None: return lambda f: self.route("POST", pattern, f)
        else: self.route("POST", pattern, handler)
    def put(self, pattern: str, handler=None):
        if handler is None: return lambda f: self.route("PUT", pattern, f)
        else: self.route("PUT", pattern, handler)
    def patch(self, pattern: str, handler=None):
        if handler is None: return lambda f: self.route("PATCH", pattern, f)
        else: self.route("PATCH", pattern, handler)
    def delete(self, pattern: str, handler=None):
        if handler is None: return lambda f: self.route("DELETE", pattern, f)
        else: self.route("DELETE", pattern, handler)
    # Replaces the library's own answers to errors: 400 (malformed request), 404, 405, 408 (the client was silent for too long in the
    # middle of a request), 413 (body over max_body) and 500 (a handler raised). `handler(req, status, reason)` returns what the
    # other handlers return, with the status in it: lambda req, status, reason: http.html(page(reason), status). Of a malformed
    # request only a part is known. The reason of a 500 is the exception; think twice before you show it to strangers.
    def on_error(self, handler):
        self._on_error = lambda req, status, reason: _answer(handler(req, status, reason))
        return handler
    # Serves until close() is called, which may happen on another thread.
    def serve_forever(self):
        while True:
            try: c = self._listener.accept()
            except OSError:
                if self._listener.is_open(): continue
                return
            try: spawn _serve(c, _Shared(self._routes, self.max_body, self.timeout, self._on_error))
            except (RuntimeError, MemoryError): c.close()      # the system gives no further thread: this client goes, the server stays
    def close(self): self._listener.close()
    @property
    def url(self) -> str: return f"http://{self.host if self.host else 'localhost'}:{self.port}"
    def __enter__(self) -> Server: return self
    def __exit__(self): self.close()

def _serve(c: net.Connection, s: _Shared):
    try:
        if s.timeout > 0: c.settimeout(s.timeout)
        while _one_request(c, s): pass
    except OSError: pass                                # the client went away
    finally: c.close()

# A client that is still sending would lose the answer when the connection is closed under it: the system tells it that the
# connection was reset. So the rest is read and thrown away, for a limited time.
def _linger(c: net.Connection):
    end = cys_time_mono() + 30
    c.shutdown()
    c.settimeout(3)
    while cys_time_mono() < end and c.recv(): pass

# Answers one request; False when the connection is to be closed.
def _one_request(c: net.Connection, s: _Shared) -> bool:
    req = Request("", "", {}, Headers(), [], {}, c)
    keep = False
    whole = False                                       # has all of the request been read?
    old = False                                         # HTTP/1.0 knows no chunks
    r: Response? = None
    try:
        first = c.read_until(b"\n", 16384)
        if first == b"\r\n": first = c.read_until(b"\n", 16384)
        if not first: return False
        words = _line(first).split(" ")
        if len(words) != 3 or not words[2].startswith("HTTP/1."): raise ValueError("malformed request line")
        req.method = words[0]
        target = words[1]
        old = words[2] == "HTTP/1.0"
        if "://" in target.split("?")[0]: target = parse_url(target).target
        path, _, query = target.partition("?")
        req.path = unquote(path)
        req.query = parse_query(query)
        h = _read_headers(c)
        req.headers = h
        link = h.get("Connection").lower()
        chunked = _chunked(h)
        n = _body_length(h) ?? 0
        if chunked and "Content-Length" in h: raise ValueError("both Content-Length and Transfer-Encoding")
        if n > s.max_body: raise _TooLarge("body too large")
        if h.get("Expect").lower() == "100-continue": c.send_text("HTTP/1.1 100 Continue\r\n\r\n")
        req.body = _read_chunks(c, s.max_body) if chunked else c.read_exactly(n) if n > 0 else []
        whole = True
        keep = link != "close" and (not old or link == "keep-alive")
        r = _dispatch(req, path, s)
    except _TooLarge as e: r = _refuse(req, 413, e.message, s)
    except net.ConnectionClosed as e: raise e
    except net.TimeoutError as e:
        if not req.method: return False                 # nothing but silence
        r = _refuse(req, 408, "the client was silent for too long", s)
    except ValueError as e: r = _refuse(req, 400, e.message, s)
    if r is None: return False
    if old and isinstance(r, _Stream): keep = False
    if not _send_answer(c, r, req, old, keep, s): return False
    if not whole: _linger(c)
    return keep

# The status line and the headers, and the body after them, so that small messages travel in one packet
def _head(r: Response, keep: bool, body: list[u8]) -> list[u8]:
    if "Date" not in r.headers: r.headers["Date"] = _dt.datetime.utcnow().strftime("%a, %d %b %Y %H:%M:%S GMT")
    if not keep: r.headers["Connection"] = "close"
    out = (f"HTTP/1.1 {r.status} {r.reason}\r\n" + "".join([f"{k}: {v}\r\n" for k, v in r.headers.items()]) + "\r\n").encode()
    out.extend(body)
    return out

# False when an answer in parts failed after the first one: the client notices the missing end.
def _send_answer(c: net.Connection, r: Response, req: Request, old: bool, keep: bool, s: _Shared) -> bool:
    silent = _no_body(r.status, req.method)
    if not isinstance(r, _Stream):
        if not _no_body(r.status, "GET"): r.headers["Content-Length"] = str(len(r.content))
        c.send(_head(r, keep, [] if silent else r.content))
        return True
    if not old and not _no_body(r.status, "GET"): r.headers["Transfer-Encoding"] = "chunked"
    out = Writer(c, _head(r, keep, []), not old and not silent)
    try:
        if not silent: r.run(out)
        out._end()
        return True
    except _Gone as e: raise e
    except Exception as e:
        reason = f"{type(e)}: {e}"
        eprint(f"error in handler for {req.method} {req.path}: {reason}")
        if not out._head: return False
        # nothing has been sent: the answer can still be another one, but only an ordinary one
        r = _refuse(req, 500, reason, s)
        return _send_answer(c, text("500 Internal Server Error\n", 500) if isinstance(r, _Stream) else r, req, old, keep, s)

# The library's own answers
def _refuse(req: Request, status: int, reason: str, s: _Shared) -> Response:
    f = s.on_error
    if f is not None:
        try: return f(req, status, reason)
        except Exception as e: eprint(f"error in the handler for errors, {status} for {req.method} {req.path}: {type(e)}: {e}")
    line = f"{status} {reason_phrase(status)}"
    return text(f"{line}: {reason}\n" if status == 400 else line + "\n", status)

def _dispatch(req: Request, raw_path: str, s: _Shared) -> Response:
    parts = [unquote(p) for p in raw_path.split("/")[1:]]
    allowed: list[str] = []
    for route in s.routes:
        params = _match(route.parts, parts)
        if params is None: continue
        if route.method != req.method and not (route.method == "GET" and req.method == "HEAD"):
            if route.method not in allowed: allowed.append(route.method)
            continue
        req.params = params
        try: return route.handler(req)
        except Exception as e:
            eprint(f"error in handler for {req.method} {req.path}: {type(e)}: {e}")
            return _refuse(req, 500, f"{type(e)}: {e}", s)
    if not allowed: return _refuse(req, 404, "there is nothing here", s)
    r = _refuse(req, 405, f"{req.method} is not allowed here", s)
    if "Allow" not in r.headers: r.headers["Allow"] = ", ".join(allowed)
    return r

def _match(pattern: list[str], parts: list[str]) -> dict[str, str]?:
    params: dict[str, str] = {}
    for i, p in enumerate(pattern):
        if p.startswith("{") and p.endswith("...}"):
            if i >= len(parts): return None
            params[p[1:-4]] = "/".join(parts[i:])
            return params
        if i >= len(parts): return None
        if p.startswith("{") and p.endswith("}") and parts[i]: params[p[1:-1]] = parts[i]
        elif p != parts[i]: return None
    return params if len(parts) == len(pattern) else None
