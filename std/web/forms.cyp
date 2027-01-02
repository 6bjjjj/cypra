# Forms. One description of the fields makes both the page and the checks on the server, so that they cannot disagree.
#
#     def signup() -> Form: return Form("/signup", [Field("email", "Email", Kind.EMAIL), Field("password", "Password", Kind.PASSWORD, low=12)])
#     app.form(signup(), view, create)         # view(ctx, state) -> answer, create(ctx, state) -> the path to go to ("" shows the form again)
import datetime, http, math
from web.core import Html, Look, render, look_name
from web._markup import attr
from web.secure import local_path
from web.icons import icon

enum Kind:
    TEXT
    EMAIL
    PASSWORD
    NUMBER
    DATE
    AREA
    SELECT
    RADIOS
    CHECKBOX
    SWITCH
    RANGE

struct Field:
    name: str
    label: str
    kind: Kind = Kind.TEXT
    required: bool = True
    low: int = 0                 # of the length of a text, or of a number
    high: int = 200
    options: list[str] = []      # of a SELECT or RADIOS
    hint: str = ""
    auto: str = ""               # what a password manager fills in: "new-password" for a new one

struct Form:
    action: str
    fields: list[Field]
    submit: str = "Send"

    def get(self, name: str) -> Field:
        for f in self.fields:
            if f.name == name: return f
        raise ValueError(f"the form has no field {name!r}")

class State:
    values: dict[str, str] = {}
    errors: dict[str, str] = {}
    token: str = ""
    action: str = ""             # where the form is sent, when the path of the form has parts such as {id}
    def get(self, name: str) -> str: return self.values.get(name, "")
    def fail(self, name: str, message: str): self.errors[name] = message
    def ok(self) -> bool: return not self.errors

# A form and its fields come from the program, so a mistake in them stops it rather than a visitor's request
def check(spec: Form):
    if local_path(spec.action) != spec.action or "?" in spec.action: raise ValueError(f"the action of a form is a path of the site, not {spec.action!r}")
    seen: list[str] = []
    for f in spec.fields:
        if not f.name or not all(c.isascii() and c.isalnum() or c in "_-" for c in f.name) or f.name == "_token" or f.name in seen: raise ValueError(f"not a name of a field: {f.name!r}")
        seen.append(f.name)
        if (f.kind == Kind.SELECT or f.kind == Kind.RADIOS) and not f.options: raise ValueError(f"the field {f.name!r} needs options")
        if f.low > f.high: raise ValueError(f"the field {f.name!r} has low above high")
        if not all("a" <= c <= "z" or c == "-" for c in f.auto): raise ValueError(f"not an autocomplete: {f.auto!r}")

def _email(s: str) -> bool:
    if len(s) > 254 or s.count("@") != 1: return False
    who, _, domain = s.partition("@")
    if not who or len(who) > 64 or not domain or "." not in domain or domain.startswith(".") or domain.endswith(".") or ".." in domain: return False
    for part in domain.split("."):
        if part.startswith("-") or part.endswith("-") or not all(c > "" or c.isalnum() or c == "-" for c in part): return False
    return all(c > " " and c not in '<>()[]\\,;:"' and not "\x7f" <= c <= "\xa0" and not "\u2000" <= c <= "\u206f" for c in s)     # no spaces, no marks that turn the text around

# What is wrong with a value, "" when nothing
def _controls(v: str, lines: bool) -> bool:            # line ends in a name would end up in a header of an email or a line of a log
    for c in v:
        if (c < " " or c == "\x7f") and not (lines and c in "\n\t"): return True
        if not lines and ("\x80" <= c <= "\x9f" or c == "\u2028" or c == "\u2029"): return True      # other line ends, and commands to a terminal
    return False
def _whole(v: str) -> bool:
    d = v[1:] if v.startswith("-") else v
    return 0 < len(d) <= 18 and all("0" <= c <= "9" for c in d)

