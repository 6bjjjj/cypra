# Parts of URLs and their encoding, like Python's urllib.parse.
#
#     from urllib.parse import urlparse, urlencode, quote, parse_qs, urljoin
#     u = urlparse("https://user@example.com:8080/a/b?q=1&q=2#top")
#     print(u.hostname, u.port, u.path, parse_qs(u.query), u.geturl())
#     print(urlencode({"q": "tea & milk", "n": 5}), quote("a b/ü"), urljoin("http://a/b/c", "../d"))
#
# The functions for bytes (parse of b"http://...") do not exist; everything is str.

_SAFE = "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789_.-~"

# %XX for every byte but letters, digits, "_.-~" and the characters of `safe`; `string` is a text or bytes
def quote(string, safe: str = "/", encoding: str? = None, errors: str? = None) -> str:
    if isinstance(string, str): return quote_from_bytes(string.encode() if encoding is None else string.encode(encoding, errors ?? "strict"), safe)
    else: return quote_from_bytes(string, safe)
def quote_from_bytes(bs: list[u8], safe: str = "/") -> str:
    out: list[str] = []
    for b in bs:
        c = chr(int(b))
        out.append(c if b < 128 and (c in _SAFE or c in safe) else f"%{int(b):02X}")
    return "".join(out)
def quote_plus(string, safe: str = "", encoding: str? = None, errors: str? = None) -> str: return quote(string, safe + " ", encoding, errors).replace(" ", "+")
def unquote_to_bytes(string: str) -> list[u8]:
    b = string.encode()
    out: list[u8] = []
    i = 0
    while i < len(b):
        hi, lo = _digit(b[i + 1]) if b[i] == 37 and i + 2 < len(b) else -1, _digit(b[i + 2]) if i + 2 < len(b) else -1
        if hi >= 0 and lo >= 0:
            out.append(u8(hi * 16 + lo))
            i += 3
        else:
            out.append(b[i])
            i += 1
    return out
def _digit(b: u8) -> int: return int(b) - 48 if 48 <= b <= 57 else int(b | 32) - 87 if 97 <= (b | 32) <= 102 else -1
def unquote(string: str, encoding: str = "utf-8", errors: str = "replace") -> str: return unquote_to_bytes(string).decode(encoding, errors) if "%" in string else string
def unquote_plus(string: str, encoding: str = "utf-8", errors: str = "replace") -> str: return unquote(string.replace("+", " "), encoding, errors)

# a=1&b=x+y from a dict or a list of pairs; the values are texts or numbers, with doseq=True also lists of them
def urlencode(query: Items, doseq: Literal = False, safe: str = "", quote_via: (fn(str, str) -> str)? = None) -> str:
    f = quote_via ?? _quote_plus
    if isinstance(query, tuple): return "&".join(_encoded(query, doseq, safe, f))
    elif isinstance(query, list): return "&".join([p for kv in query for p in _pair(kv[0], kv[1], doseq, safe, f)])
    elif isinstance(query, str): return query
    else: return "&".join([p for k, v in query.items() for p in _pair(k, v, doseq, safe, f)])
def _quote_plus(s: str, safe: str) -> str: return quote_plus(s, safe)
def _encoded(pairs, doseq: Literal, safe: str, f: fn(str, str) -> str) -> list[str]:
    if isinstance(pairs, ((),)): return []
    else: return _pair(pairs[0][0], pairs[0][1], doseq, safe, f) + _encoded(pairs[1:], doseq, safe, f)
def _pair(k, v, doseq: Literal, safe: str, f: fn(str, str) -> str) -> list[str]:
    key = f(str(k), safe)
    if isinstance(v, str): return [key + "=" + f(v, safe)]
    elif doseq and isinstance(v, (list, tuple, set)): return [key + "=" + f(str(x), safe) for x in v]
    else: return [key + "=" + f(str(v), safe)]
def parse_qsl(qs: str, keep_blank_values: bool = False, strict_parsing: bool = False, encoding: str = "utf-8", errors: str = "replace", max_num_fields: int? = None, separator: str = "&") -> list[(str, str)]:
    out: list[(str, str)] = []
    if not qs: return out
    parts = qs.split(separator)
    if max_num_fields is not None and len(parts) > max_num_fields: raise ValueError("Max number of fields exceeded")
    for p in parts:
        if not p and not strict_parsing: continue
        k, eq, v = p.partition("=")
        if not eq and strict_parsing: raise ValueError(f"bad query field: {p!r}")
        if v or keep_blank_values: out.append((unquote_plus(k, encoding, errors), unquote_plus(v, encoding, errors)))
    return out
def parse_qs(qs: str, keep_blank_values: bool = False, strict_parsing: bool = False, encoding: str = "utf-8", errors: str = "replace", max_num_fields: int? = None, separator: str = "&") -> dict[str, list[str]]:
    d: dict[str, list[str]] = {}
    for k, v in parse_qsl(qs, keep_blank_values, strict_parsing, encoding, errors, max_num_fields, separator): d.setdefault(k, []).append(v)
    return d

