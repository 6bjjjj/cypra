# Charts as SVG, drawn on the server: nothing runs in the browser and no chart library is sent to it. They move with CSS alone (see _CSS below) and take their
# colours from the theme (--kit-c1 ... --kit-c6). Every mark has a <title> (shown on hover) and the whole chart a text for screen readers.
#
#     bars(["Jan", "Feb"], [12, 30], unit="k")        lines(["Mon", "Tue"], {"visits": [3, 9]})        donut(["Phone", "Desk"], [60, 40])
import math

from web.core import Html
from web.secure import escape as _esc

def _number(x: float) -> str:
    if abs(x) >= 1e15 or 0.0 < abs(x) < 0.01: return f"{x:.3g}"      # very large and very small ones keep their figures
    if x == math.floor(x): return f"{int(x):,}"
    return f"{x:,.2f}".rstrip("0").rstrip(".")

# Round numbers for the lines behind a chart: 0, 25, 50 ... that hold low..high
def _ticks(low: float, high: float, wanted: int = 4) -> list[float]:
    if not math.isfinite(high - low): raise ValueError("the values of a chart are too far apart to draw")
    if high - low <= max(abs(low), abs(high), 1e-6) * 1e-9: high = low + max(1.0, abs(low) * 1e-6)     # all the same, or nearly
    raw = (high - low) / wanted
    base = 10.0 ** math.floor(math.log10(raw))
    step = base * 10.0
    for m in [1.0, 2.0, 2.5, 5.0]:
        if base * m >= raw: step = base * m; break
    at = math.floor(low / step) * step
    out = [at]
    while at < high - step * 1e-9:
        at += step
        out.append(at)
    return out

_W = 640.0
_H = 300.0
_LEFT = 46.0
_RIGHT = 10.0
_TOP = 12.0
_BOTTOM = 30.0

def _step(i: int) -> int: return min(i, 11)                 # the class of a delay: kit-d0 ... kit-d11
def _colour(c: int):
    if not 1 <= c <= 6: raise ValueError(f"the colours of a theme are 1 to 6, not {c}")

_MOST = 1000                                            # points a chart shows; more would not be seen anyway

def _check(values: list[float]):
    if len(values) > _MOST: raise ValueError(f"a chart shows up to {_MOST} values, not {len(values)}")
    for v in values:
        if not math.isfinite(v): raise ValueError(f"a chart cannot show {v}")

