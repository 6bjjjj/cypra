# The components of a page: layout, text, actions, navigation, marketing, feedback and overlays. Each is a function that returns Html; its parts are other
# Html or texts (always escaped). Choices are enums, so a wrong one is found by `cypra check`. No component takes a class, a style or markup of the program.
from web.core import Html, Tone, Size, Look, Side, render, node, classes, anchor, step, tone_name, size_name, look_name, side_name
from web._markup import attr, el
from web.secure import safe_url, local_path
from web.icons import icon as draw
from web.charts import sparkline
import math

struct Nav:
    label: str
    href: str
    icon: str = ""

# ---------------------------------------------------------------- layout

def box(*parts, pad: int = 4, tone: Tone = Tone.PLAIN) -> Html: return el("div", classes("kit-box", f"kit-p{step(pad, 0, 12, 'pad')}", "" if tone == Tone.PLAIN else f"kit-tone-{tone_name(tone)}"), node(parts))
def stack(*parts, gap: int = 3) -> Html: return el("div", f"kit-stack kit-g{step(gap, 0, 12, 'gap')}", node(parts))
def row(*parts, gap: int = 3, top: bool = False, spread: bool = False) -> Html: return el("div", classes("kit-row", f"kit-g{step(gap, 0, 12, 'gap')}", "kit-top" if top else "", "kit-spread" if spread else ""), node(parts))
def grid(*parts, cols: int = 3, gap: int = 4) -> Html: return el("div", f"kit-grid kit-c{step(cols, 1, 6, 'cols')} kit-g{step(gap, 0, 12, 'gap')}", node(parts))
def section(*parts, title: str = "", id: str = "", width: Size = Size.L) -> Html:
    head = f'<h2 class="kit-section-title">{render(title)}</h2>' if title else ""
    if id:                                               # the page has it as it is, so that a link to "#prices" finds it
        anchor(id)
        if id.startswith("kit-"): raise ValueError(f"ids that begin with kit- belong to the kit: {id!r}")
    return el("section", f"kit-section kit-w-{size_name(width)}", Html(head + render(parts)), attr("id", id) if id else "")
def content(*parts) -> Html: return el("main", "kit-main", node(parts), ' id="kit-main"')
def split(side, main) -> Html: return Html(f'<div class="kit-split"><aside class="kit-side">{render(side)}</aside><main class="kit-main" id="kit-main">{render(main)}</main></div>')

# ---------------------------------------------------------------- text and actions

def heading(*parts, level: int = 2) -> Html: return el(f"h{step(level, 1, 4, 'level')}", f"kit-h{level}", node(parts))
def text(*parts, tone: Tone = Tone.PLAIN, size: Size = Size.M) -> Html: return el("p", classes("kit-text", "" if tone == Tone.PLAIN else f"kit-ink-{tone_name(tone)}", "" if size == Size.M else f"kit-text-{size_name(size)}"), node(parts))
def code(s: str) -> Html: return el("pre", "kit-code", el("code", "", node(s)), ' tabindex="0"')
def kbd(s: str) -> Html: return el("kbd", "kit-kbd", node(s))
def link(label, href: str, current: bool = False) -> Html: return el("a", "kit-link", node(label), attr("href", safe_url(href)) + (' aria-current="page"' if current else ""))

def _mark(name: str) -> str: return draw(name, 18).markup if name else ""

# A link when there is `href`, a button that opens the dialog, drawer or search with the id `opens` (a menu has its own button), and otherwise the button that sends a form
def button(label, href: str = "", look: Look = Look.SOLID, tone: Tone = Tone.BRAND, size: Size = Size.M, icon: str = "", opens: str = "") -> Html:
    kind = classes("kit-btn", f"kit-{look_name(look)}", f"kit-t-{tone_name(tone)}", "" if size == Size.M else f"kit-btn-{size_name(size)}")
    inner = Html(_mark(icon) + f"<span>{render(label)}</span>")
    if href: return el("a", kind, inner, attr("href", safe_url(href)))
    if opens:
        to = anchor(opens)
        return el("button", kind, inner, f' type="button" command="show-modal" commandfor="{to}" data-kit="open" data-target="{to}"')
    return el("button", kind, inner, ' type="submit"')

def copy_button(value: str, label: str = "Copy") -> Html: return el("button", "kit-btn kit-soft kit-t-brand kit-btn-s", Html(f"<span>{render(label)}</span>"), ' type="button" data-kit="copy"' + attr("data-value", value))

