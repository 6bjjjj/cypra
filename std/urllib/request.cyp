# Opening URLs, like Python's urllib.request, on top of the module http. For anything but a simple download use the module requests.
#
#     from urllib.request import urlopen, Request
#     with urlopen("https://example.com/", timeout=10) as r: print(r.status, r.headers["Content-Type"], r.read().decode())
#     req = Request(url, data=b"a=1", headers={"X-Key": "1"}, method="POST")
#     urlretrieve(url, "file.bin")
#
# http, https and file URLs. There are no openers, handlers, proxies and cookies.

import http as _http, net as _net, io as _io, _files
from urllib.error import URLError, HTTPError
from urllib.parse import unquote as _unquote, quote as _quote

class Request:
    full_url: str
    data: list[u8]? = None
    headers: dict[str, str] = {}
    method: str? = None
    def __init__(self, url: str, data: list[u8]? = None, headers: dict[str, str] = {}, origin_req_host: str? = None, unverifiable: bool = False, method: str? = None):
        self.full_url = url
        self.data = data
        for k, v in headers.items(): self.add_header(k, v)
        self.method = method
    def add_header(self, key: str, val: str): self.headers[key.capitalize()] = val
    def has_header(self, header_name: str) -> bool: return header_name in self.headers
    def get_header(self, header_name: str, default: str? = None) -> str?: return self.headers.get(header_name) ?? default
    def get_method(self) -> str: return self.method ?? ("GET" if self.data is None else "POST")
    def get_full_url(self) -> str: return self.full_url

# The answer: a file in memory with status, headers and url
class HTTPResponse(_io.BytesIO):
    status: int = 200
    reason: str = "OK"
    url: str = ""
    headers: _http.Headers = _http.Headers()
    @property
    def code(self) -> int: return self.status
    @property
    def msg(self) -> str: return self.reason
    def getcode(self) -> int: return self.status
    def geturl(self) -> str: return self.url
    def info(self) -> _http.Headers: return self.headers
    def getheader(self, name: str, default: str? = None) -> str?: return self.headers[name] if name in self.headers else default
    def getheaders(self) -> list[(str, str)]: return self.headers.items()
    def __init__(self, data: list[u8]): super().__init__(data)

def urlopen(url, data: list[u8]? = None, timeout: float = 30) -> HTTPResponse:
    if isinstance(url, Request): return _open(url, timeout)
    else: return _open(Request(url, data), timeout)
def _open(q: Request, timeout: float) -> HTTPResponse:
    u = q.full_url
    if u.startswith("file:"):
        p = url2pathname(u.removeprefix("file:").removeprefix("//"))
        try: r = HTTPResponse(_files.read_all(p))
        except OSError as e: raise _failure(e.message)
        r.url = u
        return r
    h = {"User-Agent": "cypra-urllib/0.1", "Connection": "close"}
    for k, v in q.headers.items(): h["User-Agent" if k == "User-agent" else k] = v
    body = q.data
    if body is not None and "Content-type" not in q.headers: h["Content-Type"] = "application/x-www-form-urlencoded"
    try: a = _http.request(q.get_method(), u, data=body ?? [], headers=h, timeout=timeout)
    except _net.TimeoutError: raise _failure("timed out")
    except OSError as e: raise _failure(e.message)
    except ValueError as e: raise ValueError(f"unknown url type: {u!r}" if "scheme" in e.message else e.message)
    if a.status >= 400:
        e = HTTPError(f"HTTP Error {a.status}: {a.reason}")
        e.code, e.url, e.msg, e.reason = a.status, a.url, a.reason, a.reason
        e.headers = a.headers
        e._body = a.content
        raise e
    r = HTTPResponse(a.content)
    r.status, r.reason, r.url = a.status, a.reason, a.url
    r.headers = a.headers
    return r
def _failure(reason: str) -> URLError:
    e = URLError(reason)
    e.reason = reason
    return e
# Stores the content of a URL in a file and returns its name and the headers
def urlretrieve(url: str, filename: str? = None, reporthook: (fn(int, int, int) -> None)? = None, data: list[u8]? = None) -> (str, _http.Headers):
    r = urlopen(url, data)
    b = r.read()
    if reporthook is not None:
        n = (len(b) + 8191) // 8192
        for k in range(n + 1): reporthook(k, 8192, len(b))
    name = filename ?? url.split("?")[0].rstrip("/").split("/")[-1]
    _files.write_all(name if name else "download", b)
    return (name, r.headers)
def pathname2url(pathname: str) -> str:
    p = pathname.replace("\\", "/")
    return "///" + p[:2] + _quote(p[2:]) if p[1:2] == ":" else _quote(p)
def url2pathname(url: str) -> str:
    p = _unquote(url)
    return p.lstrip("/") if len(p) > 2 and p.lstrip("/")[1:2] in [":", "|"] else p