def _wrong(f: Field, v: str) -> str:
    if (f.kind == Kind.SELECT or f.kind == Kind.RADIOS) and v and v in f.options: return ""      # exactly as it was offered
    if _controls(v, f.kind == Kind.AREA): return "This value cannot be used"
    if not v or f.kind == Kind.AREA and not v.strip(): return "This field is needed" if f.required else ""
    match f.kind:
        case Kind.TEXT | Kind.AREA | Kind.PASSWORD:
            if len(v) < f.low: return f"At least {f.low} characters"
            if len(v) > f.high: return f"At most {f.high} characters"
        case Kind.EMAIL:
            if not _email(v) or len(v) > f.high: return "Not an email address"
        case Kind.NUMBER | Kind.RANGE:                              # whole numbers: int() of the value cannot fail
            if not _whole(v): return "Not a whole number"
            if not f.low <= int(v) <= f.high: return f"A number from {f.low} to {f.high}"
        case Kind.DATE:
            if len(v) != 10 or v[4] != "-" or v[7] != "-": return "Not a date"
            try: datetime.date.fromisoformat(v)
            except ValueError: return "Not a date"
        case Kind.SELECT | Kind.RADIOS:
            if v not in f.options: return "Choose one of the offered"
        case Kind.CHECKBOX | Kind.SWITCH:
            if v != "on": return "This value cannot be used"
    return ""

# Only declared fields are kept; the rest of what was sent is dropped
def validate(spec: Form, data: dict[str, str]) -> State:
    out = State({}, {}, "")
    for f in spec.fields:
        v = data.get(f.name, "")
        if f.kind == Kind.AREA: v = v.replace("\r\n", "\n").replace("\r", "\n")     # the browser counts a line end as one character
        elif f.kind != Kind.PASSWORD and f.kind != Kind.SELECT and f.kind != Kind.RADIOS: v = v.strip()
        out.values[f.name] = v
        e = _wrong(f, v)
        if e: out.errors[f.name] = e
    return out

def _type(k: Kind) -> str:
    match k:
        case Kind.EMAIL: return "email"
        case Kind.PASSWORD: return "password"
        case Kind.NUMBER: return "number"
        case Kind.DATE: return "date"
        case Kind.RANGE: return "range"
        case _: return "text"

def _control(f: Field, state: State, to: str) -> str:
    v = "" if f.kind == Kind.PASSWORD else state.get(f.name)          # a password is never sent back
    bad = f.name in state.errors
    said = [to + "-hint"] if f.hint else []
    if bad: said.append(to + "-wrong")
    about = (' aria-invalid="true"' if bad else "") + (attr("aria-describedby", " ".join(said)) if said else "")
    need = " required" if f.required else ""
    base = attr("id", to) + attr("name", f.name)
    match f.kind:
        case Kind.AREA:
            return f'<textarea class="kit-input"{base} rows="4" maxlength="{f.high}"{need}{about}>\n{render(v)}</textarea>'          # browsers drop a line end that comes first
        case Kind.SELECT:
            first = "" if v else '<option value="" disabled selected>Choose one</option>'
            if not f.required and "" in f.options: first = ""
            elif not f.required: first = f'<option value=""{"" if v else " selected"}>Choose one</option>'       # the choice can be taken back
            options = "".join([f'<option{attr("value", o)}{" selected" if o == v else ""}>{render(o)}</option>' for o in f.options])
            return f'<select class="kit-input"{base}{need}{about}>{first}{options}</select>'
        case Kind.RADIOS:
            items = ""
            for i, o in enumerate(f.options):
                on = " checked" if o == v else ""
                items += f'<label class="kit-choice"><input type="radio" id="{to}-{i}"{attr("name", f.name)}{attr("value", o)}{on}{need}><span>{render(o)}</span></label>'
            return f'<div class="kit-choices" id="{to}" role="radiogroup"{attr("aria-label", f.label)}{about}>{items}</div>'
        case Kind.CHECKBOX | Kind.SWITCH:
            on = " checked" if v == "on" else ""
            cls = "kit-switch" if f.kind == Kind.SWITCH else "kit-check"
            return f'<label class="kit-choice {cls}"><input type="checkbox"{base} value="on"{on}{need}{about}><span>{render(f.label)}</span></label>'
        case _:
            more = ""
            if f.kind == Kind.NUMBER or f.kind == Kind.RANGE: more = f' min="{f.low}" max="{f.high}"'
            else: more = f' maxlength="{f.high}"' + (f' minlength="{f.low}"' if f.low > 0 else "")
            auto = ""
            if f.auto: auto = attr("autocomplete", f.auto)
            elif f.kind == Kind.EMAIL: auto = ' autocomplete="email"'
            elif f.kind == Kind.PASSWORD: auto = ' autocomplete="current-password"'
            return f'<input class="kit-input" type="{_type(f.kind)}"{base}{attr("value", v)}{more}{auto}{need}{about}>'