# A picture is a file of this site, by its path: the policy of the pages lets nothing else in. Otherwise its words `alt` stand there, as for a picture that is missing.
def image(src: str, alt: str, width: int, height: int, lazy: bool = True) -> Html:
    if local_path(src) == "/": return Html(f'<span class="kit-image" role="img"{attr("aria-label", alt)}>{render(alt)}</span>')
    wait = ' loading="lazy" decoding="async"' if lazy else ""
    return Html(f'<img class="kit-image"{attr("src", local_path(src))}{attr("alt", alt)} width="{width}" height="{height}"{wait}>')

# ---------------------------------------------------------------- navigation

def _nav_link(l: Nav, here: str, cls: str) -> str:
    now = ' aria-current="page"' if l.href == here else ""
    return f'<a class="{cls}"{attr("href", safe_url(l.href))}{now}>{_mark(l.icon)}<span>{render(l.label)}</span></a>'

# A bar on top. Small screens get a button that opens the links, without any script.
def navbar(brand: str, links: list[Nav] = [], actions=None, sticky: bool = True, here: str = "") -> Html:
    wide = "".join([_nav_link(l, here, "kit-navlink") for l in links])
    sheet = ""
    burger = ""
    if links:
        burger = f'<button class="kit-burger" type="button" popovertarget="kit-nav-menu" aria-label="Menu">{draw("menu", 22).markup}</button>'
        sheet = f'<nav class="kit-sheet" popover id="kit-nav-menu" aria-label="Menu">{wide}</nav>'
    return Html(f'<header class="{classes("kit-nav", "kit-sticky" if sticky else "")}"><div class="kit-nav-in"><a class="kit-brand" href="/">{render(brand)}</a>'
                f'<nav class="kit-navlinks" aria-label="Main">{wide}</nav><div class="kit-actions">{render(actions)}{burger}</div></div>{sheet}</header>')

def sidebar(brand: str, links: list[Nav], here: str = "") -> Html:
    items = "".join([_nav_link(l, here, "kit-side-link") for l in links])
    return Html(f'<div class="kit-sidebar"><a class="kit-brand" href="/">{render(brand)}</a><nav aria-label="Main">{items}</nav></div>')

def breadcrumbs(links: list[Nav]) -> Html:
    items = ""
    for i, l in enumerate(links):
        now = ' aria-current="page"' if i == len(links) - 1 else ""
        items += f'<li><a{attr("href", safe_url(l.href))}{now}>{render(l.label)}</a></li>'
    return Html(f'<nav class="kit-crumbs" aria-label="Breadcrumb"><ol>{items}</ol></nav>')

# Tabs are links to pages: they work without script and keep their place in the history
def tabs(links: list[Nav], here: str = "") -> Html: return Html(f'<nav class="kit-tabs" aria-label="Sections">{"".join([_nav_link(l, here, "kit-tab") for l in links])}</nav>')

def pagination(page: int, pages: int, base: str) -> Html:
    pages = max(pages, 1)
    page = max(1, min(page, pages))
    sep = "&" if "?" in base else "?"
    out = ""
    for p in range(max(1, page - 2), min(pages, page + 2) + 1):
        now = ' aria-current="page"' if p == page else ""
        out += f'<a class="kit-page"{attr("href", safe_url(f"{base}{sep}page={p}"))}{now}>{p}</a>'
    return Html(f'<nav class="kit-pages" aria-label="Pages">{out}</nav>')

def menu(id: str, label: str, links: list[Nav]) -> Html:
    to = anchor(id)
    items = "".join([_nav_link(l, "", "kit-menu-link") for l in links])
    return Html(f'<div class="kit-menu"><button class="kit-btn kit-ghost kit-t-plain" type="button" popovertarget="{to}"><span>{render(label)}</span>{draw("chevron-down", 16).markup}</button>'
                f'<div class="kit-pop" popover id="{to}">{items}</div></div>')

def footer(*parts) -> Html: return el("footer", "kit-footer", el("div", "kit-footer-in", node(parts)))

# ---------------------------------------------------------------- marketing and content

def hero(title, lead: str, *actions, eyebrow=None, art=None) -> Html:
    top = f'<p class="kit-eyebrow">{render(eyebrow)}</p>' if eyebrow is not None else ""
    pic = f'<div class="kit-hero-art">{render(art)}</div>' if art is not None else ""
    bar = f'<div class="kit-row kit-g3 kit-hero-actions">{render(actions)}</div>' if actions else ""
    return Html(f'<section class="{classes("kit-hero", "kit-hero-split" if art is not None else "")}"><div class="kit-hero-words">{top}<h1 class="kit-hero-title">{render(title)}</h1>'
                f'<p class="kit-hero-lead">{render(lead)}</p>{bar}</div>{pic}</section>')