# The frame: lines at round numbers, their names, and the names below
def _frame(labels: list[str], low: float, high: float) -> (str, float, float):
    ticks = _ticks(min(low, 0.0), max(high, 0.0))
    lo, hi = ticks[0], ticks[-1]
    plot = _H - _TOP - _BOTTOM
    out = ""
    for t in ticks:
        y = _TOP + plot * (hi - t) / (hi - lo)
        out += f'<line class="kit-gridline" x1="{_LEFT:g}" x2="{_W - _RIGHT:g}" y1="{y:.1f}" y2="{y:.1f}"/><text class="kit-tick" x="{_LEFT - 8:g}" y="{y + 4:.1f}" text-anchor="end">{_number(t)}</text>'
    wide = (_W - _LEFT - _RIGHT) / max(len(labels), 1)
    every = max(1, (len(labels) + 11) // 12)
    for i, name in enumerate(labels):
        if i % every == 0: out += f'<text class="kit-tick" x="{_LEFT + wide * (i + 0.5):.1f}" y="{_H - 10:g}" text-anchor="middle">{_esc(name)}</text>'
    return out, lo, hi

def _svg(body: str, said: str) -> str:
    return f'<svg class="kit-chart" viewBox="0 0 {_W:g} {_H:g}" role="img" aria-label="{_esc(said)}" preserveAspectRatio="xMidYMid meet">{body}</svg>'

# The numbers again as a table that only screen readers meet
def _table(head: list[str], rows: list[list[str]]) -> str:
    top = "".join([f"<th>{_esc(h)}</th>" for h in head])
    body = "".join(["<tr>" + "".join([f"<td>{_esc(c)}</td>" for c in r]) + "</tr>" for r in rows])
    return f'<div class="kit-sr"><table><thead><tr>{top}</tr></thead><tbody>{body}</tbody></table></div>'

def _said(kind: str, labels: list[str], values: list[float], unit: str) -> str:
    if not values: return f"{kind}: no values yet"
    return f"{kind}: " + ", ".join([f"{l} {_number(v)}{unit}" for l, v in zip(labels, values)])

# One bar for every label. The end away from zero is rounded; bars below zero go down.
def bars(labels: list[str], values: list[float], unit: str = "", colour: int = 1) -> Html:
    if len(labels) != len(values): raise ValueError(f"{len(labels)} labels and {len(values)} values")
    _colour(colour)
    _check(values)
    frame, lo, hi = _frame(labels, min(values) if values else 0.0, max(values) if values else 0.0)
    plot = _H - _TOP - _BOTTOM
    wide = (_W - _LEFT - _RIGHT) / max(len(values), 1)
    bar = min(wide * 0.62, 56.0)
    zero = _TOP + plot * hi / (hi - lo)
    out = frame
    for i, v in enumerate(values):
        x = _LEFT + wide * i + (wide - bar) / 2.0
        y = _TOP + plot * (hi - v) / (hi - lo)
        r = min(4.0, bar / 2.0, abs(y - zero))
        if v >= 0.0: d = f"M{x:.1f} {zero:.1f}V{y + r:.1f}Q{x:.1f} {y:.1f} {x + r:.1f} {y:.1f}H{x + bar - r:.1f}Q{x + bar:.1f} {y:.1f} {x + bar:.1f} {y + r:.1f}V{zero:.1f}Z"
        else: d = f"M{x:.1f} {zero:.1f}V{y - r:.1f}Q{x:.1f} {y:.1f} {x + r:.1f} {y:.1f}H{x + bar - r:.1f}Q{x + bar:.1f} {y:.1f} {x + bar:.1f} {y - r:.1f}V{zero:.1f}Z"
        out += f'<path class="kit-bar kit-f{colour} kit-d{_step(i)}{"" if v >= 0.0 else " kit-down"}" d="{d}"><title>{_esc(labels[i])}: {_number(v)}{_esc(unit)}</title></path>'
    return Html(f'<figure class="kit-figure">{_svg(out, _said("Bar chart", labels, values, unit))}{_table(["", unit or "value"], [[l, _number(v)] for l, v in zip(labels, values)])}</figure>')

# Lines over the same labels, one for every name in `series`. With `area` the field below the first one is filled.
def lines(labels: list[str], series: dict[str, list[float]], unit: str = "", area: bool = False) -> Html:
    if len(series) > 6: raise ValueError("more than 6 lines cannot be told apart")
    for name, values in series.items():
        if len(values) != len(labels): raise ValueError(f"{name!r} has {len(values)} values for {len(labels)} labels")
        _check(values)
    every = [v for values in series.values() for v in values]
    frame, lo, hi = _frame(labels, min(every) if every else 0.0, max(every) if every else 0.0)
    plot = _H - _TOP - _BOTTOM
    wide = (_W - _LEFT - _RIGHT) / max(len(labels), 1)
    out = frame
    k = 0
    for name, values in series.items():
        k += 1
        if not values: continue
        points = [(_LEFT + wide * (i + 0.5), _TOP + plot * (hi - v) / (hi - lo)) for i, v in enumerate(values)]
        path = "M" + "L".join([f"{x:.1f} {y:.1f}" for x, y in points])
        if area and k == 1:
            zero = _TOP + plot * hi / (hi - lo)
            out += f'<path class="kit-area kit-f1" d="{path}L{points[-1][0]:.1f} {zero:.1f}L{points[0][0]:.1f} {zero:.1f}Z"/>'
        out += f'<path class="kit-line kit-s{k}" pathLength="1" d="{path}"/>'
        for i, (x, y) in enumerate(points):
            out += f'<circle class="kit-dot kit-f{k} kit-d{_step(i)}" cx="{x:.1f}" cy="{y:.1f}" r="4"><title>{_esc(name)}, {_esc(labels[i])}: {_number(values[i])}{_esc(unit)}</title></circle>'
    said = "Line chart: " + "; ".join([f"{n} " + ", ".join([f"{l} {_number(v)}{unit}" for l, v in zip(labels, vs)]) for n, vs in series.items()])
    body = _svg(out, said if every else "Line chart: no values yet")
    data = _table([""] + list(series.keys()), [[l] + [_number(vs[i]) for vs in series.values()] for i, l in enumerate(labels)])
    caption = ""
    if len(series) > 1:
        legend = "".join([f'<li><span class="kit-bg{i}"></span>{_esc(n)}</li>' for i, n in enumerate(series.keys(), 1)])
        caption = f'<figcaption><ul class="kit-legend">{legend}</ul></figcaption>'
    return Html(f'<figure class="kit-figure">{body}{caption}{data}</figure>')

# Parts of a whole, up to 6, with their shares beside the ring
def donut(labels: list[str], values: list[float], unit: str = "") -> Html:
    if len(labels) != len(values): raise ValueError(f"{len(labels)} labels and {len(values)} values")
    _check(values)
    if len(values) > 6 or any(v < 0.0 for v in values): raise ValueError("a ring shows up to 6 parts, none below zero")
    total = sum(values)
    at = 0.0
    out = "" if total > 0.0 else '<circle class="kit-none" cx="60" cy="60" r="46" stroke-width="18"/>'      # nothing to share yet: an empty ring
    for i, v in enumerate(values):
        if total <= 0.0: break
        share = v / total
        gap = 0.004 if len(values) > 1 and share > 0.01 else 0.0
        out += (f'<circle class="kit-slice kit-s{i + 1} kit-d{_step(i)}" cx="60" cy="60" r="46" stroke-width="18" pathLength="1" '
                f'stroke-dasharray="{max(share - gap, 0.0):.5f} 1" stroke-dashoffset="{-at:.5f}" transform="rotate(-90 60 60)"><title>{_esc(labels[i])}: {_number(v)}{_esc(unit)}</title></circle>')
        at += share
    legend = "".join([f'<li><span class="kit-bg{i}"></span>{_esc(l)} <b>{round(100 * v / total) if total > 0.0 else 0}%</b></li>' for i, (l, v) in enumerate(zip(labels, values), 1)])
    ring = f'<svg class="kit-ring" viewBox="0 0 120 120" role="img" aria-label="{_esc(_said("Ring chart", labels, values, unit))}">{out}</svg>'
    return Html(f'<figure class="kit-figure kit-donut">{ring}<figcaption><ul class="kit-legend">{legend}</ul></figcaption></figure>')

# A small line without axes, for a number in a card. Its name for screen readers says from where to where it goes.
def sparkline(values: list[float], colour: int = 1, label: str = "Trend") -> Html:
    _check(values)
    _colour(colour)
    if not values: return Html(f'<svg class="kit-spark" viewBox="0 0 100 28" role="img" aria-label="{_esc(label)}: no values yet"></svg>')
    lo, hi = min(values), max(values)
    said = f"{label}: from {_number(values[0])} to {_number(values[-1])}, lowest {_number(lo)}, highest {_number(hi)}"
    if not math.isfinite(hi - lo): raise ValueError("the values of a chart are too far apart to draw")
    if hi - lo <= max(abs(lo), abs(hi), 1e-6) * 1e-9: hi = lo + max(1.0, abs(lo) * 1e-6)
    n = max(len(values) - 1, 1)
    path = "M" + "L".join([f"{100.0 * i / n:.1f} {26.0 - 24.0 * (v - lo) / (hi - lo):.1f}" for i, v in enumerate(values)])
    return Html(f'<svg class="kit-spark" viewBox="0 0 100 28" preserveAspectRatio="none" role="img" aria-label="{_esc(said)}"><path class="kit-s{colour}" pathLength="1" d="{path}"/></svg>')

# What the theme puts into the style sheet for charts. Delays and colours are classes, so that no page needs a `style` attribute.
def _delays(kind: str, first: int, each: int) -> str: return "".join([f"{kind}.kit-d{i}{{animation-delay:{first + each * i}ms}}" for i in range(12)])
# Text and lines are in units of the drawing, which shrinks with its card: in narrow ones they are made larger, so that they still read
_NARROW = ("@container (max-width:480px){.kit-tick{font-size:17px}.kit-line{stroke-width:3}.kit-dot{stroke-width:3}}"
           "@container (max-width:340px){.kit-tick{font-size:22px}.kit-line{stroke-width:4}}")
_CSS = (".kit-chart{width:100%;height:auto;display:block;overflow:visible;direction:ltr}.kit-gridline{stroke:var(--kit-line);stroke-width:1}.kit-tick{fill:var(--kit-soft);font-size:11px}"
       + "".join([f".kit-f{i}{{fill:var(--kit-c{i})}}.kit-s{i}{{fill:none;stroke:var(--kit-c{i})}}.kit-bg{i}{{background:var(--kit-c{i})}}" for i in range(1, 7)])
       + ".kit-bar{transform-box:fill-box;transform-origin:bottom;animation:kit-grow .7s var(--kit-spring) both}.kit-bar.kit-down{transform-origin:top}"
       + ".kit-bar:hover,.kit-slice:hover{filter:brightness(1.12)}.kit-line{stroke-width:2;stroke-linejoin:round;stroke-linecap:round;stroke-dasharray:1;animation:kit-draw 1.1s ease-out both}"
       + ".kit-dot{stroke:var(--kit-card);stroke-width:2;animation:kit-fade .4s ease both}.kit-area{opacity:.14;animation:kit-fade 1s ease both}"
       + ".kit-none{fill:none;stroke:var(--kit-line)}.kit-ring{width:170px;height:170px;flex:none}.kit-slice{animation:kit-fade .6s ease both}.kit-figure{margin:0;width:100%;container-type:inline-size}.kit-donut{display:flex;align-items:center;gap:24px;flex-wrap:wrap}"
       + ".kit-legend{display:flex;flex-wrap:wrap;gap:8px 18px;list-style:none;padding:8px 0 0;margin:0;color:var(--kit-ink);font-size:13px}.kit-donut .kit-legend{flex-direction:column;padding:0}"
       + ".kit-legend span{display:inline-block;width:10px;height:10px;border-radius:3px;margin-inline-end:6px}.kit-spark{width:100%;height:28px;display:block}"
       + ".kit-spark path{stroke-width:2;stroke-linejoin:round;stroke-linecap:round;vector-effect:non-scaling-stroke;animation:kit-fade .8s ease both}"
       + _delays(".kit-bar", 0, 45) + _delays(".kit-dot", 500, 30) + _delays(".kit-slice", 0, 90) + _NARROW
       + "@keyframes kit-grow{from{transform:scaleY(0)}}@keyframes kit-draw{from{stroke-dashoffset:1}}@keyframes kit-fade{from{opacity:0}}")
