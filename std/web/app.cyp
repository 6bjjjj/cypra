# The server of a site built with the kit. Every answer carries the security headers; every POST is checked for a forged form before the program sees it; the
# style sheet is made once and served with a name that changes when it does, so that browsers keep it for a year.
#
#     app = App(theme(), secret=secrets.token_bytes(32))
#     app.get("/", lambda ctx: ctx.page("Home", hero("Hello", "A page")))
#     app.serve(port=8000)
import gzip, hashlib, http, os
from web.core import Html, render
from web import secure
from web.secure import cookies, cookie, new_token, form_token, refused, security_headers, local_path, escape
from web.forms import Form, State, validate, check, filled
from web.theme import Theme, stylesheet
from web import _kitjs as kitjs

_FIELDS = 1000                       # fields of a posted form
_RIGHT_TO_LEFT = ["ar", "fa", "he", "ur", "ckb", "ps", "sd", "ug", "yi", "dv"]

# What the handlers need of the site; it does not change while the server runs
struct _Site:
    secret: list[u8]
    own: str                         # the origin, such as "https://shop.example"
    https: bool
    subdomains: bool
    css: str                         # its path
    language: str
    compress: bool
    name: str                        # of the cookie
    hosts: list[str]                 # the Host headers that are answered, [] for any: while trying the site on this computer only this computer is its name

# One request, and what answers it
class Ctx:
    req: http.Request
    site: _Site
    visitor: str
    fresh: bool                      # the visitor has no cookie yet
    _token: str = ""

    @property
    def token(self) -> str:          # of a form; made when the first form is written
        if not self._token: self._token = form_token(self.site.secret, self.visitor)
        return self._token

    def query(self, name: str, default: str = "") -> str: return self.req.query.get(name, default)
    def param(self, name: str) -> str: return self.req.params.get(name, "")
    def data(self) -> dict[str, str]: return self.req.form()
    def state(self, spec: Form) -> State: return State({}, {}, self.token, filled(spec.action, self.req.params))
    def redirect(self, path: str) -> http.Response: return http.redirect(local_path(path), 303)

    def page(self, title: str, *parts, about: str = "", status: int = 200) -> http.Response:
        pieces: list[str] = []
        _flat(parts, pieces)
        head = "".join([s for s in pieces if s.startswith('<header class="kit-nav')])        # wherever they stand in the call
        foot = "".join([s for s in pieces if s.startswith('<footer class="kit-footer')])
        body = "".join([s for s in pieces if not s.startswith('<header class="kit-nav') and not s.startswith('<footer class="kit-footer')])
        main = body if " id=\"kit-main\"" in body else f'<main class="kit-main" id="kit-main">{body}</main>'
        lang = self.site.language
        side = "rtl" if lang.split("-")[0] in _RIGHT_TO_LEFT else "ltr"
        mode = cookies(self.req.headers.get("Cookie")).get("kit-mode", "")
        picked = f' class="kit-{mode}"' if mode == "light" or mode == "dark" else ""
        whole = head + main + foot
        script = f"<script>{kitjs.SCRIPT}</script>" if kitjs.needed(whole) else ""
        desc = f'<meta name="description" content="{escape(about)}">' if about else ""
        out = (f'<!DOCTYPE html><html lang="{escape(lang)}" dir="{side}"{picked}><head><meta charset="utf-8"><meta name="viewport" content="width=device-width,initial-scale=1">'
               f'<title>{escape(title)}</title>{desc}<link rel="stylesheet" href="{self.site.css}"></head><body><a class="kit-skip" href="#kit-main">Skip to content</a>{whole}{script}</body></html>')
        r = http.Response(status, out.encode(), "text/html; charset=utf-8")
        for k, v in security_headers(https=self.site.https, script=kitjs.SOURCE if script else "'none'", subdomains=self.site.subdomains).items(): r.headers[k] = v
        r.headers["Cache-Control"] = "no-store"
        r.headers["Vary"] = "Accept-Encoding, Cookie"
        if self.fresh and ' name="_token"' in whole: r.headers.add("Set-Cookie", cookie(self.site.name, self.visitor, 0, secure=self.site.https or self.site.name.startswith("__Host-")))
        if self.site.compress and len(r.content) > 1400 and _wants_gzip(self.req.headers.get("Accept-Encoding")):
            r.content = gzip.compress(r.content, 1, mtime=0)
            r.headers["Content-Encoding"] = "gzip"
        return r