# ---------------------------------------------------------------- the parts of a URL

struct ParseResult:
    scheme: str
    netloc: str
    path: str
    params: str
    query: str
    fragment: str
    @property
    def username(self) -> str?:
        who, at, _ = self.netloc.rpartition("@")
        return who.partition(":")[0] if at else None
    @property
    def password(self) -> str?:
        who = self.netloc.rpartition("@")[0]
        _, colon, word = who.partition(":")
        return word if colon else None
    @property
    def hostname(self) -> str?:
        # behind a "%" stands the name of a network card, which keeps its letters
        h, percent, zone = _host(self.netloc)[0].partition("%")
        return h.lower() + percent + zone if h or percent else None
    @property
    def port(self) -> int?:
        p = _host(self.netloc)[1]
        if not p: return None
        if not (p.isdigit() and p.isascii()): raise ValueError(f"Port could not be cast to integer value as {p!r}")
        if len(p) > 5 or int(p) > 65535: raise ValueError("Port out of range 0-65535")
        return int(p)
    def geturl(self) -> str: return urlunparse(self)
    def _replace(self, scheme: str? = None, netloc: str? = None, path: str? = None, params: str? = None, query: str? = None, fragment: str? = None) -> ParseResult:
        return ParseResult(scheme ?? self.scheme, netloc ?? self.netloc, path ?? self.path, params ?? self.params, query ?? self.query, fragment ?? self.fragment)
    def __getitem__(self, i: int) -> str: return [self.scheme, self.netloc, self.path, self.params, self.query, self.fragment][i]
    def __len__(self) -> int: return 6
    def __iter__(self) -> Iterator[str]:
        for s in [self.scheme, self.netloc, self.path, self.params, self.query, self.fragment]: yield s
struct SplitResult:
    scheme: str
    netloc: str
    path: str
    query: str
    fragment: str
    def _full(self) -> ParseResult: return ParseResult(self.scheme, self.netloc, self.path, "", self.query, self.fragment)
    @property
    def username(self) -> str?: return self._full().username
    @property
    def password(self) -> str?: return self._full().password
    @property
    def hostname(self) -> str?: return self._full().hostname
    @property
    def port(self) -> int?: return self._full().port
    def geturl(self) -> str: return urlunsplit(self)
    def _replace(self, scheme: str? = None, netloc: str? = None, path: str? = None, query: str? = None, fragment: str? = None) -> SplitResult:
        return SplitResult(scheme ?? self.scheme, netloc ?? self.netloc, path ?? self.path, query ?? self.query, fragment ?? self.fragment)
    def __getitem__(self, i: int) -> str: return [self.scheme, self.netloc, self.path, self.query, self.fragment][i]
    def __len__(self) -> int: return 5
    def __iter__(self) -> Iterator[str]:
        for s in [self.scheme, self.netloc, self.path, self.query, self.fragment]: yield s
def _host(netloc: str) -> (str, str):
    rest = netloc.rpartition("@")[2]
    if rest.startswith("["):
        h, _, tail = rest[1:].partition("]")
        return (h, tail.partition(":")[2])
    h, _, p = rest.partition(":")
    return (h, p)

# Brackets are for addresses with colons, and nothing but a port may stand next to them
def _check_brackets(netloc: str) -> None:
    before, _, rest = netloc.rpartition("@")[2].partition("[")
    host, _, port = rest.partition("]")
    if before or port and not port.startswith(":"): raise ValueError("Invalid IPv6 URL")
    if host.startswith("v"):
        kind, dot, text = host[1:].partition(".")
        if not kind or not text or any(c not in "0123456789abcdefABCDEF" for c in kind): raise ValueError("IPvFuture address is invalid")
    elif _is_ipv4(host): raise ValueError("An IPv4 address cannot be in brackets")
    elif not _is_ipv6(host): raise ValueError(f"{host!r} does not appear to be an IPv4 or IPv6 address")
def _is_ipv4(s: str) -> bool:
    p = s.split(".")
    return len(p) == 4 and all(1 <= len(x) <= 3 and x.isascii() and x.isdigit() and int(x) < 256 and (x == "0" or x[0] != "0") for x in p)
# Eight numbers of four hexadecimal digits, the last two perhaps as an IPv4 address; once "::" may stand for zeros. Behind "%" comes a network card
def _is_ipv6(s: str) -> bool:
    a, percent, zone = s.partition("%")
    if percent and (not zone or "%" in zone): return False
    p = a.split(":")
    if len(p) < 3: return False
    if "." in p[-1]:
        if not _is_ipv4(p[-1]): return False
        p = p[:-1] + ["0", "0"]
    gaps = [i for i in range(1, len(p) - 1) if not p[i]]
    if len(p) > 9 or len(gaps) > 1: return False
    if gaps:
        k = gaps[0]
        # a colon at an end belongs to the gap
        if not p[0] and k != 1 or not p[-1] and k != len(p) - 2: return False
        used = len([x for x in p if x])
        if used > 7: return False
    elif len(p) != 8 or not p[0] or not p[-1]: return False
    return all(len(x) <= 4 and all(c in "0123456789abcdefABCDEF" for c in x) for x in p)

