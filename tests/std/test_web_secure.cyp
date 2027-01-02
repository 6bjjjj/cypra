import json
from web.secure import *

test "addresses of other schemes are refused":
    for bad in ["javascript:alert(1)", "JavaScript:alert(1)", " javascript:alert(1)", "java\tscript:alert(1)", "java\nscript:alert(1)", "\x01javascript:alert(1)",
                "data:text/html,<script>", "vbscript:x", "file:///etc/passwd", "\\\\evil.com", "/\\evil.com", ""]:
        assert safe_url(bad) == "#", bad
    assert safe_url("//evil.test/x") == "#"
    assert safe_url("/a b") == "/a%20b" and safe_url(" /a ") == "/a"
    for good in ["/a/b?x=javascript:1", "https://x.test/a", "mailto:a@b.test", "page.html#part", "#top", "?q=a:b"]:
        assert safe_url(good) == good, good

test "a redirect stays on the site":
    for bad in ["//evil.com", "https://evil.com", "/\\evil.com", "evil.com", "javascript:x", "/a\r\nSet-Cookie: x=1"]: assert local_path(bad) == "/", bad
    assert local_path("/notes?lang=en") == "/notes?lang=en"

test "values of styles cannot end a rule or load anything":
    for bad in ["1;background:url(//evil)", "red}body{display:none", "url(x)", "URL (x)", "image-set(x)", "src(x)", "expression(alert(1))", "a\\62", "'x'", "1</style>", "red/*", "//x", "@import x"]:
        assert safe_css(bad) == "", bad
    for good in ["12px", "50%", "#1d6b66", "rgb(0 0 0 / 50%)", "calc(100% - 8px)", "-3em", "var(--ink)", "calc(2 * (3px + 1em))", "linear-gradient(90deg, #000, #fff)"]: assert safe_css(good) == good, good

test "json inside a script cannot end it":
    s = json_for_script({"a": "</script><script>alert(1)</script>", "b": "\u2028"})
    assert "<" not in s and ">" not in s and "\u2028" not in s and json.loads(s)["a"] == "</script><script>alert(1)</script>"

test "the policy allows no script written into a page":
    h = security_headers({"img-src": "https://i.test"})
    csp = h["Content-Security-Policy"]
    assert "default-src 'none';" in csp and "script-src 'self';" in csp and "img-src 'self' https://i.test;" in csp and "'unsafe-" not in csp
    assert "style-src-attr 'none';" in csp and "script-src 'none';" in security_headers(script="'none'")["Content-Security-Policy"]
    try:
        security_headers(script="*")
        assert False
    except ValueError: pass
    try:
        security_headers({"img-src": "x; script-src *"})
        assert False
    except ValueError: pass

test "cookies, colours and forged forms":
    secret = b"server secret of 32 bytes, at least"
    assert cookies("a=1; b=2; a=3") == {"a": "1", "b": "2"}
    assert cookie("id", "abc-_123", 60) == "id=abc-_123; Path=/; SameSite=Lax; Max-Age=60; Secure; HttpOnly"
    for bad in [("a b", "x"), ("a", "x;y"), ("a", "x\r\n")]:
        try:
            cookie(*bad)
            assert False, bad
        except ValueError: pass
    assert hex_color("#1D6b66") == "#1d6b66"
    for bad in ["red", "#12345", "#1234567", "#12345g", "#123;x}"]:
        try:
            hex_color(bad)
            assert False, bad
        except ValueError: pass
    who = new_token()
    good = form_token(secret, who)
    assert form_token(secret, who) != good                                 # masked anew every time
    own = "https://shop.test"
    assert refused(secret, who, good, "same-origin") == "" and refused(secret, who, good, origin=own, own=own) == ""
    assert refused(secret, who, good) != "" and refused(secret, who, good, origin="null", own=own) != "" and refused(secret, who, good, "cross-site") != ""
    assert refused(secret, who, good, origin="https://evil.test", own=own) != ""
    flipped = ("A" if good[0] != "A" else "B") + good[1:]
    for bad in [flipped, "0" * 88, "", "x" * 500, "é", form_token(secret, new_token()), form_token(b"another secret of 32 bytes or more!", who)]:
        assert refused(secret, who, bad, "same-origin") != "", bad[:20]
    assert refused(secret, "", good, "same-origin") != ""