# One field with its label, hint and what is wrong with it
def field(spec: Form, state: State, name: str) -> Html:
    check(spec)                                                     # a name goes into ids and attributes
    f = spec.get(name)
    where = "".join([c if c.isascii() and c.isalnum() else "-" for c in _action(spec, state)])
    to = f"kit-f{where}-{name}"                                     # two forms on a page may have a field "email" each
    control = _control(f, state, to)
    title = ""
    if f.kind != Kind.CHECKBOX and f.kind != Kind.SWITCH and f.kind != Kind.RADIOS: title = f'<label class="kit-label" for="{to}">{render(f.label)}</label>'
    elif f.kind == Kind.RADIOS: title = f'<span class="kit-label">{render(f.label)}</span>'
    hint = f'<p class="kit-hint" id="{to}-hint">{render(f.hint)}</p>' if f.hint else ""
    wrong = f'<p class="kit-wrong" id="{to}-wrong">{icon("alert", 14).markup}<span>{render(state.errors[name])}</span></p>' if name in state.errors else ""
    return Html(f'<div class="kit-field">{title}{control}{hint}{wrong}</div>')

def _hidden(name: str, value: str) -> str: return f'<input type="hidden" name="{name}"{attr("value", value)}>'

# The path that a form goes to when its own has parts such as {id}: with what they stand for in the page that shows it. "" when one is not known there.
def filled(action: str, params: dict[str, str]) -> str:
    if "{" not in action: return ""
    out: list[str] = []
    for part in action.split("/"):
        if part.startswith("{") and part.endswith("}"):
            rest = part.endswith("...}")
            name = part[1:-4] if rest else part[1:-1]
            if name not in params: return ""
            out.append(http.quote(params[name], "/" if rest else ""))
        else: out.append(part)
    return "/".join(out)

def _action(spec: Form, state: State) -> str:
    if state.action: return local_path(state.action)
    if "{" in spec.action: raise ValueError(f"the path of this page does not say what stands for the parts of {spec.action!r}, so say where the form goes: state.action = \"/...\"")
    return spec.action

# The whole form. With no parts: what is wrong with no field of its own, every field, and the button that sends it.
def form(spec: Form, state: State, *parts) -> Html:
    check(spec)
    whole = "".join([f'<p class="kit-wrong" role="alert">{icon("alert", 14).markup}<span>{render(e)}</span></p>' for n, e in state.errors.items() if all(f.name != n for f in spec.fields)])
    inner = render(parts) if parts else "".join([field(spec, state, f.name).markup for f in spec.fields]) + f'<button class="kit-btn kit-solid kit-t-brand" type="submit"><span>{render(spec.submit)}</span></button>'
    return Html(f'<form class="kit-form" method="post"{attr("action", _action(spec, state))} novalidate>{_hidden("_token", state.token)}{whole}{inner}</form>')

# A button that changes something: it posts, with the token of the visitor. `ctx` is the Ctx of the request.
def post_button(ctx, label: str, action: str, look: Look = Look.SOFT) -> Html:
    return Html(f'<form class="kit-inline" method="post"{attr("action", local_path(action))}>{_hidden("_token", ctx.token)}<button class="kit-btn kit-{look_name(look)} kit-t-brand kit-btn-s" type="submit"><span>{render(label)}</span></button></form>')

# Changes between light, dark and as the system says. The choice is kept in a cookie; no script.
def theme_toggle(ctx) -> Html:
    # two buttons, each posting what it changes to; CSS shows the one that leads out of what is seen now
    return Html(f'<form class="kit-inline kit-theme" method="post" action="/_kit/theme">{_hidden("_token", ctx.token)}{_hidden("back", http.quote(ctx.req.path) + ("?" + http.urlencode(ctx.req.query) if ctx.req.query else ""))}'
                f'<button class="kit-x kit-to-dark" type="submit" name="mode" value="dark" aria-label="Dark mode">{icon("moon", 18).markup}</button>'
                f'<button class="kit-x kit-to-light" type="submit" name="mode" value="light" aria-label="Light mode">{icon("sun", 18).markup}</button></form>')
