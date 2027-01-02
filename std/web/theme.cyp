# The looks: colours, corners, type and movement, and the style sheet of the kit. One theme makes one sheet, built once when the server starts.
#
#     theme(brand="#1f6f5c", accent="#c4701a", radius=12)
#
# transitions=True adds a fade between pages (CSS only). It is off by default: Chrome logged "Transition was aborted" for it in our test browser.
#
# Text always reads: every colour pair is measured (WCAG, 4.5:1) and a theme that would not read stops the program. Both light and dark come from it.
import math
from web.core import Html
from web.secure import hex_color
from web.spring import spring
from web import charts

enum Font:
    SYSTEM
    SERIF
    MONO
    ROUNDED

enum Mode:
    AUTO
    LIGHT
    DARK

struct Theme:
    light: dict[str, str]
    dark: dict[str, str]
    radius: int
    font: Font
    mode: Mode
    ease: str                       # a spring as linear()
    ms: int                         # and how long it takes
    extra: str                      # css of the program, written by it
    transitions: bool

_LIGHT = {"bg": "#f6f8f7", "card": "#ffffff", "ink": "#101815", "soft": "#52605a", "line": "#e1e7e3", "good": "#14703f", "warn": "#8a5a00", "bad": "#b42318",
          "c1": "#257de0", "c2": "#f47230", "c3": "#00b894", "c4": "#f2a600", "c5": "#ee7fac", "c6": "#008a17"}
_DARK = {"bg": "#0c100f", "card": "#141a18", "ink": "#edf2ef", "soft": "#9eafa6", "line": "#26312d", "good": "#4cc38a", "warn": "#e2a83a", "bad": "#ff8a80",
         "c1": "#338ced", "c2": "#e76624", "c3": "#00a888", "c4": "#d28e05", "c5": "#e24d8b", "c6": "#0aac23"}
_NAMES = ["bg", "card", "ink", "soft", "line", "brand", "accent", "good", "warn", "bad", "c1", "c2", "c3", "c4", "c5", "c6"]

# ---------------------------------------------------------------- how well two colours read

def _channel(x: int) -> float:
    c = x / 255.0
    return c / 12.92 if c <= 0.04045 else ((c + 0.055) / 1.055) ** 2.4

def luminance(colour: str) -> float:
    r = int(colour[1:3], 16)
    g = int(colour[3:5], 16)
    b = int(colour[5:7], 16)
    return 0.2126 * _channel(r) + 0.7152 * _channel(g) + 0.0722 * _channel(b)

def contrast(a: str, b: str) -> float:
    x, y = luminance(a), luminance(b)
    return (max(x, y) + 0.05) / (min(x, y) + 0.05)

def _mix(a: str, b: str, part: float) -> str:          # `part` of b in a
    out = "#"
    for i in [1, 3, 5]:
        v = round(int(a[i:i + 2], 16) * (1.0 - part) + int(b[i:i + 2], 16) * part)
        out += f"{v:02x}"
    return out

def _on(colour: str) -> str: return "#ffffff" if contrast(colour, "#ffffff") >= contrast(colour, "#000000") else "#000000"

# The colour, moved toward black or white until text in it reads on every one of the backgrounds
def _readable(colour: str, backs: list[str], what: str) -> str:
    toward = "#000000" if luminance(backs[0]) > 0.4 else "#ffffff"
    for i in range(21):
        c = _mix(colour, toward, i / 20.0)
        if all(contrast(c, b) >= 4.5 for b in backs): return c
    raise ValueError(f"no shade of {colour} reads on the {what} background: choose a lighter or a darker one")

def _colours(base: dict[str, str], brand: str, accent: str, changed: dict[str, str], what: str) -> dict[str, str]:
    out: dict[str, str] = {}
    for k, v in base.items(): out[k] = v
    out["brand"] = brand
    out["accent"] = accent
    for k, v in changed.items():
        if k not in _NAMES: raise ValueError(f"a theme has no colour {k!r}; it has {_NAMES}")
        out[k] = hex_color(v)
    for text_, back in [("ink", "bg"), ("ink", "card"), ("soft", "bg"), ("soft", "card"), ("good", "card"), ("warn", "card"), ("bad", "card")]:
        if contrast(out[text_], out[back]) < 4.5: raise ValueError(f"in the {what} theme {text_} does not read on {back} ({contrast(out[text_], out[back]):.1f}:1, needs 4.5:1)")
    out["on-brand"] = _on(out["brand"])
    out["on-accent"] = _on(out["accent"])
    bg, card = out["bg"], out["card"]
    out["brand-ink"] = _readable(out["brand"], [bg, card, _mix(card, out["brand"], 0.16)], what)    # also on the tint of a badge or a soft button
    for name in ["good", "warn", "bad"]: out[name] = _readable(out[name], [card, bg, _mix(card, out[name], 0.16)], what)
    edge = out["ink"]                                                                                # the border of a field: 3:1 on the card
    for i in range(1, 20):
        e = _mix(card, out["ink"], i / 20.0)
        if contrast(e, card) >= 3.0:
            edge = e
            break
    out["edge"] = edge
    out["brand-deep"] = _mix(out["brand"], "#000000" if out["on-brand"] == "#ffffff" else "#ffffff", 0.3)
    return out

def theme(brand: str = "#1f6f5c", accent: str = "#c4701a", radius: int = 12, font: Font = Font.SYSTEM, mode: Mode = Mode.AUTO, stiffness: float = 170.0, damping: float = 18.0,
          light: dict[str, str] = {}, dark: dict[str, str] = {}, unsafe_css: str = "", transitions: bool = False) -> Theme:
    if not 0 <= radius <= 32: raise ValueError(f"a radius is 0 to 32 pixels, not {radius}")
    ease, ms = spring(stiffness, damping)
    b = hex_color(brand)
    a = hex_color(accent)
    # In the dark a deep brand colour would disappear: it is lightened until it stands out on the card
    night = b
    for i in range(1, 11):
        if contrast(night, _DARK["card"]) >= 3.0: break
        night = _mix(b, "#ffffff", i / 12.0)
    return Theme(_colours(_LIGHT, b, a, light, "light"), _colours(_DARK, night, a, dark, "dark"), radius, font, mode, ease, ms, unsafe_css, transitions)

def _family(f: Font) -> str:
    match f:
        case Font.SYSTEM: return 'system-ui,-apple-system,"Segoe UI",Roboto,"Noto Sans",sans-serif'
        case Font.SERIF: return 'ui-serif,Georgia,"Noto Serif",serif'
        case Font.MONO: return "ui-monospace,SFMono-Regular,Consolas,monospace"
        case Font.ROUNDED: return 'ui-rounded,"SF Pro Rounded","Segoe UI",system-ui,sans-serif'

