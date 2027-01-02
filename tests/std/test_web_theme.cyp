import gzip
from web.theme import theme, stylesheet, contrast, Mode, Font
from web.core import Html

test "every theme reads, and one that would not stops the program":
    for brand in ["#1f6f5c", "#4f46e5", "#ffee55", "#000000", "#ffffff", "#c2185b"]:
        t = theme(brand=brand)
        for c in [t.light, t.dark]:
            assert contrast(c["brand-ink"], c["bg"]) >= 4.5 and contrast(c["brand-ink"], c["card"]) >= 4.5, brand
            assert contrast(c["on-brand"], c["brand"]) >= 4.5, brand
    assert contrast("#ffffff", "#000000") > 20.9
    for bad in [lambda: theme(brand="red"), lambda: theme(radius=99), lambda: theme(light={"ink": "#f0f0f0"}), lambda: theme(light={"nope": "#000000"}), lambda: theme(brand="#123;}")]:
        try:
            bad()
            assert False
        except ValueError: pass

test "the sheet is small and has no address in it":
    s = stylesheet(theme())
    assert "url(" not in s and "</" not in s and "@import" not in s and s.count("{") == s.count("}")
    n = len(gzip.compress(s.encode(), 9, mtime=0))
    print(f"    sheet: {len(s)} bytes, {n} compressed")
    assert n < 16384
    assert "prefers-reduced-motion" in s and ":root.kit-dark" in s and "linear(0," in s
    assert ":root:not(.kit-light){" not in stylesheet(theme(mode=Mode.LIGHT)) and "@view-transition" not in stylesheet(theme(transitions=False))