# `level`: of its title among the headings of the page, for those who go through a page by them; it looks the same
def _title(words: str, level: int, cls: str) -> str:
    n = step(level, 1, 6, "level")
    return f'<h{n} class="{cls}">{render(words)}</h{n}>'
def feature(icon: str, title: str, body: str, level: int = 3) -> Html: return Html(f'<article class="kit-card kit-feature"><span class="kit-feature-icon">{draw(icon, 24).markup}</span>{_title(title, level, "kit-h3")}<p class="kit-ink-soft">{render(body)}</p></article>')

def price(name: str, amount: str, period: str, perks: list[str], action, best: bool = False, level: int = 3) -> Html:
    items = "".join([f'<li>{draw("check", 18).markup}<span>{render(p)}</span></li>' for p in perks])
    ribbon = '<span class="kit-badge kit-tone-brand kit-ribbon">Popular</span>' if best else ""
    return Html(f'<article class="{classes("kit-card", "kit-price", "kit-best" if best else "")}">{ribbon}{_title(name, level, "kit-h3")}'
                f'<p class="kit-amount"><b>{render(amount)}</b><span>/ {render(period)}</span></p><ul class="kit-perks">{items}</ul><div class="kit-price-action">{render(action)}</div></article>')

def quote(words: str, who: str, role: str = "") -> Html:
    sub = f"<span>{render(role)}</span>" if role else ""
    return Html(f'<figure class="kit-card kit-quote"><blockquote><p>{render(words)}</p></blockquote><figcaption>{avatar(who).markup}<span class="kit-who"><b>{render(who)}</b>{sub}</span></figcaption></figure>')

def logos(*parts) -> Html: return Html('<div class="kit-logos">' + "".join([f"<span>{render(p)}</span>" for p in parts]) + "</div>")

def cta(title: str, action, lead: str = "") -> Html:
    sub = f'<p class="kit-cta-lead">{render(lead)}</p>' if lead else ""
    return Html(f'<section class="kit-cta"><h2 class="kit-cta-title">{render(title)}</h2>{sub}<div class="kit-row kit-g3 kit-center">{render(action)}</div></section>')

def card(*parts, title: str = "", note: str = "", level: int = 3) -> Html:
    top = _title(title, level, "kit-h4") if title else ""
    below = f'<p class="kit-ink-soft">{render(note)}</p>' if note else ""
    head = f'<header class="kit-card-head">{top}{below}</header>' if title or note else ""
    return Html(f'<article class="kit-card">{head}{render(parts)}</article>')

# `good`: the direction that is good news (Side.DOWN for refunds or waiting times)
def stat(label: str, value: str, change: str = "", trend: list[float] = [], good: Side = Side.UP) -> Html:
    move = ""
    if change:
        tone = "good" if change.startswith("-") == (good == Side.DOWN) else "bad"
        move = f'<span class="kit-badge kit-tone-{tone}">{render(change)}</span>'
    line = sparkline(trend, 1, label).markup if trend else ""
    return Html(f'<article class="kit-card kit-stat"><p class="kit-ink-soft">{render(label)}</p><p class="kit-stat-value">{render(value)}{move}</p>{line}</article>')

def badge(label: str, tone: Tone = Tone.PLAIN) -> Html: return el("span", f"kit-badge kit-tone-{tone_name(tone)}", node(label))

def avatar(name: str, src: str = "", size: Size = Size.M) -> Html:
    cls = f"kit-avatar kit-av-{size_name(size)}"
    if local_path(src) != "/": return Html(f'<img class="{cls}"{attr("src", local_path(src))}{attr("alt", name)} loading="lazy" width="40" height="40">')
    letters = "".join([w[0] for w in name.split()[:2]]).upper()
    return Html(f'<span class="{cls}" role="img"{attr("aria-label", name)}><span aria-hidden="true">{render(letters)}</span></span>')

# ---------------------------------------------------------------- feedback

def alert(*parts, tone: Tone = Tone.SOFT, title: str = "") -> Html:
    head = f"<strong>{render(title)}</strong>" if title else ""
    mark = {"good": "check", "warn": "alert", "bad": "alert"}.get(tone_name(tone), "info")
    role = "alert" if tone == Tone.BAD else "status"
    return Html(f'<div class="kit-alert kit-tone-{tone_name(tone)}" role="{role}">{draw(mark, 20).markup}<div>{head}<div>{render(parts)}</div></div></div>')