def _vars(colours: dict[str, str]) -> str: return "".join([f"--kit-{k}:{v};" for k, v in colours.items()])

def _tokens(t: Theme) -> str:
    base = f"--kit-r:{t.radius}px;--kit-font:{_family(t.font)};--kit-ms:{t.ms}ms;--kit-spring:cubic-bezier(.34,1.3,.64,1);"
    spring_ = f"@supports (animation-timing-function:linear(0,1)){{:root{{--kit-spring:{t.ease}}}}}"
    night = _vars(t.dark) + "color-scheme:dark;"
    day = _vars(t.light) + "color-scheme:light;"
    match t.mode:
        case Mode.LIGHT: return f":root{{{day}{base}}}{spring_}:root.kit-dark{{{night}}}"
        case Mode.DARK: return f":root{{{night}{base}}}{spring_}:root.kit-light{{{day}}}"
        case Mode.AUTO: return (f":root{{{day}{base}}}{spring_}@media (prefers-color-scheme:dark){{:root:not(.kit-light){{{night}}}}}:root.kit-dark{{{night}}}")

# ---------------------------------------------------------------- the sheet

_BASE = """*,*::before,*::after{box-sizing:border-box}*{margin:0}html{-webkit-text-size-adjust:100%;scroll-behavior:smooth;interpolate-size:allow-keywords}
html{overflow-x:clip}body{overflow-wrap:break-word;background:var(--kit-bg);color:var(--kit-ink);font-family:var(--kit-font);line-height:1.6;-webkit-font-smoothing:antialiased}
img,svg,video{display:block;max-width:100%}input,button,textarea,select{font:inherit;color:inherit}button{cursor:pointer;background:none;border:0;padding:0}a{color:var(--kit-brand-ink);text-underline-offset:3px}
:focus-visible{outline:3px solid var(--kit-brand-ink);outline-offset:2px}::selection{background:color-mix(in srgb,var(--kit-brand) 28%,transparent)}
.kit-sr{position:absolute;width:1px;height:1px;overflow:hidden;clip-path:inset(50%);white-space:nowrap}
.kit-skip{position:absolute;inset-inline-start:12px;top:-60px;background:var(--kit-card);padding:8px 14px;border-radius:var(--kit-r);z-index:99}.kit-skip:focus{top:12px}
:is(.kit-alert>div,.kit-toast>span,.kit-perks span,.kit-who,.kit-wrong span,.kit-choice span,.kit-window-head h2,.kit-fold summary>span,.kit-menu-link span,.kit-hero-words){min-width:0}
.kit-ic{flex:none;display:inline-block;vertical-align:-.15em}
h1,h2,h3,h4{line-height:1.18;text-wrap:balance;letter-spacing:-.022em;font-family:"Segoe UI Variable Display",var(--kit-font)}:lang(ar),[dir=rtl]{letter-spacing:0}[dir=rtl] :is(h1,h2,h3,h4){line-height:1.4;letter-spacing:0}
.kit-h1{font-size:clamp(2rem,4.5vw,3.25rem);font-weight:800}.kit-h2{font-size:clamp(1.5rem,3vw,2.1rem);font-weight:750}.kit-h3{font-size:1.15rem;font-weight:700}.kit-h4{font-size:1rem;font-weight:700}
.kit-text{text-wrap:pretty;max-width:68ch}.kit-text-s{font-size:.875rem}.kit-text-l{font-size:1.125rem}.kit-text-xl{font-size:1.35rem}
.kit-ink-soft{color:var(--kit-soft)}.kit-ink-good{color:var(--kit-good)}.kit-ink-warn{color:var(--kit-warn)}.kit-ink-bad{color:var(--kit-bad)}.kit-ink-brand{color:var(--kit-brand-ink)}
.kit-tone-brand{--kit-tc:var(--kit-brand-ink)}.kit-tone-good{--kit-tc:var(--kit-good)}.kit-tone-warn{--kit-tc:var(--kit-warn)}.kit-tone-bad{--kit-tc:var(--kit-bad)}.kit-tone-soft{--kit-tc:var(--kit-soft)}.kit-tone-plain{--kit-tc:var(--kit-ink)}
.kit-box{border-radius:var(--kit-r);width:100%}.kit-box[class*=kit-tone]{background:color-mix(in srgb,var(--kit-tc) 8%,var(--kit-card));border:1px solid color-mix(in srgb,var(--kit-tc) 22%,var(--kit-line))}
.kit-stack{display:flex;flex-direction:column;align-items:flex-start;width:100%}.kit-stack>*{max-width:100%}
.kit-row{display:flex;flex-wrap:wrap;align-items:center;min-width:0}.kit-row>*{max-width:100%}.kit-top{align-items:flex-start}.kit-spread{justify-content:space-between;width:100%}.kit-center{justify-content:center}
.kit-grid{display:grid;width:100%;grid-template-columns:repeat(var(--kit-cols,3),minmax(0,1fr))}
.kit-section{width:min(100% - 2rem,var(--kit-w,1120px));margin-inline:auto;padding-block:clamp(2.25rem,6vw,4.5rem);display:flex;flex-direction:column;gap:1.25rem}
.kit-w-s{--kit-w:560px}.kit-w-m{--kit-w:800px}.kit-w-l{--kit-w:1120px}.kit-w-xl{--kit-w:1320px}.kit-section-title{font-size:clamp(1.6rem,3.2vw,2.35rem);font-weight:750}
.kit-main{width:100%;min-width:0;display:flex;flex-direction:column}
.kit-split{display:grid;grid-template-columns:240px minmax(0,1fr);min-height:100vh}.kit-side{border-inline-end:1px solid var(--kit-line);background:var(--kit-card)}.kit-split>.kit-main{padding:clamp(1rem,3vw,2rem);gap:1rem}
.kit-side{min-width:0}@media(max-width:800px){.kit-split{grid-template-columns:minmax(0,1fr);grid-template-rows:auto 1fr}.kit-side{border-inline-end:0;border-bottom:1px solid var(--kit-line)}}"""