def _flat(part, out: list[str]):
    if isinstance(part, (list, tuple)):
        for p in part: _flat(p, out)
    else: out.append(render(part))

def _wants_gzip(header: str) -> bool:                    # what is said of gzip itself counts before what is said of "*"
    found = False
    for part in header.split(","):
        pieces = part.split(";")
        name = pieces[0].strip().lower()
        if name == "x-gzip": name = "gzip"
        if name != "gzip" and name != "*": continue
        good = True
        for p in pieces[1:]:
            key, _, value = p.strip().partition("=")
            if key.strip().lower() == "q":
                try: good = float(value) > 0.0
                except ValueError: good = False
        if name == "gzip": return good
        found = good
    return found

def _digit(c: u8) -> int:                                # of a %XX, -1 for none: int() would also take "+5" and "-1"
    n = int(c)
    return n - 48 if 48 <= n <= 57 else n - 55 if 65 <= n <= 70 else n - 87 if 97 <= n <= 102 else -1

# Is what was sent UTF-8 once the %XX are undone?
def _utf8(body: list[u8]) -> bool:
    out: list[u8] = []
    i = 0
    n = len(body)
    while i < n:
        c = body[i]
        if c == u8(37) and i + 2 < n:
            a, b = _digit(body[i + 1]), _digit(body[i + 2])
            if a >= 0 and b >= 0:
                out.append(u8(a * 16 + b))
                i += 3
                continue
        out.append(c)
        i += 1
    try: out.decode()
    except ValueError: return False
    return True

# The address of the site as written by the program: https with a host, or http on this computer only
def _origin_fine(origin: str) -> bool:
    if origin.startswith("https://"):
        rest = origin[8:]
        return rest != "" and "/" not in rest and "@" not in rest and " " not in rest
    for host in ["http://localhost", "http://127.0.0.1"]:
        if origin == host: return True
        if origin.startswith(host + ":"):
            port = origin[len(host) + 1:]
            return port != "" and all("0" <= c <= "9" for c in port)
    return False

def _ctx(site: _Site, req: http.Request) -> Ctx:
    v = cookies(req.headers.get("Cookie")).get(site.name, "")
    fresh = not (16 <= len(v) <= 64 and all(c.isascii() and c.isalnum() or c in "-_" for c in v))
    return Ctx(req, site, new_token() if fresh else v, fresh)

# The headers for an answer that the program made itself (text, a redirect, a file): every one that it has not set
def _guard(site: _Site, r: http.Response) -> http.Response:
    for k, v in security_headers(https=site.https, script="'none'", subdomains=site.subdomains).items():
        if k not in r.headers: r.headers[k] = v
    if "Cache-Control" not in r.headers: r.headers["Cache-Control"] = "no-store"
    return r

def _elsewhere(site: _Site, req: http.Request) -> bool: return len(site.hosts) > 0 and req.headers.get("Host").lower() not in site.hosts

def _plain(site: _Site, status: int, words: str) -> http.Response: return _guard(site, http.text(words + "\n", status))