# A short note at the edge of the screen. It leaves by itself after `seconds` (1 to 10); warnings and errors stay.
def toast(message: str, tone: Tone = Tone.GOOD, seconds: int = 5) -> Html:
    stays = tone == Tone.WARN or tone == Tone.BAD
    wait = "" if stays else f" kit-gone-{step(seconds, 1, 10, 'seconds')}"
    mark = "alert" if stays else "check"
    return Html(f'<div class="kit-toast kit-tone-{tone_name(tone)}{wait}" role="status">{draw(mark, 20).markup}<span>{render(message)}</span></div>')

def progress(value: float, label: str, max: float = 100.0) -> Html:
    if not math.isfinite(value) or not math.isfinite(max) or max <= 0.0: raise ValueError(f"no progress can be shown for {value:g} of {max:g}")
    return Html(f'<label class="kit-progress"><span>{render(label)}</span><progress value="{value:g}" max="{max:g}">{value:g}</progress></label>')
def spinner(label: str) -> Html: return Html(f'<span class="kit-spinner" role="status"><span class="kit-sr">{render(label)}</span></span>')
def skeleton(lines: int = 3) -> Html: return Html('<div class="kit-skeleton" aria-hidden="true">' + '<i></i>' * step(lines, 1, 12, "lines") + "</div>")
def empty_state(title: str, body: str, action=None, level: int = 3) -> Html: return Html(f'<div class="kit-empty">{draw("box", 34).markup}{_title(title, level, "kit-h3")}<p class="kit-ink-soft">{render(body)}</p>{render(action)}</div>')

# ---------------------------------------------------------------- overlays

def _window(to: str, title: str, body: str, kind: str) -> Html:
    close = f'<form method="dialog"><button class="kit-x" aria-label="Close">{draw("x", 20).markup}</button></form>'
    return Html(f'<dialog class="{kind}" id="{to}" aria-labelledby="{to}-title" closedby="any"><div class="kit-window-head"><h2 class="kit-h3" id="{to}-title">{render(title)}</h2>{close}</div>'
                f'<div class="kit-window-body">{body}</div></dialog>')

# Opened by button(..., opens="name"); Esc, the cross and a click outside close it
def dialog(id: str, title: str, *parts, size: Size = Size.M) -> Html: return _window(anchor(id), title, render(parts), f"kit-dialog kit-d-{size_name(size)}")
def drawer(id: str, title: str, *parts, side: Side = Side.END) -> Html: return _window(anchor(id), title, render(parts), f"kit-drawer kit-from-{side_name(side)}")

def popover(id: str, label: str, *parts) -> Html:
    to = anchor(id)
    return Html(f'<div class="kit-menu"><button class="kit-btn kit-soft kit-t-plain" type="button" popovertarget="{to}"><span>{render(label)}</span></button><div class="kit-pop" popover id="{to}">{render(parts)}</div></div>')

def tooltip(part, tip: str) -> Html:
    inside = render(part)
    reach = "" if "<button" in inside or "<a " in inside or "<input" in inside else ' tabindex="0"'    # what can be focused already keeps its own stop
    return Html(f'<span class="kit-tip"{reach}>{inside}<span class="kit-tip-text" role="tooltip">{render(tip)}</span></span>')

# One question and its answer. Folds of the same `group` close each other.
def fold(title: str, *parts, open: bool = False, group: str = "") -> Html:
    name = attr("name", anchor(group)) if group else ""
    return Html(f'<details class="kit-fold"{name}{" open" if open else ""}><summary><span>{render(title)}</span>{draw("chevron-down", 18).markup}</summary><div class="kit-fold-body">{render(parts)}</div></details>')
def accordion(*folds) -> Html: return Html('<div class="kit-accordion">' + render(folds) + "</div>")

def carousel(*slides, label: str) -> Html:
    items = "".join([f'<li class="kit-slide">{render(s)}</li>' for s in slides])
    arrows = (f'<div class="kit-arrows"><button class="kit-x" type="button" data-kit="prev" aria-label="Previous">{draw("arrow-left", 20).markup}</button>'
              f'<button class="kit-x" type="button" data-kit="next" aria-label="Next">{draw("arrow-right", 20).markup}</button></div>')
    return Html(f'<div class="kit-carousel"{attr("aria-label", label)} role="region"><ul class="kit-track" tabindex="0">{items}</ul>{arrows}</div>')

# A search over links, opened by button(..., opens="name"). Without script it lists all of them.
def command(id: str, links: list[Nav], placeholder: str = "Search") -> Html:
    items = "".join([f'<li>{_nav_link(l, "", "kit-menu-link")}</li>' for l in links])
    box_ = f'<input class="kit-input" type="search" data-kit="filter"{attr("placeholder", placeholder)}{attr("aria-label", placeholder)} autocomplete="off" autofocus><ul class="kit-results">{items}</ul>'
    return _window(anchor(id), placeholder, box_, "kit-dialog kit-command")