_BUTTONS = """.kit-btn{--kit-tc:var(--kit-brand);--kit-on:var(--kit-on-brand);--kit-txt:var(--kit-brand-ink);display:inline-flex;align-items:center;justify-content:center;gap:.5rem;min-height:42px;padding:.5rem 1.15rem;border:1px solid transparent;border-radius:var(--kit-r);font-weight:650;font-size:.95rem;line-height:1.2;text-decoration:none;cursor:pointer;user-select:none;transition:transform var(--kit-ms) var(--kit-spring),background-color .2s,box-shadow .25s,filter .2s;max-width:100%}.kit-btn>span{min-width:0;overflow:hidden;text-overflow:ellipsis}
.kit-btn:hover{transform:translateY(-1px)}.kit-btn:active{transform:scale(.97)}
.kit-solid{background:var(--kit-tc);color:var(--kit-on);box-shadow:0 8px 20px -14px var(--kit-tc)}.kit-solid:hover{filter:brightness(1.07)}
.kit-soft{background:color-mix(in srgb,var(--kit-tc) 13%,var(--kit-card));color:var(--kit-txt)}
.kit-ghost{background:transparent;color:var(--kit-txt);border-color:var(--kit-line)}.kit-ghost:hover{background:color-mix(in srgb,var(--kit-tc) 7%,transparent)}
.kit-t-plain,.kit-t-soft{--kit-tc:var(--kit-ink);--kit-on:var(--kit-bg);--kit-txt:var(--kit-ink)}.kit-t-good{--kit-tc:var(--kit-good);--kit-on:var(--kit-card);--kit-txt:var(--kit-good)}
.kit-t-warn{--kit-tc:var(--kit-warn);--kit-on:var(--kit-card);--kit-txt:var(--kit-warn)}.kit-t-bad{--kit-tc:var(--kit-bad);--kit-on:var(--kit-card);--kit-txt:var(--kit-bad)}
.kit-btn-s{min-height:34px;padding:.3rem .75rem;font-size:.85rem}.kit-btn-l{min-height:50px;padding:.7rem 1.5rem;font-size:1.02rem}.kit-btn-xl{min-height:58px;padding:.85rem 2rem;font-size:1.12rem}
.kit-x{display:inline-grid;place-items:center;width:38px;height:38px;border-radius:999px;transition:background-color .2s;cursor:pointer}.kit-x:hover{background:color-mix(in srgb,var(--kit-ink) 9%,transparent)}.kit-to-light{display:none}:root.kit-dark .kit-to-light{display:inline-grid}:root.kit-dark .kit-to-dark{display:none}@media(prefers-color-scheme:dark){:root:not(.kit-light) .kit-to-light{display:inline-grid}:root:not(.kit-light) .kit-to-dark{display:none}}
.kit-inline{display:inline}.kit-link{font-weight:600}
.kit-kbd{font:600 .78em ui-monospace,Consolas,monospace;padding:.1em .45em;border:1px solid var(--kit-line);border-bottom-width:2px;border-radius:6px;background:var(--kit-card)}
.kit-code{direction:ltr;text-align:left;width:100%;max-width:100%;background:color-mix(in srgb,var(--kit-ink) 6%,var(--kit-card));border:1px solid var(--kit-line);border-radius:var(--kit-r);padding:1rem 1.1rem;overflow:auto;font-size:.86rem;line-height:1.7}code{font-family:ui-monospace,SFMono-Regular,Consolas,monospace}
.kit-image{border-radius:var(--kit-r);height:auto}"""

_NAVIGATION = """.kit-nav{width:100%;z-index:20;padding:.65rem 1rem}.kit-sticky{position:sticky;top:0}
.kit-nav-in{max-width:1120px;margin-inline:auto;display:flex;align-items:center;gap:1rem;padding:.4rem .5rem .4rem .9rem;border:1px solid var(--kit-line);border-radius:999px;background:color-mix(in srgb,var(--kit-card) 82%,transparent);backdrop-filter:blur(14px);-webkit-backdrop-filter:blur(14px)}
[dir=rtl] .kit-nav-in{padding:.4rem .9rem .4rem .5rem}
.kit-brand{display:inline-flex;align-items:center;gap:.55rem;font-weight:800;font-size:1.05rem;color:var(--kit-ink);text-decoration:none;white-space:nowrap}
.kit-brand::before{content:"";width:22px;height:22px;border-radius:7px;background:linear-gradient(135deg,var(--kit-brand),var(--kit-accent))}
.kit-navlinks{display:flex;gap:.2rem;flex:1;justify-content:center}
.kit-navlink{display:inline-flex;align-items:center;gap:.4rem;padding:.42rem .85rem;border-radius:999px;color:var(--kit-soft);font-weight:560;font-size:.92rem;text-decoration:none;white-space:nowrap;transition:color .2s,background-color .2s}
.kit-navlink:hover{color:var(--kit-ink);background:color-mix(in srgb,var(--kit-ink) 6%,transparent)}.kit-navlink[aria-current]{color:var(--kit-ink);background:color-mix(in srgb,var(--kit-brand) 14%,transparent)}
.kit-actions{display:flex;align-items:center;gap:.45rem;margin-inline-start:auto}.kit-burger{display:none;width:40px;height:40px;border-radius:999px;place-items:center}
@media(max-width:760px){.kit-navlinks{display:none}.kit-burger{display:grid}}
.kit-sheet{position:fixed;inset:4.6rem 1rem auto 1rem;margin:0;padding:.5rem;width:auto;border:1px solid var(--kit-line);border-radius:calc(var(--kit-r)*1.4);background:var(--kit-card);color:var(--kit-ink);box-shadow:0 24px 60px -24px rgba(0,0,0,.4);flex-direction:column;gap:.15rem}
.kit-sheet:popover-open{display:flex}.kit-sheet .kit-navlink{font-size:1rem;padding:.7rem .9rem}
.kit-menu{display:inline-block}.kit-pop{position:fixed;inset:auto;margin:.45rem 0;min-width:220px;max-width:min(340px,92vw);padding:.4rem;border:1px solid var(--kit-line);border-radius:var(--kit-r);background:var(--kit-card);color:var(--kit-ink);box-shadow:0 24px 60px -26px rgba(0,0,0,.45)}
@supports (position-area:bottom){.kit-pop{position-area:block-end span-inline-end;position-try-fallbacks:flip-block,flip-inline}}
@supports not (position-area:bottom){.kit-pop{inset:0;margin:auto;height:fit-content}}
.kit-sheet,.kit-pop{opacity:0;transform:translateY(-8px) scale(.98);transition:opacity .2s,transform var(--kit-ms) var(--kit-spring),overlay .2s allow-discrete,display .2s allow-discrete}
.kit-sheet:popover-open,.kit-pop:popover-open{opacity:1;transform:none}@starting-style{.kit-sheet:popover-open,.kit-pop:popover-open{opacity:0;transform:translateY(-8px) scale(.98)}}
.kit-menu-link{display:flex;gap:.6rem;align-items:center;padding:.55rem .75rem;border-radius:calc(var(--kit-r)*.7);color:var(--kit-ink);text-decoration:none}.kit-menu-link:hover,.kit-menu-link:focus-visible{background:color-mix(in srgb,var(--kit-brand) 12%,transparent)}
.kit-sidebar{position:sticky;top:0;display:flex;flex-direction:column;gap:1rem;padding:1.25rem .9rem;height:100vh;overflow:auto}.kit-sidebar nav{display:flex;flex-direction:column;gap:.15rem}
.kit-side-link{display:flex;gap:.65rem;align-items:center;padding:.55rem .7rem;border-radius:var(--kit-r);color:var(--kit-soft);font-weight:560;text-decoration:none;white-space:nowrap}.kit-side-link:hover{background:color-mix(in srgb,var(--kit-ink) 6%,transparent);color:var(--kit-ink)}
.kit-side-link[aria-current]{background:color-mix(in srgb,var(--kit-brand) 14%,transparent);color:var(--kit-brand-ink);font-weight:700}
@media(max-width:800px){.kit-sidebar{position:static;height:auto;flex-direction:row;padding:.7rem}.kit-sidebar nav{position:fixed;inset:auto 0 0 0;z-index:20;flex-direction:row;justify-content:space-around;gap:0;padding:.3rem .25rem calc(.3rem + env(safe-area-inset-bottom));background:var(--kit-card);border-top:1px solid var(--kit-line)}.kit-sidebar .kit-side-link{flex-direction:column;gap:.1rem;font-size:.7rem;padding:.4rem .5rem}.kit-split>.kit-main{padding-bottom:5.5rem}.kit-split .kit-toast{bottom:5.5rem}}
.kit-crumbs ol{list-style:none;padding:0;display:flex;gap:.5rem;flex-wrap:wrap;font-size:.88rem}.kit-crumbs li{min-width:0;max-width:100%}.kit-crumbs li+li::before{content:"/";margin-inline-end:.5rem;color:var(--kit-soft)}
.kit-tabs{display:flex;gap:.25rem;border-bottom:1px solid var(--kit-line);overflow-x:auto;width:100%}.kit-tab{display:inline-flex;gap:.4rem;padding:.6rem .95rem;color:var(--kit-soft);font-weight:600;text-decoration:none;border-bottom:2px solid transparent;margin-bottom:-1px;white-space:nowrap}.kit-tab[aria-current]{color:var(--kit-ink);border-color:var(--kit-brand)}
.kit-pages{display:flex;gap:.3rem;justify-content:center;width:100%;margin-top:.8rem}.kit-page{display:grid;place-items:center;min-width:38px;height:38px;padding:0 .4rem;border:1px solid var(--kit-line);border-radius:var(--kit-r);text-decoration:none;color:var(--kit-ink);font-weight:600;font-variant-numeric:tabular-nums}.kit-page[aria-current]{background:var(--kit-brand);border-color:var(--kit-brand);color:var(--kit-on-brand)}
.kit-footer{width:100%;margin-top:4rem;border-top:1px solid var(--kit-line);background:var(--kit-card)}.kit-footer-in{width:min(100% - 2rem,1120px);margin-inline:auto;padding:2rem 0;display:flex;flex-wrap:wrap;gap:1rem;justify-content:space-between;color:var(--kit-soft);font-size:.9rem}.kit-footer-in>*{max-width:100%}
"""

