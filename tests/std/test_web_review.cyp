# Each test is a fault that a review of the kit found
import gzip, http, net, re, secrets
from web.core import Html, render, anchor, Side, Tone
from web.ui import tooltip, button, fold, accordion, stat, avatar, breadcrumbs, Nav
from web.forms import Form, Field, Kind, State, field, validate
from web.data import cell, num, mark, data_table
from web.charts import bars, sparkline, lines
from web.motion import blur_words, typewriter, ticker
from web.secure import cookies, safe_css, safe_url, token_ok, form_token

struct Req:
    path: str
    query: dict[str, str]
struct Ctx:
    req: Req
    def query(self, name: str) -> str: return self.req.query.get(name, "")

def raises(f) -> bool:
    try: f()
    except ValueError: return True
    return False

test "a field name from data cannot become markup":
    bad = '"><meta http-equiv=refresh content="0;url=//evil.example"><i x="'
    assert raises(lambda: field(Form("/x", [Field(bad, "A")]), State({}, {}, ""), bad))
    s = field(Form("/x/y", [Field("email", "E")]), State({}, {}, ""), "email").markup
    assert 'id="kit-f-x-y-email"' in s

test "odd digits in the address are not numbers":
    rows = [[cell("a"), num(1.0)]]
    for v in ["²", "①", "1e3", "-1", "9999999999"]:
        data_table(Ctx(Req("/t", {"sort": v, "page": v, "dir": v})), ["N", "V"], rows)

test "pages of an unsorted table hold each row once, sorting keeps other parameters and the path":
    rows = [[cell(str(i)), num(float(i))] for i in [1042, 1041, 1040, 1039, 1038]]
    seen = ""
    for p in ["1", "2", "3"]:
        s = data_table(Ctx(Req("/users/Ali Hassan", {"page": p, "q": "x y"})), ["Id", "Total"], rows, size=2).markup
        seen += " ".join(re.findall(r"<td[^>]*>(10\d\d)</td>", s)) + " "
        assert "sort=" not in s.split("</thead>")[1], "the links of the pages of an unsorted table"
        assert "/users/Ali%20Hassan?q=x+y" in s
    assert seen.split() == ["1042", "1041", "1040", "1039", "1038"], seen

test "numbers sort as numbers beside a dash, and a column of badges has no sort link":
    rows = [[num(-5.0), mark(Html("<b>a</b>"))], [cell("-"), mark(Html("<b>b</b>"))], [num(1210.0), mark(Html("<b>c</b>"))], [num(9.0), mark(Html("<b>d</b>"))]]
    s = data_table(Ctx(Req("/t", {"sort": "0"})), ["N", "B"], rows).markup
    body = s.split("</thead>")[1]
    assert body.index(">-5<") < body.index(">9<") < body.index(">1,210<") < body.index(">-<")
    assert s.count('class="kit-sort"') == 1

test "numbers from a form are whole, line ends do not reach a name, an area counts a line end once":
    f = Form("/x", [Field("age", "Age", Kind.NUMBER, low=0, high=200), Field("name", "Name"), Field("note", "Note", Kind.AREA, high=10)])
    for bad in ["30.5", "1e1", "1_0", "+3", " ", "0x10", "١٢"]: assert "age" in validate(f, {"age": bad}).errors, bad
    st = validate(f, {"age": "30", "name": "Bob\r\nBcc: x@y.z", "note": "a\r\nb\r\nc\r\nd\r\ne"})
    assert "age" not in st.errors and "name" in st.errors and "note" not in st.errors and st.get("note") == "a\nb\nc\nd\ne"
    assert "note" in validate(f, {"note": " \r\n "}).errors
    assert 'autocomplete="new-password"' in field(Form("/x", [Field("p", "P", Kind.PASSWORD, auto="new-password")]), State({}, {}, ""), "p").markup

test "large and tiny chart values draw":
    bars(["a"], [1e19])
    sparkline([1e17, 1e17])
    sparkline([0.0, 0.0])
    lines(["a", "b"], {"x": [0.001, 0.004]})
    assert ">0.002<" in lines(["a", "b"], {"x": [0.0, 0.004]}).markup
    assert num(1e19).text == "1e+19"
    assert raises(lambda: bars(["a", "b"], [1e308, -1e308])) and raises(lambda: num(float("nan"), "n/a")) and raises(lambda: bars(["a"], [1.0], colour=7))

