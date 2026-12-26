import secrets, shlex
from urllib.parse import urlparse, urlsplit, urlencode, quote, quote_plus, unquote, unquote_plus, parse_qs, parse_qsl, urljoin, urlunparse, urlunsplit, urldefrag
print(len(secrets.token_hex(8)), len(secrets.token_bytes(5)), len(secrets.token_urlsafe(16)), 0 <= secrets.randbelow(10) < 10, secrets.choice([1, 2, 3]) in [1, 2, 3], secrets.compare_digest("a", "a"), 0 <= secrets.randbits(8) < 256)
print(shlex.split("cp 'my file.txt' dir\\ 2 # note", comments=True), shlex.split('a "b c" d\\"e "x\\"y" \'\''), shlex.quote("a b"), shlex.quote("it's"), shlex.quote("ok-1.txt"), shlex.join(["echo", "x y", ""]), shlex.split("a 'b c'", posix=False))
for bad in ["'a", "a\\"]:
    try: print(shlex.split(bad))
    except ValueError as e: print(e)
u = urlparse("https://User:pw@Example.com:8080/a/b;p?q=1&q=2&e=#top")
print(u.scheme, u.netloc, u.path, u.params, u.query, u.fragment, u.hostname, u.port, u.username, u.password, u.geturl())
print(parse_qs(u.query), parse_qsl("a=1&b=%20x+y&c", keep_blank_values=True), parse_qs("a=1&a=2&b=3"))
print(urlencode({"q": "tea & milk", "n": 5}), urlencode([("a", "ü"), ("b", "1/2")]), urlencode({"a": [1, 2]}, doseq=True), quote("a b/ü~"), quote("a/b", safe=""), quote_plus("a b&c"), unquote("a%20b%C3%BC%zz"), unquote_plus("a+b%2B"))
base = "http://a/b/c/d;p?q"
for r in ["g", "./g", "g/", "/g", "//g", "?y", "g?y", "#s", "g#s", "g?y#s", ";x", "g;x", "", ".", "./", "..", "../", "../g", "../..", "../../", "../../g", "../../../g", "/./g", "/../g", "g.", "..g", "./../g", "./g/.", "g/./h", "g/../h", "http:g", "https://x/y", "mailto:a@b"]:
    print(repr(urljoin(base, r)), end=" ")
print()
s = urlsplit("//host/path?x#y", scheme="http")
print(s.scheme, s.netloc, s.path, s.query, s.fragment, s.geturl(), urlunsplit(("http", "h", "p", "q", "")), urlunparse(("ftp", "h", "/p", "x", "", "f")), urldefrag("http://a/b#c").url, urldefrag("http://a/b#c").fragment)
scheme, netloc, path, params, query, frag = urlparse("http://[::1]:80/x")
print(scheme, netloc, path, urlparse("http://[::1]:80/x").hostname, urlparse("http://[::1]:80/x").port, urlparse("path/only").netloc == "", urlparse("http://a.b/c")._replace(path="/z", query="k=v").geturl())