_CONTENT = """.kit-hero{position:relative;width:min(100% - 2rem,1120px);margin-inline:auto;padding:clamp(3rem,9vw,7rem) 0 clamp(2.5rem,6vw,4.5rem);display:flex;flex-direction:column;align-items:center;text-align:center;gap:2.5rem;isolation:isolate}
.kit-hero::before{content:"";position:absolute;inset:0 -1rem 0 -1rem;z-index:-1;pointer-events:none;background:radial-gradient(55% 55% at 50% 0%,color-mix(in srgb,var(--kit-brand) 22%,transparent),transparent 70%),radial-gradient(30% 40% at 82% 22%,color-mix(in srgb,var(--kit-accent) 20%,transparent),transparent 70%),radial-gradient(circle,color-mix(in srgb,var(--kit-ink) 16%,transparent) 1px,transparent 1.5px) 0 0/22px 22px;-webkit-mask-image:radial-gradient(75% 85% at 50% 0%,#000 45%,transparent);mask-image:radial-gradient(75% 85% at 50% 0%,#000 45%,transparent)}
.kit-hero-split{flex-direction:row;text-align:start;justify-content:space-between}.kit-hero-words{display:flex;flex-direction:column;align-items:center;gap:1.25rem;max-width:min(780px,100%)}:is(.kit-hero-words,.kit-cta,.kit-empty)>*{max-width:100%}
.kit-hero-split .kit-hero-words{align-items:flex-start;flex:1.1;max-width:min(560px,100%)}.kit-hero-art{flex:1;width:100%;max-width:560px}
@media(max-width:860px){.kit-hero-split{flex-direction:column;text-align:center}.kit-hero-split .kit-hero-words{align-items:center}}
.kit-eyebrow{display:inline-flex;align-items:center;gap:.5rem;padding:.3rem .85rem;border:1px solid var(--kit-line);border-radius:999px;background:var(--kit-card);font-size:.85rem;font-weight:600;color:var(--kit-soft)}
.kit-eyebrow::before{content:"";width:7px;height:7px;border-radius:50%;background:var(--kit-accent)}
.kit-hero-title{font-size:clamp(2.5rem,6.8vw,4.5rem);font-weight:800;line-height:1.05;letter-spacing:-.035em}[dir=rtl] .kit-hero-title{line-height:1.3;letter-spacing:0}
.kit-hero-lead{font-size:clamp(1.05rem,1.8vw,1.25rem);color:var(--kit-soft);max-width:min(56ch,100%);text-wrap:pretty}.kit-hero-actions{justify-content:center}@media(max-width:620px){.kit-hero-actions{align-self:stretch;flex-direction:column;align-items:stretch}.kit-hero-actions>.kit-btn{width:100%}}
.kit-card{position:relative;width:100%;min-width:0;background:var(--kit-card);border:1px solid var(--kit-line);border-radius:calc(var(--kit-r)*1.35);padding:1.5rem;display:flex;flex-direction:column;gap:.85rem;box-shadow:0 1px 2px rgba(10,20,16,.05),0 14px 34px -26px rgba(10,20,16,.28)}:is(.kit-spot,.kit-lift,.kit-reveal,.kit-enter,.kit-tilt,.kit-shine)>.kit-card{height:100%}.kit-card-head{display:flex;flex-direction:column;gap:.1rem}
.kit-feature{transition:transform var(--kit-ms) var(--kit-spring),box-shadow .3s,border-color .3s}.kit-feature:hover{transform:translateY(-4px);box-shadow:0 26px 50px -32px rgba(0,0,0,.4);border-color:color-mix(in srgb,var(--kit-brand) 45%,var(--kit-line))}
.kit-feature-icon{display:grid;place-items:center;width:46px;height:46px;border-radius:14px;background:color-mix(in srgb,var(--kit-brand) 14%,transparent);color:var(--kit-brand-ink)}
.kit-price{gap:1rem}.kit-best{border-color:var(--kit-brand);box-shadow:0 0 0 1px var(--kit-brand),0 32px 60px -38px var(--kit-brand)}.kit-ribbon{position:absolute;top:-12px;inset-inline-end:1.25rem}
.kit-amount{display:flex;align-items:baseline;gap:.35rem;color:var(--kit-soft)}.kit-amount b{unicode-bidi:plaintext;font-size:2.6rem;color:var(--kit-ink);letter-spacing:-.03em;font-variant-numeric:tabular-nums;line-height:1.1}
.kit-perks{list-style:none;padding:0;display:flex;flex-direction:column;gap:.55rem;flex:1}.kit-perks li{display:flex;gap:.6rem;align-items:center}.kit-perks .kit-ic{color:var(--kit-good)}.kit-price-action>.kit-btn{width:100%}
.kit-quote blockquote p{font-size:1.1rem;line-height:1.7}.kit-quote figcaption{margin-top:auto}.kit-quote figcaption{display:flex;gap:.75rem;align-items:center}.kit-who{display:flex;flex-direction:column;line-height:1.35}.kit-who span{font-size:.85rem;color:var(--kit-soft)}
.kit-logos{display:flex;flex-wrap:wrap;justify-content:center;gap:1rem 2.5rem;font-weight:800;font-size:1.15rem;color:var(--kit-soft);width:100%}
.kit-cta{width:min(100% - 2rem,1120px);margin:3rem auto;padding:clamp(2.5rem,6vw,4.25rem) 1.5rem;border-radius:calc(var(--kit-r)*2.2);display:flex;flex-direction:column;align-items:center;gap:1.1rem;text-align:center;background:linear-gradient(135deg,var(--kit-brand),var(--kit-brand-deep));color:var(--kit-on-brand)}.kit-cta .kit-btn:focus-visible{outline-color:var(--kit-on-brand)}
.kit-cta-title{font-size:clamp(1.8rem,4.5vw,3rem);font-weight:800}.kit-cta-lead{opacity:.88;max-width:min(52ch,100%)}
.kit-cta .kit-btn.kit-solid{background:var(--kit-card);color:var(--kit-ink)}.kit-cta .kit-btn.kit-ghost{color:var(--kit-on-brand);border-color:color-mix(in srgb,var(--kit-on-brand) 45%,transparent)}
.kit-stat{gap:.3rem;container-type:inline-size}.kit-stat-value{unicode-bidi:plaintext;display:flex;flex-wrap:wrap;align-items:center;gap:.25rem .5rem;font-size:clamp(1.4rem,17cqi,2rem);font-weight:800;letter-spacing:-.02em;line-height:1.2;font-variant-numeric:tabular-nums}
.kit-badge{unicode-bidi:plaintext;max-width:100%;overflow-wrap:anywhere;display:inline-flex;align-items:center;gap:.3rem;padding:.1rem .6rem;border-radius:999px;font-size:.75rem;font-weight:700;letter-spacing:0;line-height:1.7;background:color-mix(in srgb,var(--kit-tc,var(--kit-ink)) 13%,var(--kit-card));color:var(--kit-tc,var(--kit-ink))}
.kit-avatar{display:inline-grid;place-items:center;flex:none;width:40px;height:40px;border-radius:999px;object-fit:cover;font-weight:750;font-size:.85rem;background:linear-gradient(135deg,color-mix(in srgb,var(--kit-brand) 34%,var(--kit-card)),color-mix(in srgb,var(--kit-accent) 34%,var(--kit-card)))}
.kit-av-s{width:30px;height:30px;font-size:.7rem}.kit-av-l{width:56px;height:56px;font-size:1.1rem}.kit-av-xl{width:88px;height:88px;font-size:1.6rem}
.kit-alert{display:flex;gap:.75rem;width:100%;padding:.9rem 1rem;border-radius:var(--kit-r);background:color-mix(in srgb,var(--kit-tc,var(--kit-ink)) 8%,var(--kit-card));border:1px solid color-mix(in srgb,var(--kit-tc,var(--kit-ink)) 30%,var(--kit-line))}.kit-alert>.kit-ic{color:var(--kit-tc,var(--kit-ink));margin-top:.2rem}
.kit-toast{position:fixed;bottom:1.25rem;inset-inline-end:1.25rem;z-index:40;display:flex;align-items:center;gap:.6rem;max-width:min(380px,90vw);padding:.8rem 1.1rem;border-radius:var(--kit-r);background:var(--kit-card);border:1px solid var(--kit-line);box-shadow:0 22px 50px -24px rgba(0,0,0,.45)}.kit-toast>.kit-ic{color:var(--kit-tc,var(--kit-good))}
.kit-progress{display:flex;flex-direction:column;gap:.35rem;width:100%;font-size:.88rem;font-weight:600}.kit-progress progress{width:100%;height:9px;appearance:none;border:0;border-radius:99px;overflow:hidden;background:color-mix(in srgb,var(--kit-ink) 9%,transparent)}
.kit-progress progress::-webkit-progress-bar{background:transparent}.kit-progress progress::-webkit-progress-value{background:linear-gradient(90deg,var(--kit-brand),var(--kit-accent));border-radius:99px}.kit-progress progress::-moz-progress-bar{background:var(--kit-brand);border-radius:99px}
.kit-spinner{display:inline-block;width:26px;height:26px;border-radius:50%;border:3px solid color-mix(in srgb,var(--kit-brand) 24%,transparent);border-top-color:var(--kit-brand)}
.kit-skeleton{display:flex;flex-direction:column;gap:.6rem;width:100%}.kit-skeleton i{height:.85rem;border-radius:99px;background:linear-gradient(90deg,color-mix(in srgb,var(--kit-ink) 8%,transparent) 25%,color-mix(in srgb,var(--kit-ink) 16%,transparent) 50%,color-mix(in srgb,var(--kit-ink) 8%,transparent) 75%);background-size:300% 100%}.kit-skeleton i:last-child{width:60%}
.kit-empty{display:flex;flex-direction:column;align-items:center;gap:.5rem;width:100%;padding:3rem 1rem;text-align:center;border:1px dashed var(--kit-line);border-radius:var(--kit-r)}.kit-empty>.kit-ic{color:var(--kit-soft)}"""

