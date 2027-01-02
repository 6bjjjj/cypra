from web.core import Html, render, node, unsafe_trust_html, anchor, step, Tone, tone_name

struct Row:
    name: str

test "text is escaped, Html stays, lists join, none is nothing":
    assert render("<b>&\x27") == "&lt;b&gt;&amp;&#x27;"
    assert render((Html("<i>"), "a<", ["b", "c"], None, 3, 2.5)) == "<i>a&lt;bc32.5"
    assert node(Html("<x>")).markup == "<x>" and unsafe_trust_html("<y>").markup == "<y>"
    rows: list[str] = []
    assert render(rows) == "" and render([]) == "" and render(()) == "" and render((3,)) == "3"

test "ids and scales":
    assert anchor("menu-1") == "kit-menu-1" and step(3, 0, 12, "gap") == 3
    for bad in ["", "A", "a b", "a\"onclick=", "x" * 41]:
        try:
            anchor(bad)
            assert False, bad
        except ValueError: pass
    try:
        step(13, 0, 12, "gap")
        assert False
    except ValueError: pass
    assert tone_name(Tone.GOOD) == "good"
