from web.forms import Form, Field, Kind, State, validate, form, field
from web.data import cell, num, mark, table, data_table
from web.core import Html

def spec() -> Form:
    return Form("/signup", [Field("name", "Name", low=2), Field("email", "Email", Kind.EMAIL), Field("password", "Password", Kind.PASSWORD, low=12),
                            Field("plan", "Plan", Kind.SELECT, options=["Free", "Team"]), Field("age", "Age", Kind.NUMBER, low=18, high=99),
                            Field("born", "Born", Kind.DATE, required=False), Field("news", "News", Kind.SWITCH, required=False),
                            Field("size", "Size", Kind.RADIOS, options=["S", "M"], required=False), Field("about", "About", Kind.AREA, required=False, high=10)])

struct Req:
    path: str
    query: dict[str, str]
struct Ctx:
    req: Req
    q: dict[str, str]
    def query(self, name: str) -> str: return self.q.get(name, "")

test "what is valid and what is not":
    good = {"name": "Ali", "email": "a@b.co", "password": "long enough password", "plan": "Team", "age": "30", "born": "2000-02-29", "news": "on", "size": "M", "extra": "dropped"}
    st = validate(spec(), good)
    assert st.ok(), st.errors
    assert "extra" not in st.values and st.get("name") == "Ali"
    bad = {"name": "A", "email": "a@b", "password": "short", "plan": "Pro", "age": "17", "born": "2001-02-29", "news": "yes", "size": "XL", "about": "x" * 11}
    st = validate(spec(), bad)
    for name in ["name", "email", "password", "plan", "age", "born", "news", "size", "about"]: assert name in st.errors, name
    for n in ["nan", "inf", "-inf", "1e999", "abc", "9" * 400]: assert "age" in validate(spec(), {"age": n}).errors, n
    assert "name" in validate(spec(), {"name": "a\0b"}).errors and "name" in validate(spec(), {}).errors

test "the form is written with escaped values and no password comes back":
    st = validate(spec(), {"name": "\"><script>alert(1)</script>", "password": "secret secret secret", "about": "</textarea><script>"})
    st.token = "tok\"en"
    s = form(spec(), st).markup
    assert "<script>" not in s and "secret secret" not in s and "</textarea><script>" not in s and 'value="tok&quot;en"' in s
    assert s.count("<input") >= 6 and "aria-invalid" in s and "novalidate" in s and "style=" not in s
    assert "&lt;img" not in field(spec(), State({}, {}, ""), "name").markup

test "a form that could not work stops the program":
    for bad in [Form("//evil", [Field("a", "A")]), Form("/x?y", [Field("a", "A")]), Form("/x", [Field("a b", "A")]), Form("/x", [Field("_token", "A")]),
                Form("/x", [Field("a", "A"), Field("a", "A")]), Form("/x", [Field("a", "A", Kind.SELECT)])]:
        try:
            form(bad, State({}, {}, ""))
            assert False, bad.action
        except ValueError: pass

test "tables sort numbers as numbers and texts as texts, and keep to their size":
    rows = [[cell("b"), num(10.0), mark(Html("<b>x</b>"))], [cell("A"), num(9.0), mark(Html("y"))], [cell("c<"), num(2.5), mark(Html("z"))]]
    head = ["Name", "Total", "Note"]
    s = data_table(Ctx(Req("/orders", {"sort": "1"}), {"sort": "1"}), head, rows).markup
    assert s.index(">2.50<") < s.index(">9<") < s.index(">10<")
    s = data_table(Ctx(Req("/orders", {"sort": "0", "dir": "desc"}), {"sort": "0", "dir": "desc"}), head, rows).markup
    assert s.index(">c&lt;<") < s.index(">b<") < s.index(">A<") and "<b>x</b>" in s
    s = data_table(Ctx(Req("/orders", {"sort": "7x", "page": "999"}), {"sort": "7x", "page": "999"}), head, rows, size=2).markup
    assert "page=2" in s and s.count("<tr>") == 2
    assert "&lt;x&gt;" in table(["<x>"], [["<x>"]], caption="<x>").markup
    for bad in [lambda: table(["a"], [["1", "2"]]), lambda: table(["a"], [["1"]] * 1001)]:
        try:
            bad()
            assert False
        except ValueError: pass