# A posted form: 1 MiB at most, not too many fields, no byte 0, and from this site. `again` shows the form once more with what was typed, when only its token is
# not that of the visitor: two pages opened at once by a new visitor, or a form that stood open while the secret of the site changed.
def _posted(site: _Site, handler: fn(Ctx) -> http.Response, again: (fn(Ctx) -> http.Response)?, req: http.Request) -> http.Response:
    if _elsewhere(site, req): return _plain(site, 400, "400 Bad request: not the name of this site")
    if req.body.count(u8(38)) >= _FIELDS: return _plain(site, 413, "413 Too many fields")
    if not _utf8(req.body): return _plain(site, 400, "400 Bad request: not UTF-8")
    ctx = _ctx(site, req)
    data = req.form()
    for k, v in data.items():
        if "\0" in k or "\0" in v: return _plain(site, 400, "400 Bad request")
    why = refused(site.secret, "" if ctx.fresh else ctx.visitor, data.get("_token", ""), req.headers.get("Sec-Fetch-Site"), req.headers.get("Origin"), site.own if not site.hosts else "http://" + req.headers.get("Host"))
    if why == secure._NO_TOKEN and again is not None:
        r = again(ctx)
        r.status = 403
        r.reason = "Forbidden"
        return _guard(site, r)
    if why: return _plain(site, 403, f"403 Forbidden: {why}. Open the page again and send the form again.")
    return _guard(site, handler(ctx))

def _got(site: _Site, handler: fn(Ctx) -> http.Response, req: http.Request) -> http.Response:
    if _elsewhere(site, req): return _plain(site, 400, "400 Bad request: not the name of this site")
    return _guard(site, handler(_ctx(site, req)))

# The button that changes between light and dark
def _theme(ctx: Ctx) -> http.Response:
    r = ctx.redirect(ctx.data().get("back", "/"))
    r.headers.add("Set-Cookie", cookie("kit-mode", "dark" if ctx.data().get("mode", "") == "dark" else "light", 31536000, secure=ctx.site.https))
    return r

struct _Route:
    post: bool
    path: str
    handler: fn(Ctx) -> http.Response
    again: (fn(Ctx) -> http.Response)? = None

struct _File:
    path: str
    data: list[u8]
    kind: str

def _kind(path: str) -> str:
    for end, kind in [(".css", "text/css"), (".js", "text/javascript"), (".png", "image/png"), (".jpg", "image/jpeg"), (".jpeg", "image/jpeg"), (".gif", "image/gif"), (".webp", "image/webp"),
                      (".svg", "image/svg+xml"), (".ico", "image/x-icon"), (".woff2", "font/woff2"), (".txt", "text/plain; charset=utf-8"), (".json", "application/json"),
                      (".avif", "image/avif"), (".pdf", "application/pdf"), (".xml", "application/xml"), (".webmanifest", "application/manifest+json"), (".mp4", "video/mp4"), (".mp3", "audio/mpeg"),
                      (".csv", "text/csv; charset=utf-8"), (".zip", "application/zip")]:
        if path.lower().endswith(end): return kind
    return "application/octet-stream"

def _add_route(server: http.Server, site: _Site, r: _Route):
    h, again = r.handler, r.again
    if r.post: server.post(r.path, lambda req: _posted(site, h, again, req))
    else: server.get(r.path, lambda req: _got(site, h, req))

def _add_file(server: http.Server, site: _Site, f: _File):
    data, kind = f.data, f.kind
    def send(req: http.Request) -> http.Response:
        r = http.Response(200, data, kind)
        r.headers["Cache-Control"] = "public, max-age=3600"
        return _guard(site, r)
    server.get(f.path, send)

def _add_sheet(server: http.Server, site: _Site, css: str):
    plain = css.encode()
    packed = gzip.compress(plain, 9, mtime=0)
    def send(req: http.Request) -> http.Response:
        small = _wants_gzip(req.headers.get("Accept-Encoding"))
        r = http.Response(200, packed if small else plain, "text/css; charset=utf-8")
        if small: r.headers["Content-Encoding"] = "gzip"
        r.headers["Cache-Control"] = "public, max-age=31536000, immutable"
        r.headers["Vary"] = "Accept-Encoding"
        return _guard(site, r)
    server.get(site.css, send)