_OVERLAYS = """dialog{color:var(--kit-ink);border:1px solid var(--kit-line);background:var(--kit-card);padding:0;opacity:0;transition:opacity .25s,transform var(--kit-ms) var(--kit-spring),overlay .25s allow-discrete,display .25s allow-discrete}
dialog[open]{opacity:1}html:has(dialog[open]){overflow:hidden}
.kit-dialog{margin:auto;width:min(var(--kit-dw,520px),calc(100vw - 2rem));max-height:85vh;border-radius:calc(var(--kit-r)*1.5);box-shadow:0 40px 90px -30px rgba(0,0,0,.55);overflow:auto;transform:translateY(14px) scale(.96)}
.kit-d-s{--kit-dw:380px}.kit-d-l{--kit-dw:760px}.kit-d-xl{--kit-dw:1000px}
.kit-drawer{position:fixed;inset-block:0;inset-inline:auto 0;margin:0;height:100dvh;max-height:100dvh;width:min(380px,88vw);max-width:88vw;border-block:0;overflow:auto;transform:translateX(100%)}
.kit-drawer.kit-from-start{inset-inline:0 auto;transform:translateX(-100%)}[dir=rtl] .kit-drawer{transform:translateX(-100%)}[dir=rtl] .kit-drawer.kit-from-start{transform:translateX(100%)}
.kit-drawer.kit-from-up{inset:0 0 auto 0;width:100vw;max-width:100vw;height:auto;transform:translateY(-100%)}.kit-drawer.kit-from-down{inset:auto 0 0 0;width:100vw;max-width:100vw;height:auto;max-height:80dvh;transform:translateY(100%)}
dialog.kit-dialog[open][open],dialog.kit-drawer[open][open]{transform:none}
@starting-style{dialog[open]{opacity:0}dialog.kit-dialog[open][open]{transform:translateY(14px) scale(.96)}dialog.kit-drawer[open][open]{transform:translateX(100%)}dialog.kit-drawer.kit-from-start[open][open],[dir=rtl] dialog.kit-drawer[open][open]{transform:translateX(-100%)}dialog.kit-drawer.kit-from-down[open][open]{transform:translateY(100%)}dialog.kit-drawer.kit-from-up[open][open]{transform:translateY(-100%)}[dir=rtl] dialog.kit-drawer.kit-from-start[open][open]{transform:translateX(100%)}}
dialog::backdrop{background:rgba(6,12,10,.55);backdrop-filter:blur(3px);opacity:0;transition:opacity .25s,overlay .25s allow-discrete,display .25s allow-discrete}dialog[open]::backdrop{opacity:1}@starting-style{dialog[open]::backdrop{opacity:0}}
.kit-window-head{display:flex;align-items:center;justify-content:space-between;gap:1rem;padding:1.1rem 1.25rem .25rem}.kit-window-body{display:flex;flex-direction:column;gap:.85rem;padding:.75rem 1.25rem 1.5rem}
.kit-command .kit-input{width:100%}.kit-results{list-style:none;padding:0;max-height:50vh;overflow:auto}
.kit-tip{position:relative;display:inline-flex;cursor:help;border-bottom:1px dotted var(--kit-soft)}.kit-tip-text{position:absolute;bottom:calc(100% + 8px);inset-inline-start:0;width:max-content;max-width:min(260px,70vw);transform:translateY(4px);padding:.3rem .65rem;border-radius:8px;background:var(--kit-ink);color:var(--kit-bg);font-size:.8rem;line-height:1.5;opacity:0;transition:.18s;pointer-events:none;z-index:30}
.kit-tip:hover .kit-tip-text,.kit-tip:focus-within .kit-tip-text,.kit-tip:focus-visible .kit-tip-text{opacity:1;transform:none}
.kit-accordion{width:100%;border:1px solid var(--kit-line);border-radius:calc(var(--kit-r)*1.2);background:var(--kit-card);overflow:hidden}.kit-fold+.kit-fold{border-top:1px solid var(--kit-line)}
.kit-fold summary:focus-visible{outline-offset:-4px}.kit-fold summary{display:flex;align-items:center;justify-content:space-between;gap:1rem;padding:1rem 1.25rem;font-weight:650;cursor:pointer;list-style:none}.kit-fold summary::-webkit-details-marker{display:none}
.kit-fold summary .kit-ic{color:var(--kit-soft);transition:transform var(--kit-ms) var(--kit-spring)}.kit-fold[open] summary .kit-ic{transform:rotate(180deg)}.kit-fold-body{padding:0 1.25rem 1.1rem;color:var(--kit-soft)}
.kit-fold::details-content{opacity:0;block-size:0;overflow:hidden;transition:opacity .3s,block-size .3s,content-visibility .3s allow-discrete}.kit-fold[open]::details-content{opacity:1;block-size:auto}
.kit-carousel{width:100%;min-width:0;display:flex;flex-direction:column;gap:.5rem}.kit-track{list-style:none;padding:.25rem .1rem 1rem;display:flex;gap:1rem;overflow-x:auto;scroll-snap-type:x mandatory;scrollbar-width:thin}
.kit-slide{flex:0 0 min(320px,84%);scroll-snap-align:start;display:flex}.kit-arrows{display:flex;gap:.25rem;justify-content:flex-end}[dir=rtl] .kit-arrows .kit-ic{transform:scaleX(-1)}.kit-track{scrollbar-color:color-mix(in srgb,var(--kit-ink) 22%,transparent) transparent}"""

