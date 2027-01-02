import gzip, http, re, secrets
from web.app import App, Ctx
from web.theme import theme
from web.ui import navbar, hero, button, Nav, content, card, dialog, copy_button
from web.forms import Form, Field, Kind, State, form, theme_toggle

def signup() -> Form: return Form("/signup", [Field("email", "Email", Kind.EMAIL), Field("password", "Password", Kind.PASSWORD, low=12)])

def home(ctx: Ctx): return ctx.page("Home", navbar("Acme", [Nav("Home", "/")], actions=theme_toggle(ctx)), hero(ctx.query("t", "Hello"), "A page", button("Sign up", "/signup")))
def plain(ctx: Ctx): return ctx.page("Plain", card("no script here"))
def opens(ctx: Ctx): return ctx.page("Opens", button("Open", opens="d"), dialog("d", "Title", "Body"))
def boom(ctx: Ctx):
    if ctx.query("x", "") == "": raise ValueError("secret-password-1234")
    return ctx.page("x")
def view(ctx: Ctx, st: State): return ctx.page("Sign up", content(card(form(signup(), st), title="Create")))
def submit(ctx: Ctx, st: State) -> str: return "/"

def build() -> http.Server:
    app = App(theme(), secrets.token_bytes(32))
    app.get("/", home)
    app.get("/plain", plain)
    app.get("/opens", opens)
    app.get("/boom", boom)
    app.form(signup(), view, submit)
    return app.build(0)

def serve(s: http.Server): s.serve_forever()

def token_of(page: str) -> str:
    m = re.search(r'name="_token" value="([^"]+)"', page)
    return m.group(1) if m else ""

test "every answer carries the protection, the sheet is kept, a page without a script allows none":
    s = build()
    t = spawn serve(s)
    u = s.url
    r = http.get(u + "/")
    assert r.status == 200 and r.headers["X-Content-Type-Options"] == "nosniff" and r.headers["X-Frame-Options"] == "DENY" and r.headers["Cache-Control"] == "no-store"
    csp = r.headers["Content-Security-Policy"]
    assert "default-src 'none'" in csp and "script-src 'none'" in csp and "style-src-attr 'none'" in csp and "<script" not in r.text
    css = re.search(r'href="(/_kit/[0-9a-f]{16}\.css)"', r.text).group(1)
    c = http.get(u + css)
    assert c.status == 200 and "immutable" in c.headers["Cache-Control"] and c.headers["Content-Type"].startswith("text/css") and ".kit-btn" in c.text
    assert "Content-Security-Policy" in c.headers
    o = http.get(u + "/opens")
    assert "<script>" in o.text and "script-src 'sha256-" in o.headers["Content-Security-Policy"]
    assert http.get(u + "/plain").headers["Content-Security-Policy"].count("script-src 'none'") == 1
    missing = http.get(u + "/nope")
    assert missing.status == 404 and "Content-Security-Policy" in missing.headers and "nope" not in missing.text
    broken = http.get(u + "/boom")
    assert broken.status == 500 and "secret-password" not in broken.text and "Content-Security-Policy" in broken.headers
    x = http.get(u + "/", params={"t": "<img src=x onerror=alert(1)>"}).text
    assert "<img src=x" not in x and "&lt;img" in x
    s.close()
    t.join()

test "a form is taken only from the page of this visitor":
    s = build()
    t = spawn serve(s)
    u = s.url
    first = http.get(u + "/signup")
    who = first.headers.get("Set-Cookie").split(";")[0]
    assert who.startswith("kit=") and "HttpOnly" in first.headers.get("Set-Cookie") and "SameSite=Lax" in first.headers.get("Set-Cookie")
    token = token_of(first.text)
    head = {"Cookie": who, "Sec-Fetch-Site": "same-origin"}
    good = {"_token": token, "email": "a@b.co", "password": "a long password"}
    r = http.request("POST", u + "/signup", data=good, headers=head, allow_redirects=False)
    assert r.status == 303 and r.headers["Location"] == "/", r.status
    for what, data, headers in [("no token", {"email": "a@b.co"}, head), ("no cookie", good, {"Sec-Fetch-Site": "same-origin"}), ("other site", good, {"Cookie": who, "Sec-Fetch-Site": "cross-site"}),
                                ("no origin", good, {"Cookie": who}), ("evil origin", good, {"Cookie": who, "Origin": "http://evil.test"}),
                                ("another visitor", good, {"Cookie": "kit=" + "a" * 32, "Sec-Fetch-Site": "same-origin"})]:
        r = http.request("POST", u + "/signup", data=data, headers=headers, allow_redirects=False)
        assert r.status == 403 and "Content-Security-Policy" in r.headers, what
    r = http.post(u + "/signup", data={"_token": token, "email": "nope", "password": "x"}, headers=head)
    assert r.status == 422 and "Not an email" in r.text and "At least 12" in r.text and "x\" " not in r.text
    r = http.post(u + "/signup", data="&".join([f"a{i}=1" for i in range(1100)]), headers={"Cookie": who, "Sec-Fetch-Site": "same-origin", "Content-Type": "application/x-www-form-urlencoded"})
    assert r.status == 413, r.status
    r = http.post(u + "/signup", data={"_token": token, "email": "a\0@b.co"}, headers=head)
    assert r.status == 400, r.status
    old = http.request("POST", u + "/signup", data=good, headers={"Cookie": who, "Origin": u}, allow_redirects=False)
    assert old.status == 303                       # an older browser, without Sec-Fetch-Site
    s.close()
    t.join()

test "the choice of light or dark is kept in a cookie":
    s = build()
    t = spawn serve(s)
    u = s.url
    page = http.get(u + "/")
    who = page.headers.get("Set-Cookie").split(";")[0]
    token = token_of(page.text)
    r = http.request("POST", u + "/_kit/theme", data={"_token": token, "back": "/plain", "mode": "dark"}, headers={"Cookie": who, "Sec-Fetch-Site": "same-origin"}, allow_redirects=False)
    assert r.status == 303 and r.headers["Location"] == "/plain" and r.headers.get("Set-Cookie").startswith("kit-mode=dark")
    r = http.request("POST", u + "/_kit/theme", data={"_token": token, "back": "//evil.test", "mode": "light"}, headers={"Cookie": who + "; kit-mode=dark", "Sec-Fetch-Site": "same-origin"}, allow_redirects=False)
    assert r.headers["Location"] == "/" and r.headers.get("Set-Cookie").startswith("kit-mode=light")
    assert 'class="kit-dark"' in http.get(u + "/", headers={"Cookie": "kit-mode=dark"}).text
    s.close()
    t.join()
