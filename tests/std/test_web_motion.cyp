from web.core import Side, Size, Tone, Html
from web.motion import *
from web import _kitjs as kitjs

test "movement wraps parts and escapes texts":
    parts = [enter("<a>", delay=2), reveal("x", side=Side.START), stagger("a", "b", cols=2), parallax("x", depth=4), scroll_progress(), lift("x"), shine("x"), border_beam("x"),
             draw("x"), shared("x", slot=12), marquee("a", "<bb>", speed=Size.L, reverse=True), gradient_text("<g>"), blur_words("one <two> three"), typewriter("hi <x>"),
             typewriter("مرحبا بكم"), ticker(-1234567, prefix="$", suffix="+"), spotlight("x"), tilt("x"), magnetic("x")]
    s = "".join([p.markup for p in parts])
    for bad in ["<a>", "<bb>", "<g>", "<two>", "<x>", "style=", "<script"]: assert bad not in s, bad
    t = ticker(-1234567).markup
    assert t.count("kit-digit") == 7 and t.count("kit-sep") == 2 and '<span class="kit-sr">-1,234,567</span>' in t
    assert "kit-letter" in typewriter("مرحبا").markup and typewriter("مرحبا").markup.count('class="kit-letter') == 1
    assert typewriter("a" * 100).markup.count("kit-letter") == 80
    for bad in [lambda: enter("x", delay=12), lambda: shared("x", slot=0), lambda: stagger("a", cols=7)]:
        try:
            bad()
            assert False
        except ValueError: pass

test "the script makes no markup, loads nothing and keeps nothing":
    for word in ["innerHTML", "outerHTML", "insertAdjacentHTML", "document.write", "eval(", "Function(", "fetch(", "XMLHttpRequest", "localStorage", "sessionStorage", "document.cookie", "import(", "</script"]:
        assert word not in kitjs.SCRIPT, word
    assert kitjs.SOURCE.startswith("'sha256-") and len(kitjs.HASH) == 44
    assert kitjs.needed('<b data-kit="copy">') and not kitjs.needed("<b>data-kit</b>")