_FORMS = """.kit-form{display:flex;flex-direction:column;gap:1.1rem;width:100%;max-width:520px}.kit-form>.kit-btn{align-self:stretch}.kit-field{display:flex;flex-direction:column;gap:.35rem}.kit-label{font-weight:650;font-size:.92rem}
.kit-input{width:100%;min-height:44px;padding:.55rem .85rem;border:1px solid var(--kit-edge);border-radius:var(--kit-r);background:var(--kit-card);transition:border-color .2s,box-shadow .2s}
.kit-input:hover{border-color:color-mix(in srgb,var(--kit-ink) 55%,var(--kit-edge))}.kit-input:focus-visible{outline:2px solid transparent;border-color:var(--kit-brand);box-shadow:0 0 0 3px color-mix(in srgb,var(--kit-brand) 30%,transparent)}
textarea.kit-input{min-height:110px;resize:vertical}.kit-field [aria-invalid]{border-color:var(--kit-bad)}.kit-hint{font-size:.83rem;color:var(--kit-soft)}
.kit-wrong{display:flex;gap:.35rem;align-items:center;font-size:.84rem;color:var(--kit-bad);font-weight:600}
.kit-choices{display:flex;flex-wrap:wrap;gap:.75rem}.kit-choice{display:inline-flex;gap:.55rem;align-items:center;cursor:pointer}.kit-choice input{width:18px;height:18px;accent-color:var(--kit-brand)}
.kit-switch input{appearance:none;width:42px;height:24px;border-radius:99px;background:var(--kit-edge);position:relative;transition:background-color .25s;cursor:pointer}
.kit-switch input::before{content:"";position:absolute;top:3px;inset-inline-start:3px;width:18px;height:18px;border-radius:50%;background:#fff;box-shadow:0 1px 3px rgba(0,0,0,.35);transition:inset-inline-start var(--kit-ms) var(--kit-spring)}
.kit-switch input:checked{background:var(--kit-brand)}.kit-switch input:checked::before{inset-inline-start:21px}input[type=range].kit-input{border:0;background:transparent;padding:0;accent-color:var(--kit-brand)}input[type=range].kit-input:focus-visible{outline:3px solid var(--kit-brand-ink)}
select.kit-input{appearance:none;background-image:linear-gradient(45deg,transparent calc(50% - 1px),var(--kit-soft) 0 calc(50% + 1px),transparent 0),linear-gradient(-45deg,transparent calc(50% - 1px),var(--kit-soft) 0 calc(50% + 1px),transparent 0);background-position:calc(100% - 18px) 50%,calc(100% - 12px) 50%;background-size:6px 6px;background-repeat:no-repeat;padding-inline-end:2.2rem}
[dir=rtl] select.kit-input{background-position:12px 50%,18px 50%}
.kit-table-wrap{width:100%;overflow:auto;border:1px solid var(--kit-line);border-radius:var(--kit-r);background:var(--kit-card)}.kit-table{width:100%;border-collapse:collapse;font-size:.92rem}
.kit-table th,.kit-table td{padding:.7rem 1rem;text-align:start;border-bottom:1px solid var(--kit-line);white-space:nowrap}.kit-table th{font-size:.8rem;color:var(--kit-soft);font-weight:700;background:color-mix(in srgb,var(--kit-ink) 3%,var(--kit-card))}
.kit-table tbody tr{transition:background-color .15s}.kit-table tbody tr:hover{background:color-mix(in srgb,var(--kit-brand) 6%,transparent)}.kit-table tbody tr:last-child td{border-bottom:0}.kit-table td{unicode-bidi:plaintext}.kit-table .kit-num{font-variant-numeric:tabular-nums;text-align:end}[dir=rtl] .kit-table td{text-align:right}[dir=rtl] .kit-table td.kit-num{text-align:left}
.kit-table caption{text-align:start;padding:.8rem 1rem;font-weight:700}.kit-sort{display:inline-flex;align-items:center;gap:.3rem;color:inherit;text-decoration:none}.kit-sort:hover{color:var(--kit-ink)}th[aria-sort=ascending] .kit-ic{transform:rotate(180deg)}"""

