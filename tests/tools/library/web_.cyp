import html, sys, textwrap
import urllib.parse as u
def low(s: str) -> str: return "'" + "".join([c if 32 <= ord(c) < 127 else f"<{ord(c)}>" for c in s]) + "'"
def one(k: str, a: list[str]) -> str:
    flag = a[1] == "1"
    if k == "Q": return low(u.quote(a[0], safe="" if flag else "/")) + low(u.quote_plus(a[0]))
    if k == "q": return low(u.quote(a[0], safe="~é&"))
    if k == "U": return low(u.unquote(a[0])) + low(u.unquote_plus(a[0])) + u.unquote_to_bytes(a[0]).hex()
    if k == "S":
        r = u.urlsplit(a[0])
        port = "none"
        try: port = str(r.port)
        except ValueError as e: port = str(e)
        return " ".join([low(x) for x in [r.scheme, r.netloc, r.path, r.query, r.fragment, r.geturl(), r.hostname or "none", port, r.username or "none", r.password or "none"]])
    if k == "J": return low(u.urljoin(a[0], a[1])) + low(u.urldefrag(a[0])[0])
    if k == "P": return " ".join([low(x) + low(y) for x, y in u.parse_qsl(a[0], keep_blank_values=flag)])
    if k == "E": return low(u.urlencode({a[0]: a[1], "k": "v w"})) + low(u.urlencode([(a[1], a[0])]))
    if k == "h": return low(html.escape(a[0], quote=flag))
    if k == "H": return low(html.unescape(a[0]))
    if k == "D": return low(textwrap.dedent(a[0]))
    if k == "I": return low(textwrap.indent(a[0], "> "))
    w, b = int(a[1]), int(a[2])
    if k == "Z": return low(textwrap.shorten(a[0], width=w + 5, placeholder="..."))
    r = textwrap.wrap(a[0], width=w, initial_indent="* " if b & 1 else "", subsequent_indent="  " if b & 1 else "", break_long_words=b & 2 != 0, break_on_hyphens=b & 4 != 0, expand_tabs=b & 8 != 0, replace_whitespace=b & 16 != 0, drop_whitespace=b & 32 != 0)
    return "|".join([low(x) for x in r])
for line in open(sys.argv[1]):
    f = line.rstrip("\n").split("\t")
    try: r = one(f[0], [bytes.fromhex(x).decode() for x in f[1:]])
    except ValueError as e: r = f"ValueError {low(str(e))}"
    print(r)
