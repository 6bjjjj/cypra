# Movement. Everything here but the three pointer effects is done by CSS alone, so it costs the browser's main thread nothing and runs without any script.
# It all stands still for a visitor who has asked for less movement. Parts that move when scrolled to are visible from the start in browsers without that.
from web.core import Html, Tone, Size, Side, render, node, step, tone_name, side_name
from web._markup import attr, el

def _wrap(cls: str, part, extra: str = "") -> Html: return Html(f'<div class="{cls}"{extra}>{render(part)}</div>')

# When the page opens
def enter(part, side: Side = Side.UP, delay: int = 0) -> Html: return _wrap(f"kit-enter kit-from-{side_name(side)} kit-d{step(delay, 0, 11, 'delay')}", part)
# When it is scrolled into view
def reveal(part, side: Side = Side.UP, delay: int = 0) -> Html: return _wrap(f"kit-reveal kit-from-{side_name(side)} kit-d{step(delay, 0, 11, 'delay')}", part)

# A grid whose items come one after the other
def stagger(*parts, cols: int = 3, gap: int = 4) -> Html: return el("div", f"kit-grid kit-stagger kit-c{step(cols, 1, 6, 'cols')} kit-g{step(gap, 0, 12, 'gap')}", node(parts))

# Moves a little slower than the page
def parallax(part, depth: int = 2) -> Html: return _wrap(f"kit-parallax kit-depth{step(depth, 1, 4, 'depth')}", part)
# A thin bar on top that grows as the page is read
def scroll_progress(tone: Tone = Tone.BRAND) -> Html: return Html(f'<div class="kit-scroll kit-tone-{tone_name(tone)}" aria-hidden="true"></div>')

def lift(part) -> Html: return _wrap("kit-lift", part)
def shine(part) -> Html: return _wrap("kit-shine", part)
def border_beam(part) -> Html: return _wrap("kit-beam", part)
# Lines of an SVG draw themselves (give each path pathLength="1"; the charts and icons of the kit have it)
def draw(part) -> Html: return _wrap("kit-draw", part)
# The same part on two pages moves from its old place to the new one. A page may use each slot once.
def shared(part, slot: int = 1) -> Html: return _wrap(f"kit-shared kit-slot{step(slot, 1, 12, 'slot')}", part)

# A row that moves by itself, for names and logos
def marquee(*parts, speed: Size = Size.M, reverse: bool = False) -> Html:
    items = "".join([f"<span>{render(p)}</span>" for p in parts])          # each its own element, so that the gap stands between them
    extra = " kit-reverse" if reverse else ""
    speed_name = "s" if speed == Size.S else "l" if speed == Size.L or speed == Size.XL else "m"
    return Html(f'<div class="kit-marquee kit-speed-{speed_name}{extra}"><div class="kit-marquee-in"><div>{items}</div><div aria-hidden="true">{items}</div></div></div>')

def gradient_text(s: str) -> Html: return el("span", "kit-gradient", node(s))

# Up to 40 words move; a long text is not made many times larger
def _words(s: str, cls: str) -> str:
    words = s.split()
    out = [f'<span class="{cls} kit-d{min(i, 11)}">{render(w)}</span>' for i, w in enumerate(words[:40])]
    if len(words) > 40: out.append(render(" ".join(words[40:])))
    return " ".join(out)

# The text as a screen reader meets it, and the moving copy, which it does not
def _twice(cls: str, said: str, moving: str) -> Html: return Html(f'<span class="{cls}"><span class="kit-sr">{render(said)}</span><span aria-hidden="true" dir="auto">{moving}</span></span>')

# The words come into focus one after the other
def blur_words(s: str) -> Html: return _twice("kit-blur", s, _words(s, "kit-blurword"))

def _joins(s: str) -> bool: return any("\u0590" <= c <= "\u08ff" or "\ufb1d" <= c <= "\ufdff" or "\ufe70" <= c <= "\ufeff" for c in s)   # Hebrew, Arabic: letters join, so they are not cut apart

# The text appears letter by letter (word by word where the letters join), up to 80 of them
def typewriter(s: str) -> Html:
    if _joins(s): return _twice("kit-type", s, _words(s, "kit-letter"))
    letters = "".join([f'<span class="kit-letter kit-k{min(i, 79)}">{render(c)}</span>' for i, c in enumerate(s[:80])]) + render(s[80:])
    return _twice("kit-type", s, letters)

# A number whose digits roll to their place
def ticker(value: int, prefix: str = "", suffix: str = "") -> Html:
    digits = str(abs(value))
    out = ""
    for i, c in enumerate(digits):
        if i > 0 and (len(digits) - i) % 3 == 0: out += '<span class="kit-sep">,</span>'
        column = "".join([f"<b>{d}</b>" for d in range(10)])
        out += f'<span class="kit-digit"><span class="kit-n{c} kit-d{min(len(digits) - i - 1, 11)}">{column}</span></span>'
    minus = "-" if value < 0 else ""
    said = f"{prefix}{value:,}{suffix}"
    return Html(f'<span class="kit-ticker"><span class="kit-sr">{render(said)}</span><span aria-hidden="true">{render(prefix)}{minus}{out}{render(suffix)}</span></span>')

# ---------------------------------------------------------------- the three that need the script: they follow the pointer
def spotlight(part) -> Html: return _wrap("kit-spot", part, ' data-kit="spotlight"')
def tilt(part) -> Html: return _wrap("kit-tilt", part, ' data-kit="tilt"')
def magnetic(part) -> Html: return _wrap("kit-magnet", part, ' data-kit="magnetic"')