class App:
    theme: Theme
    secret: list[u8]
    origin: str
    language: str
    max_body: int
    compress: bool
    subdomains: bool
    routes: list[_Route] = []
    files: list[_File] = []

    # `origin` is the address of the site as visitors write it, such as "https://shop.example"; "" while you try it on this computer. `secret` (16 bytes or more)
    # signs the forms: keep the same one while a form may be open. With an origin of https browsers are told to use only https for it, for two years; with
    # `subdomains` also for every name below it.
    def __init__(self, theme: Theme, secret: list[u8], origin: str = "", language: str = "en", max_body: int = 1 << 20, compress: bool = True, subdomains: bool = False):
        if len(secret) < 16: raise ValueError("the secret needs 16 bytes or more")
        if origin and not _origin_fine(origin.rstrip("/")): raise ValueError(f"the origin is https://host (or http://localhost:port), not {origin!r}")
        self.theme = theme
        self.secret = secret
        self.origin = origin.rstrip("/")
        self.language = language
        self.max_body = max_body
        self.compress = compress
        self.subdomains = subdomains

    def get(self, path: str, handler: fn(Ctx) -> http.Response): self.routes.append(_Route(False, path, handler))
    def post(self, path: str, handler: fn(Ctx) -> http.Response): self.routes.append(_Route(True, path, handler))

    # A form at spec.action: shown by view(ctx, state), checked against spec, then submit(ctx, state) returns where to go, or "" to show it again
    def form(self, spec: Form, view: fn(Ctx, State) -> http.Response, submit: fn(Ctx, State) -> str):
        check(spec)
        def shown(ctx: Ctx) -> http.Response: return view(ctx, ctx.state(spec))
        def sent(ctx: Ctx) -> http.Response:
            st = validate(spec, ctx.data())
            st.token = ctx.token
            st.action = filled(spec.action, ctx.req.params)
            if st.ok():
                target = submit(ctx, st)
                if target: return ctx.redirect(target)
            r = view(ctx, st)
            r.status = 422
            r.reason = "Unprocessable Content"
            return r
        def again(ctx: Ctx) -> http.Response:
            st = validate(spec, ctx.data())
            st.token = ctx.token
            st.action = filled(spec.action, ctx.req.params)
            st.fail("", "The form was not sent: this page was opened too long ago, or together with another one. Please send it again.")
            return view(ctx, st)
        self.get(spec.action, shown)
        self.routes.append(_Route(True, spec.action, sent, again))

    # A file of the program, read once now: no request can reach any other one
    def file(self, path: str, disk_path: str):
        if not path.startswith("/") or "{" in path or ".." in path: raise ValueError(f"not a path of a file: {path!r}")
        with open(disk_path, "rb") as f: self.files.append(_File(path, f.read(), _kind(path)))

    # The server of the site, not yet serving: for tests, or to run it on a thread of its own
    def build(self, port: int = 8000, host: str = "127.0.0.1") -> http.Server:
        sheet = stylesheet(self.theme)
        css = f"/_kit/{hashlib.sha256(sheet.encode()).hexdigest()[:16]}.css"
        server = http.Server(host, port, max_body=self.max_body)
        own = self.origin if self.origin else f"http://localhost:{server.port}"
        https = own.startswith("https://")
        hosts: list[str] = [] if self.origin else [f"localhost:{server.port}", f"127.0.0.1:{server.port}", f"[::1]:{server.port}"]
        site = _Site(self.secret, own, https, self.subdomains, css, self.language, self.compress, "__Host-kit" if https else "kit", hosts)
        _add_sheet(server, site, sheet)
        server.post("/_kit/theme", lambda req: _posted(site, _theme, None, req))
        for r in self.routes: _add_route(server, site, r)
        for f in self.files: _add_file(server, site, f)
        server.on_error(lambda req, status, reason: _plain(site, status, f"{status} {http.reason_phrase(status)}"))
        return server

    def serve(self, port: int = 8000, host: str = "127.0.0.1"):
        server = self.build(port, host)
        print(f"serving on http://{host}:{server.port}")
        server.serve_forever()
