# Each test is a fault that the second review of the kit found
import http, re, secrets
from web.core import Html, attr, el, node, classes
from web.ui import button, section, card, image, avatar, feature, progress, link, stat, text, content
from web.forms import Form, Field, Kind, State, form, field, validate, theme_toggle, filled, check
from web.data import cell, num, table, data_table
from web.charts import bars, lines, donut, sparkline
from web.secure import safe_url, local_path, security_headers
from web.app import App, Ctx
from web.theme import theme, stylesheet

struct Req:
    path: str
    query: dict[str, str]
struct Fake:
    req: Req
    def query(self, name: str) -> str: return self.req.query.get(name, "")

def raises(f) -> bool:
    try: f()
    except ValueError: return True
    return False

test "a component of a program is as safe as those of the kit":
    for name in ["onclick", "ONLOAD", "style", "srcdoc", "x onclick=alert(1) y", 'a"', "a>", "", "é"]: assert raises(lambda: attr(name, "v")), name
    for tag in ["script", "iframe", "img src=x onerror=alert(1)", "style", "", "b/"]: assert raises(lambda: el(tag, "", node("x"))), tag
    assert el("span", 'a"><script>', node("x")).markup == '<span class="a&quot;&gt;&lt;script&gt;">x</span>'
    assert el("a", "", node("x"), attr("href", "javascript:alert(1)")).markup == '<a href="#">x</a>'
    assert el("a", "", node("x"), attr("href", safe_url("whatsapp://send?text=a b", ["whatsapp"])) + attr("viewBox", "0 0 1 1")).markup == '<a href="whatsapp://send?text=a%20b" viewBox="0 0 1 1">x</a>'
    for bad in ["JavaScript:x", " javascript:x", "data:text/html,x", "//evil.test", "java\tscript:x"]: assert attr("src", bad).markup == ' src="#"', bad
    assert el("a", classes("b", ""), node("<"), attr("href", "/x") + attr("data-n", '"')).markup == '<a class="b" href="/x" data-n="&quot;">&lt;</a>'

test "a table of any length has pages, and its size is what was asked for":
    rows = [[cell(f"n{i}"), num(float(i))] for i in range(2500)]
    s = data_table(Fake(Req("/t", {"page": "13"})), ["N", "V"], rows, size=200).markup
    assert s.count("<tr>") == 101 and ">n2499<" in s and ">n2399<" not in s
    # the head of a column of numbers stands above them
    assert '<th scope="col" class="kit-num">' in data_table(Fake(Req("/t", {})), ["N", "V"], [[cell("a"), num(1.0)]]).markup
    assert data_table(Fake(Req("/t", {})), ["N", "V"], rows, size=0).markup.count("<tr>") == 2 and raises(lambda: table(["a"], [["1"]] * 1001))

test "charts of nothing are empty, not an error":
    assert "no values yet" in bars([], []).markup and "no values yet" in lines([], {}).markup and "no values yet" in lines([], {"a": []}).markup and "no values yet" in sparkline([]).markup
    d = donut(["a", "b"], [0.0, 0.0]).markup
    assert "kit-none" in d and d.count("<b>0%</b>") == 2 and "NaN" not in d and "nan" not in d
    assert "kit-none" in donut([], []).markup and raises(lambda: bars(["a"], [])) and raises(lambda: donut(["a"], [-1.0]))
    assert "from 1 to 3, lowest 1, highest 5" in sparkline([1.0, 5.0, 3.0]).markup

test "links to a section find it, a space in an address stays one, a picture from elsewhere shows its words":
    assert 'id="prices"' in section("x", id="prices").markup and raises(lambda: section("x", id="main")) and raises(lambda: section("x", id="kit-main"))
    assert safe_url("/my file.pdf") == "/my%20file.pdf" and local_path("/a b") == "/a%20b" and safe_url("java script:x") == "#" and safe_url("/a\tb") == "#"
    s = image("https://x.test/a.png", "A <cat>", 10, 10).markup
    assert "<img" not in s and "A &lt;cat&gt;" in s
    assert "<img" not in avatar("Ali", "https://x.test/a.png").markup and "<img" in avatar("Ali", "/a.png").markup
    assert "<p class=\"kit-ink-soft\">only a note</p>" in card("x", note="only a note").markup and "<h3" not in card("x", note="n").markup
    assert '<h2 class="kit-h3">' in feature("check", "T", "b", level=2).markup and raises(lambda: progress(float("nan"), "p")) and raises(lambda: progress(1.0, "p", max=0.0))
    assert "overflow-wrap:break-word" in stylesheet(theme())

test "what a form takes":
    f = Form("/x", [Field("mail", "Mail", Kind.EMAIL), Field("name", "Name"), Field("size", "Size", Kind.SELECT, options=["S ", "M"], required=False), Field("note", "Note", Kind.AREA, required=False)])
    for bad in ["a@b.co?bcc=x@y.z", "a@b.co&x", "a@b%20.co", "a@-b.co", "a@b=.co", "a\u202eb@c.de", "a b@c.de"]: assert "mail" in validate(f, {"mail": bad, "name": "x"}).errors, bad
    for good in ["a@b.co", "a.b+c@mail.example.org", "a@bücher.example"]: assert "mail" not in validate(f, {"mail": good, "name": "x"}).errors, good
    for bad in ["a\u2028b", "a\u0085b", "a\u009bb"]: assert "name" in validate(f, {"mail": "a@b.co", "name": bad}).errors
    st = validate(f, {"mail": "a@b.co", "name": "مرحبا", "size": "S ", "note": "\r\nfirst"})
    assert st.ok() and st.get("size") == "S " and st.get("note") == "\nfirst", st.errors
    assert ">\n\nfirst</textarea>" in field(f, st, "note").markup and '<option value="">Choose one</option>' in field(f, st, "size").markup
    assert "note" not in validate(f, {"mail": "a@b.co", "name": "x", "note": "a\u2028b\x85c"}).errors and "mail" not in validate(f, {"mail": "a@उदाहरण.भारत", "name": "x"}).errors
    assert field(Form("/x", [Field("a", "A", Kind.SELECT, required=False, options=["", "B"])]), State({}, {}, ""), "a").markup.count("<option") == 2
    st.fail("total", "Too <much>")
    assert "Too &lt;much&gt;" in form(f, st).markup

