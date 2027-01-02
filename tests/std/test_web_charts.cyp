from web import charts
from web.icons import icon, names, paths

test "round numbers hold what is shown":
    assert charts._ticks(0.0, 97.0) == [0.0, 25.0, 50.0, 75.0, 100.0]
    assert charts._ticks(-3.0, 8.0)[0] <= -3.0 and charts._ticks(-3.0, 8.0)[-1] >= 8.0
    assert charts._ticks(5.0, 5.0)[0] <= 5.0 <= charts._ticks(5.0, 5.0)[-1]

test "charts escape their names, use no style attribute and refuse what cannot be shown":
    s = charts.bars(['<a>"', "b"], [3.0, -2.0], unit="<u>").markup
    assert "<a>" not in s and "&lt;a&gt;&quot;" in s and "<u>" not in s and 'class="kit-bar kit-f1 kit-d1 kit-down"' in s
    two = charts.lines(["x", "y"], {"<i>": [1.0, 2.0], "z": [2.0, 1.0]}).markup
    assert "<i>" not in two and "kit-legend" in two and 'class="kit-sr"' in two
    ring = charts.donut(["a", "b"], [1.0, 3.0]).markup
    assert "kit-ring" in ring and "75%" in ring
    for c in [s, two, ring, charts.sparkline([1.0, 2.0]).markup]: assert "style=" not in c      # the policy of the pages forbids it
    many = [1.0] * 1001
    for bad in [lambda: charts.bars(["a"], [float("nan")]), lambda: charts.bars(["a"], []), lambda: charts.donut(["a"], [-1.0]),
                lambda: charts.lines(["a"], {"x": [1.0, 2.0]}), lambda: charts.bars(["x"] * 1001, many)]:
        try:
            bad()
            assert False
        except ValueError: pass

test "every drawing has paths made of path commands":
    for n in names():
        for p in paths(n): assert p[0] == "M" and all(c in "MmLlHhVvAaCcSsQqTtZz0123456789.- " for c in p), n
    try:
        icon("nothing")
        assert False
    except ValueError: pass
    assert 'aria-label="&lt;b&gt;"' in icon("check", label="<b>").markup