def _each(n: int, make: fn(int) -> str) -> str: return "".join([make(i) for i in range(n)])
def _delay(i: int) -> str: return f".kit-d{i}{{animation-delay:{i * 70}ms}}"
def _staggered(i: int) -> str: return f".kit-stagger>:nth-child({i + 1}){{animation-delay:{i * 80}ms}}"
def _later(i: int) -> str: return f".kit-reveal.kit-d{i}{{animation-range:entry {i * 4}% entry {60 + i * 4}%}}"
def _letter(i: int) -> str: return f".kit-k{i}{{animation-delay:{i * 38}ms}}"
def _digit(i: int) -> str: return f".kit-n{i}{{transform:translateY(-{i}em)}}"
def _slot(i: int) -> str: return f".kit-slot{i + 1}{{view-transition-name:kit-slot{i + 1}}}"
def _gone(i: int) -> str: return f".kit-gone-{i + 1}{{animation:kit-rise .45s var(--kit-spring) both,kit-leave .35s ease {i + 1}s forwards}}"
def _gone_still(i: int) -> str: return f".kit-toast.kit-gone-{i + 1}{{animation:kit-leave 1ms linear {i + 1}s forwards!important}}"

_KEYFRAMES = """@keyframes kit-rise{from{opacity:0;transform:translateY(22px)}}@keyframes kit-fall{from{opacity:0;transform:translateY(-22px)}}@keyframes kit-from-start{from{opacity:0;transform:translateX(-34px)}}@keyframes kit-from-end{from{opacity:0;transform:translateX(34px)}}
@keyframes kit-spin{to{transform:rotate(1turn)}}@keyframes kit-shimmer{from{background-position:100% 0}to{background-position:-100% 0}}@keyframes kit-leave{to{opacity:0;transform:translateY(16px);visibility:hidden}}
@keyframes kit-focus{from{opacity:0;filter:blur(10px);transform:translateY(10px)}}@keyframes kit-appear{from{opacity:0}}@keyframes kit-roll{from{transform:translateY(0)}}@keyframes kit-marquee{to{transform:translateX(-50%)}}@keyframes kit-marquee-rtl{to{transform:translateX(50%)}}
@keyframes kit-grow-x{to{transform:scaleX(1)}}@keyframes kit-shift{from{transform:translateY(var(--kit-shift))}to{transform:translateY(calc(var(--kit-shift)*-1))}}@keyframes kit-turn{to{--kit-a:360deg}}
@property --kit-a{syntax:"<angle>";inherits:false;initial-value:0deg}"""