test "where a form with a part in its path goes":
    assert filled("/notes/{id}/edit", {"id": "7 b/c?"}) == "/notes/7%20b%2Fc%3F/edit" and filled("/f/{rest...}", {"rest": "a/b c"}) == "/f/a/b%20c" and filled("/notes/{id}", {"x": "7"}) == "" and filled("/a", {}) == ""
    f = Form("/notes/{id}", [Field("t", "T")])
    assert raises(lambda: form(f, State({}, {}, ""))) and 'action="/notes/7"' in form(f, State({}, {}, "", "/notes/7")).markup

test "https is asked for this name alone, unless the program says more":
    assert security_headers(https=True)["Strict-Transport-Security"] == "max-age=63072000" and "includeSubDomains" in security_headers(https=True, subdomains=True)["Strict-Transport-Security"]

def spec() -> Form: return Form("/notes/{id}", [Field("t", "T", high=20)])
def view(ctx: Ctx, st: State): return ctx.page("Note", content(form(spec(), st), theme_toggle(ctx)))
def submit(ctx: Ctx, st: State) -> str: return f"/done?id={ctx.param('id')}"
def run(s: http.Server): s.serve_forever()

test "the server: a path with parts, two first pages at once, the way back, odd bytes":
    app = App(theme(), secrets.token_bytes(32))
    app.form(spec(), view, submit)
    s = app.build(0)
    t = spawn run(s)
    u = s.url
    one = http.get(u + "/notes/7?sort=1&q=a+b")
    who = one.headers.get("Set-Cookie").split(";")[0]
    token = re.search(r'name="_token" value="([^"]+)"', one.text).group(1)
    assert 'action="/notes/7"' in one.text and 'name="back" value="/notes/7?sort=1&amp;q=a+b"' in one.text
    head = {"Cookie": who, "Sec-Fetch-Site": "same-origin", "Content-Type": "application/x-www-form-urlencoded"}
    r = http.request("POST", u + "/notes/7", data=f"_token={token}&t=hello", headers=head, allow_redirects=False)
    assert r.status == 303 and r.headers["Location"] == "/done?id=7"
    two = http.get(u + "/notes/7")                                                # a second page at the same time: the browser keeps the cookie of the later one
    later = {"Cookie": two.headers.get("Set-Cookie").split(";")[0], "Sec-Fetch-Site": "same-origin", "Content-Type": "application/x-www-form-urlencoded"}
    r = http.request("POST", u + "/notes/7", data=f"_token={token}&t=typed+before", headers=later, allow_redirects=False)
    assert r.status == 403 and 'value="typed before"' in r.text and "send it again" in r.text
    again = re.search(r'name="_token" value="([^"]+)"', r.text).group(1)
    assert http.request("POST", u + "/notes/7", data=f"_token={again}&t=typed+before", headers=later, allow_redirects=False).status == 303
    for name in ["127.0.0.1", "localhost"]:                                       # an older browser says only Origin, with the name that the visitor wrote
        mine = f"http://{name}:{s.port}"
        for origin, want in [(mine, 303), ("http://localhost:1", 403), (mine + ".evil.example", 403), ("null", 403)]:
            r = http.request("POST", mine + "/notes/7", data=f"_token={token}&t=x", headers={"Cookie": who, "Origin": origin, "Content-Type": "application/x-www-form-urlencoded"}, allow_redirects=False)
            assert r.status == want, origin
    evil = {"Cookie": who, "Sec-Fetch-Site": "cross-site", "Content-Type": "application/x-www-form-urlencoded"}
    r = http.request("POST", u + "/notes/7", data="_token=x&t=typed", headers=evil, allow_redirects=False)
    assert r.status == 403 and "typed" not in r.text                              # another site gets nothing of it
    for odd in ["%-1", "%+5", "%", "%4", "100%"]: assert http.request("POST", u + "/notes/7", data=f"_token={token}&t={odd}", headers=head, allow_redirects=False).status == 303, odd
    r = http.request("POST", u + "/_kit/theme", data={"_token": token, "mode": "dark", "back": "/notes/7?sort=1&q=a+b"}, headers=head, allow_redirects=False)
    assert r.headers["Location"] == "/notes/7?sort=1&q=a+b"
    r = http.get(u + "/notes/a%2Fb%3F")
    assert 'action="/notes/a%2Fb%3F"' in r.text
    css = re.search(r'href="(/_kit/[0-9a-f]{16}\.css)"', one.text).group(1)
    for said, want in [("gzip;q=0", ""), ("*, gzip;q=0", ""), ("gzip;q=0, *", ""), ("br, gzip", "gzip"), ("identity, *;q=0", "")]:
        assert http.get(u + css, headers={"Accept-Encoding": said}).headers.get("Content-Encoding") == want, said
        assert http.get(u + "/notes/7", headers={"Accept-Encoding": said}).headers.get("Content-Encoding") == want, said
    s.close()
    t.join()