def urlsplit(url: str, scheme: str = "", allow_fragments: bool = True) -> SplitResult:
    rest = "".join([c for c in url.lstrip("".join([chr(i) for i in range(33)])) if c not in "\t\r\n"])
    sch = scheme.strip()
    i = rest.find(":")
    if i > 0 and rest[0].isascii() and rest[0].isalpha() and all(c.isascii() and (c.isalnum() or c in "+-.") for c in rest[:i]):
        sch = rest[:i].lower()
        rest = rest[i + 1:]
    netloc = ""
    if rest.startswith("//"):
        end = min([k for k in [rest.find(c, 2) for c in "/?#"] if k >= 0] + [len(rest)])
        netloc = rest[2:end]
        rest = rest[end:]
        if ("[" in netloc) != ("]" in netloc): raise ValueError("Invalid IPv6 URL")
        if "[" in netloc: _check_brackets(netloc)
    fragment = ""
    if allow_fragments: rest, _, fragment = rest.partition("#")
    p, _, query = rest.partition("?")
    return SplitResult(sch, netloc, p, query, fragment)
def urlparse(url: str, scheme: str = "", allow_fragments: bool = True) -> ParseResult:
    s = urlsplit(url, scheme, allow_fragments)
    p = s.path
    params = ""
    if s.scheme in ["", "ftp", "hdl", "prospero", "http", "imap", "https", "shttp", "rtsp", "rtsps", "rtspu", "sip", "sips", "mms", "sftp", "tel"] and ";" in p:
        k = p.find(";", p.rfind("/") + 1 if "/" in p else 0)
        if k >= 0: p, params = p[:k], p[k + 1:]
    return ParseResult(s.scheme, s.netloc, p, params, s.query, s.fragment)
_USES_NETLOC = ["", "ftp", "http", "gopher", "nntp", "telnet", "imap", "wais", "file", "mms", "https", "shttp", "snews", "prospero", "rtsp", "rtsps", "rtspu", "rsync", "svn", "svn+ssh", "sftp", "nfs", "git", "git+ssh", "ws", "wss", "itms-services"]
_USES_RELATIVE = ["", "ftp", "http", "gopher", "nntp", "imap", "wais", "file", "https", "shttp", "mms", "prospero", "rtsp", "rtsps", "rtspu", "sftp", "svn", "svn+ssh", "ws", "wss"]
def urlunsplit(components) -> str: return _unsplit(components[0], components[1], components[2], components[3], components[4])
def _unsplit(scheme: str, netloc: str, path: str, query: str, fragment: str) -> str:
    url = path
    if netloc:
        if url and url[0] != "/": url = "/" + url
        url = "//" + netloc + url
    elif url.startswith("//"): url = "//" + url
    elif scheme and scheme in _USES_NETLOC and (not url or url[0] == "/"): url = "//" + url
    if scheme: url = scheme + ":" + url
    if query: url += "?" + query
    if fragment: url += "#" + fragment
    return url
def urlunparse(components) -> str: return _unsplit(components[0], components[1], f"{components[2]};{components[3]}" if components[3] else components[2], components[4], components[5])
# The URL that `url`, found in the page `base`, leads to
def urljoin(base: str, url: str, allow_fragments: bool = True) -> str:
    if not base: return url
    if not url: return base
    b = urlparse(base, "", allow_fragments)
    u = urlparse(url, b.scheme, allow_fragments)
    if u.scheme != b.scheme or u.scheme not in _USES_RELATIVE: return url
    if u.scheme in _USES_NETLOC:
        if u.netloc: return urlunparse(u)
        u.netloc = b.netloc
    if not u.path and not u.params:
        u.path = b.path
        u.params = b.params
        if not u.query: u.query = b.query
        return urlunparse(u)
    parts = b.path.split("/")
    if parts[-1] != "": parts.pop()
    segments = u.path.split("/") if u.path[:1] == "/" else parts + u.path.split("/")
    if u.path[:1] != "/" and len(segments) > 1: segments = [segments[0]] + [s for s in segments[1:-1] if s] + [segments[-1]]
    out: list[str] = []
    for s in segments:
        if s == "..":
            if out: out.pop()
        elif s != ".": out.append(s)
    if segments[-1] in [".", ".."]: out.append("")
    u.path = "/".join(out)
    if not u.path: u.path = "/"
    return urlunparse(u)
struct DefragResult:
    url: str
    fragment: str
    def geturl(self) -> str: return self.url + "#" + self.fragment if self.fragment else self.url
    def __getitem__(self, i: int) -> str: return [self.url, self.fragment][i]
    def __len__(self) -> int: return 2
    def __iter__(self) -> Iterator[str]:
        yield self.url
        yield self.fragment
def urldefrag(url: str) -> DefragResult:
    if "#" not in url: return DefragResult(url, "")
    u = urlparse(url)
    f = u.fragment
    u.fragment = ""
    return DefragResult(urlunparse(u), f)