_MOVE = """.kit-toast{animation:kit-rise .45s var(--kit-spring) both}.kit-enter,.kit-stagger>*{animation:kit-rise .7s var(--kit-spring) both}.kit-enter.kit-from-down{animation-name:kit-fall}.kit-enter.kit-from-start{animation-name:kit-from-start}.kit-enter.kit-from-end{animation-name:kit-from-end}
.kit-spinner{animation:kit-spin .8s linear infinite}.kit-skeleton i{animation:kit-shimmer 1.4s linear infinite}
.kit-scroll{position:fixed;top:0;inset-inline:0;height:3px;z-index:50;background:var(--kit-tc,var(--kit-brand));transform:scaleX(0);transform-origin:0 0}[dir=rtl] .kit-scroll{transform-origin:100% 0}
.kit-lift{transition:transform var(--kit-ms) var(--kit-spring)}.kit-lift:hover{transform:translateY(-6px)}
.kit-shine{position:relative;overflow:hidden;border-radius:var(--kit-r)}.kit-shine::after{content:"";position:absolute;inset:0;pointer-events:none;background:linear-gradient(110deg,transparent 35%,rgba(255,255,255,.4) 50%,transparent 65%);transform:translateX(-120%)}.kit-shine:hover::after{transform:translateX(120%);transition:transform .8s ease}
.kit-beam{position:relative;width:100%;border-radius:calc(var(--kit-r)*1.35);padding:2px;background:conic-gradient(from var(--kit-a),var(--kit-line) 0 62%,var(--kit-brand) 78%,var(--kit-accent) 90%,var(--kit-line) 100%);animation:kit-turn 4s linear infinite}.kit-beam>*{border-color:transparent;border-radius:calc(var(--kit-r)*1.35 - 2px)}
.kit-draw path,.kit-draw circle{stroke-dasharray:1;animation:kit-draw 1.4s ease both}
.kit-marquee-in{animation:kit-marquee var(--kit-mt,28s) linear infinite}[dir=rtl] .kit-marquee-in{animation-name:kit-marquee-rtl}.kit-reverse .kit-marquee-in{animation-direction:reverse}.kit-marquee:hover .kit-marquee-in{animation-play-state:paused}
.kit-gradient{background:linear-gradient(100deg,var(--kit-brand-ink),var(--kit-accent),var(--kit-brand-ink));background-size:220% 100%;-webkit-background-clip:text;background-clip:text;color:transparent;animation:kit-shimmer 7s linear infinite}
.kit-blurword{display:inline-block;animation:kit-focus .8s var(--kit-spring) both}.kit-letter{animation:kit-appear .01s linear both}
.kit-digit>span{animation:kit-roll 1.6s var(--kit-spring) both}
.kit-spot{position:relative;width:100%;border-radius:calc(var(--kit-r)*1.35);isolation:isolate}.kit-spot::after{content:"";position:absolute;inset:0;border-radius:inherit;pointer-events:none;opacity:0;transition:opacity .3s;background:radial-gradient(260px circle at var(--kit-x,50%) var(--kit-y,50%),color-mix(in srgb,var(--kit-brand) 22%,transparent),transparent 70%)}.kit-spot:hover::after{opacity:1}
.kit-tilt{width:100%;transition:transform .2s ease-out;transform:perspective(900px) rotateX(var(--kit-rx,0deg)) rotateY(var(--kit-ry,0deg))}.kit-magnet{display:inline-block;transition:transform .2s ease-out;transform:translate(var(--kit-mx,0px),var(--kit-my,0px))}"""

# The shape of the things that move: the same whether they move or not
_SHAPES = """.kit-marquee{width:100%;overflow:hidden;-webkit-mask-image:linear-gradient(90deg,transparent,#000 10%,#000 90%,transparent);mask-image:linear-gradient(90deg,transparent,#000 10%,#000 90%,transparent)}
.kit-marquee-in{display:flex;width:max-content}.kit-marquee-in>div{display:flex;align-items:center;gap:3rem;padding-inline-end:3rem}.kit-speed-s{--kit-mt:46s}.kit-speed-l{--kit-mt:16s}
.kit-ticker{display:inline-flex;direction:ltr;unicode-bidi:isolate;line-height:1;font-variant-numeric:tabular-nums}.kit-ticker>span[aria-hidden]{display:inline-flex;align-items:flex-end}.kit-digit{display:inline-block;height:1em;overflow:hidden}.kit-digit>span{display:flex;flex-direction:column}.kit-digit b{height:1em;font-weight:inherit}
@media (prefers-reduced-motion:reduce){.kit-marquee-in{width:auto;flex-wrap:wrap;justify-content:center}.kit-marquee-in>div{flex-wrap:wrap;justify-content:center;gap:1rem 2.5rem;padding-inline-end:0}.kit-marquee-in>div[aria-hidden]{display:none}}"""

_SCROLL = """@supports (animation-timeline:view()){.kit-reveal{animation:kit-rise 1ms linear both;animation-timeline:view();animation-range:entry 0% entry 60%}.kit-reveal.kit-from-down{animation-name:kit-fall}.kit-reveal.kit-from-start{animation-name:kit-from-start}.kit-reveal.kit-from-end{animation-name:kit-from-end}
.kit-parallax{animation:kit-shift linear both;animation-timeline:view()}.kit-depth1{--kit-shift:10px}.kit-depth2{--kit-shift:24px}.kit-depth3{--kit-shift:40px}.kit-depth4{--kit-shift:64px}.kit-scroll{animation:kit-grow-x linear both;animation-timeline:scroll()}}"""

_STILL = "@media (prefers-reduced-motion:reduce){*,*::before,*::after{animation-duration:1ms!important;animation-delay:0ms!important;animation-iteration-count:1!important;transition-duration:1ms!important;scroll-behavior:auto!important}}"
_STILL_FOLD = "@media (prefers-reduced-motion:reduce){.kit-fold::details-content{transition-duration:1ms!important}}"     # its own rule: a browser without it drops the whole list

# The whole sheet. Everything that moves stands inside "prefers-reduced-motion: no-preference" or is switched off by the rule at the end.
def stylesheet(t: Theme) -> str:
    collapse = ("@media(max-width:900px){.kit-grid.kit-c3,.kit-grid.kit-c4,.kit-grid.kit-c5,.kit-grid.kit-c6{--kit-cols:2}}@media(max-width:620px){.kit-grid.kit-grid{--kit-cols:1}}")
    scales = (_each(13, lambda i: f".kit-p{i}{{padding:{i * 4}px}}") + _each(13, lambda i: f".kit-g{i}{{gap:{i * 4}px}}") + _each(6, lambda i: f".kit-c{i + 1}{{--kit-cols:{i + 1}}}"))
    delays = _each(12, _delay) + _each(12, _staggered) + ".kit-stagger>:nth-child(n+13){animation-delay:960ms}" + _each(80, _letter) + _each(12, _slot)
    move = "@media (prefers-reduced-motion:no-preference){" + _MOVE + delays + _SCROLL + _each(12, _later) + _each(10, _gone) + "}"
    shapes = _SHAPES + _each(10, _digit)
    turn = "@view-transition{navigation:auto}" if t.transitions else ""
    return (_tokens(t) + turn + _BASE + scales + collapse + _BUTTONS + _NAVIGATION + _CONTENT + _OVERLAYS + _FORMS + charts._CSS + _KEYFRAMES + shapes + move + _STILL + _STILL_FOLD
            + _each(10, lambda i: "@media (prefers-reduced-motion:reduce){" + _gone_still(i) + "}") + t.extra)
