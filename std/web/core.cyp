# The parts of a page. A part is Html: markup that the kit has written. Everything else that goes into a page is text and is escaped, so what a visitor types
# can never become markup. Outside web/ nothing builds Html by hand; the one way to put trusted markup in is unsafe_trust_html(), which a search finds.
from web import secure
from web.secure import escape, safe_url

struct Html:
    markup: str

enum Tone:
    PLAIN
    BRAND
    GOOD
    WARN
    BAD
    SOFT

enum Size:
    S
    M
    L
    XL

enum Look:
    SOLID
    SOFT
    GHOST

enum Side:
    UP
    DOWN
    START
    END

# What a part of a page becomes: Html as it is, text escaped, lists and tuples one after the other, None nothing; anything else is printed and escaped.
def render(x) -> str:
    if x is None: return ""
    elif isinstance(x, Html): return x.markup
    elif isinstance(x, str): return escape(x)
    elif isinstance(x, (list, tuple)): return "".join([render(p) for p in x])
    else: return escape(str(x))

def node(x) -> Html: return Html(render(x))

# Markup that the program vouches for, such as text out of its own files. Never give it what a visitor sent.
def unsafe_trust_html(markup: str) -> Html: return Html(markup)

# ---------------------------------------------------------------- for the modules of the kit

# Attributes, made by attr() and put together with +
struct Attrs:
    markup: str
    def __add__(self, other: Attrs) -> Attrs: return Attrs(self.markup + other.markup)
    def __str__(self) -> str: return self.markup

_ADDRESSES = ["href", "src", "action", "formaction", "poster", "xlink:href"]
_RUNS = ["javascript", "vbscript", "data", "blob", "filesystem"]
def _name_fine(name: str, more: str) -> bool: return 0 < len(name) <= 60 and name[0].isalpha() and all(c.isascii() and c.isalnum() or c in more for c in name)

# One attribute for a component of the program. The value is escaped; an address that would run a script becomes "#" (other schemes stay: the program may have allowed
# them with safe_url(url, [...])). Names that run a script by themselves, and style, are refused.
def attr(name: str, value: str) -> Attrs:
    low = name.lower()
    if not _name_fine(name, "-_:") or low.startswith("on") or low in ["style", "srcdoc"]: raise ValueError(f"not an attribute for a part of a page: {name!r}")
    return Attrs(f' {name}="{escape(safe_url(value, [secure._scheme(value)]) if low in _ADDRESSES and secure._scheme(value) not in _RUNS else "#" if low in _ADDRESSES else value)}"')

# An element around a part (see node()), with attributes made by attr(). `cls` may hold several names of classes.
def el(tag: str, cls: str, inner: Html, attrs: Attrs = Attrs("")) -> Html:
    if not _name_fine(tag, "-") or tag.lower() in ["script", "style", "iframe", "object", "embed", "base", "meta", "link", "template"]: raise ValueError(f"not an element for a part of a page: {tag!r}")
    c = f' class="{escape(cls)}"' if cls else ""
    return Html(f"<{tag}{c}{attrs.markup}>{inner.markup}</{tag}>")

def classes(*names) -> str: return " ".join([n for n in names if n])

# An id written by the program: a to z, 0 to 9 and "-", up to 40. It is given the prefix "kit-", so that it never takes the place of a name of the browser.
def anchor(id: str) -> str:
    if not 1 <= len(id) <= 40 or not all("a" <= c <= "z" or "0" <= c <= "9" or c == "-" for c in id): raise ValueError(f"not an id: {id!r} (a-z, 0-9 and -, up to 40)")
    if id in ["main", "nav-menu"]: raise ValueError(f"the id {id!r} is the kit's own")
    return "kit-" + id

# A step of a scale such as gap or delay
def step(value: int, low: int, high: int, what: str) -> int:
    if not low <= value <= high: raise ValueError(f"{what} goes from {low} to {high}, not {value}")
    return value

def tone_name(t: Tone) -> str:
    match t:
        case Tone.PLAIN: return "plain"
        case Tone.BRAND: return "brand"
        case Tone.GOOD: return "good"
        case Tone.WARN: return "warn"
        case Tone.BAD: return "bad"
        case Tone.SOFT: return "soft"

def size_name(s: Size) -> str:
    match s:
        case Size.S: return "s"
        case Size.M: return "m"
        case Size.L: return "l"
        case Size.XL: return "xl"

def look_name(l: Look) -> str:
    match l:
        case Look.SOLID: return "solid"
        case Look.SOFT: return "soft"
        case Look.GHOST: return "ghost"

def side_name(s: Side) -> str:
    match s:
        case Side.UP: return "up"
        case Side.DOWN: return "down"
        case Side.START: return "start"
        case Side.END: return "end"