test "parts of the kit are page parts":
    s = accordion(fold("Q", "<i>"), [fold("R", "x")]).markup
    assert "Fold(" not in s and "<i>" not in s and s.count("<details") == 2
    assert 'role="tooltip"' in tooltip(button("Delete", "/del"), "Removes").markup and "tabindex" not in tooltip(button("Delete", "/del"), "Removes").markup
    assert 'aria-label="Ali"' in avatar("Ali").markup and 'aria-current="page"' in breadcrumbs([Nav("a", "/a"), Nav("b", "/b")]).markup
    assert "kit-tone-good" in stat("Refunds", "1", change="-2%", good=Side.DOWN).markup and "kit-tone-bad" in stat("Sales", "1", change="-2%").markup
    assert raises(lambda: anchor("main")) and raises(lambda: anchor("nav-menu"))

test "a long text is not made many times larger, and digits are read as one number":
    big = "word " * 20000
    assert len(blur_words(big).markup) < len(big) * 3 and len(typewriter("مرحبا " * 20000).markup) < 20000 * 6 * 3
    assert '<span class="kit-sr">-1,234</span>' in ticker(-1234).markup
    assert "kit-letter kit-k" in typewriter("I ❤️ Cypra").markup

test "cookies, addresses, styles and tokens are taken strictly":
    assert cookies("\u2000__Host-kit=ATTACKER; __Host-kit=REAL")["__Host-kit"] == "REAL"
    assert safe_url("/a\\b") == "#" and safe_url("https://x.test/?q=a\\b") == "#"
    for bad in ["(", "calc(", "var(--x", "a)", ")("]: assert safe_css(bad) == "", bad
    secret = b"secret of thirty two bytes, at least"
    t = form_token(secret, "v")
    assert token_ok(secret, "v", t) and not token_ok(secret, "v", t + "!!!!") and not token_ok(secret, "v", t[:-2]) and not token_ok(secret, "v", t + " ")

def run(s: http.Server): s.serve_forever()

test "the server refuses wrong origins, names and bytes, and keeps its headers on every answer":
    from web.app import App, Ctx as Page
    from web.theme import theme
    from web.ui import navbar, content, card
    from web.motion import scroll_progress
    from web.forms import form
    for origin in ["http://localhost.evil.example", "http://127.0.0.1.evil.example", "http://localhost@evil.example", "http://evil.example", "https://a.example/x", "ftp://x"]:
        assert raises(lambda: App(theme(), secrets.token_bytes(32), origin=origin)), origin
    for origin in ["http://localhost", "http://localhost:8000", "http://127.0.0.1:1", "https://shop.example"]: App(theme(), secrets.token_bytes(32), origin=origin)
    def spec() -> Form: return Form("/f", [Field("name", "Name")])
    def view(ctx: Page, st: State): return ctx.page("F", content(card(form(spec(), st))))
    def submit(ctx: Page, st: State) -> str: return "/done"
    def home(ctx: Page): return ctx.page("H", scroll_progress(), (navbar("Acme"), card("body")))
    def own(ctx: Page):
        r = http.text("mine")
        r.headers["Content-Security-Policy"] = "default-src 'self'"
        return r
    app = App(theme(), secrets.token_bytes(32))
    app.get("/", home)
    app.get("/own", own)
    app.form(spec(), view, submit)
    s = app.build(0)
    t = spawn run(s)
    u = s.url
    page = http.get(u + "/").text
    assert page.index('<header class="kit-nav') < page.index("<main") and 'class="kit-scroll' in page.split("<main")[1]
    r = http.get(u + "/own")
    assert r.headers["Content-Security-Policy"] == "default-src 'self'" and r.headers["X-Frame-Options"] == "DENY" and r.headers["X-Content-Type-Options"] == "nosniff"
    with net.connect("127.0.0.1", s.port, timeout=20) as c:                      # the client of http writes its own Host first, so this one is sent by hand
        c.send_text("GET / HTTP/1.1\r\nHost: evil.example\r\nConnection: close\r\n\r\n")
        assert c.read_all().decode().startswith("HTTP/1.1 400 ")
    first = http.get(u + "/f")
    who = first.headers.get("Set-Cookie").split(";")[0]
    token = re.search(r'name="_token" value="([^"]+)"', first.text).group(1)
    head = {"Cookie": who, "Sec-Fetch-Site": "same-origin", "Content-Type": "application/x-www-form-urlencoded"}
    assert http.post(u + "/f", data=f"_token={token}&name=%FF%FE", headers=head).status == 400
    assert http.post(u + "/f", data=f"_token={token}&name=a&_token=x", headers=head).status in [403, 303]
    bad = http.post(u + "/f", data=f"_token={token}&name=", headers=head)
    assert bad.status == 422 and bad.reason == "Unprocessable Content"
    css = re.search(r'href="(/_kit/[0-9a-f]{16}\.css)"', page).group(1)
    assert http.get(u + "/", headers={"Accept-Encoding": "gzip;q=0"}).headers.get("Content-Encoding") == ""
    assert http.get(u + css, headers={"Accept-Encoding": "identity"}).headers.get("Content-Encoding") == ""
    s.close()
    t.join()
