# What keeps a visitor's text from becoming anything but text. The other modules use these for every place where a value goes into a page; a program uses them
# for redirects, cookies and forms. React escapes texts only; links with `javascript:`, style values and forged forms are left to the program there.
import base64, hmac, html, json, secrets

# Texts and attribute values
def escape(s: str) -> str: return html.escape(s, True)

# The values of addresses that may stand in a page. A link to another scheme (javascript:, data:, vbscript:, file:) becomes "#".
_SCHEMES = ["http", "https", "mailto", "tel"]

def _plain(s: str) -> bool:                              # no control characters: browsers drop tabs and line ends inside an address, so "java\tscript:" would run
    for c in s:
        if c < " " or c == "\x7f": return False
    return True

def _scheme(url: str) -> str:
    u = url.strip(" ")
    colon = -1
    for i, c in enumerate(u):
        if c == ":": colon = i; break
        if c in "/?#": break
    return u[:colon].lower() if colon >= 0 else ""
def safe_url(url: str, schemes: list[str] = _SCHEMES) -> str:
    u = url.strip(" ")
    if not u or not _plain(u): return "#"
    if u.startswith("//"): return "#"                    # another host without a scheme: written out, or not at all
    colon = -1
    if "\\" in u: return "#"                             # browsers read it as "/"
    for i, c in enumerate(u):
        if c == ":": colon = i; break
        if c in "/?#": break
    if colon >= 0 and u[:colon].lower() not in schemes: return "#"
    return u.replace(" ", "%20")                      # as browsers do

# Where a redirect may go: a path of this site, never another host. Anything else becomes "/".
def local_path(url: str) -> str:
    u = url.strip(" ")
    if not u.startswith("/") or u.startswith("//") or "\\" in u or not _plain(u): return "/"
    return u.replace(" ", "%20")

# A CSS value that came from a visitor or from data: letters, numbers, the signs of sizes and colours, and these functions. Anything that could end the rule or
# load something gives "" (the rule is then left out). Fonts with quotes and `url(...)` belong in style(), which only the program writes.
_CSS_SIGNS = " #%.,()+-*/_"
_CSS_FUNCTIONS = ["", "calc", "min", "max", "clamp", "var", "rgb", "rgba", "hsl", "hsla", "hwb", "lab", "lch", "oklab", "oklch", "color-mix", "light-dark",
                  "translate", "translatex", "translatey", "translatez", "translate3d", "scale", "scalex", "scaley", "rotate", "rotatex", "rotatey", "rotatez", "skew",
                  "skewx", "skewy", "blur", "brightness", "contrast", "drop-shadow", "saturate", "hue-rotate", "grayscale", "sepia", "invert", "opacity", "cubic-bezier",
                  "steps", "linear", "repeat", "minmax", "fit-content", "linear-gradient", "radial-gradient", "conic-gradient", "repeating-linear-gradient",
                  "repeating-radial-gradient", "repeating-conic-gradient"]
def safe_css(value: str) -> str:
    v = value.strip()
    if len(v) > 200 or "/*" in v or "//" in v: return ""
    depth = 0
    for i, c in enumerate(v):
        if c == ")":
            depth -= 1
            if depth < 0: return ""
        if not (c.isascii() and c.isalnum()) and c not in _CSS_SIGNS: return ""
        if c == "(":
            depth += 1
            k = i
            while k > 0 and v[k - 1] == " ": k -= 1
            start = k
            while start > 0 and (v[start - 1].isalnum() or v[start - 1] == "-"): start -= 1
            if v[start:k].lower() not in _CSS_FUNCTIONS: return ""
    return v if depth == 0 else ""

# A value as JSON that can stand inside <script>: nothing in it can end the script
def json_for_script(value) -> str:
    return json.dumps(value).replace("<", "\\u003c").replace(">", "\\u003e").replace("&", "\\u0026").replace("\u2028", "\\u2028").replace("\u2029", "\\u2029")

# ---------------------------------------------------------------- headers

# A colour of a theme: "#rrggbb" and nothing else
def hex_color(s: str) -> str:
    if len(s) != 7 or s[0] != "#" or not all(c in "0123456789abcdefABCDEF" for c in s[1:]): raise ValueError(f"not a colour of the form #rrggbb: {s!r}")
    return s.lower()

# The headers that every answer of a site should carry. Nothing written into a page can run or restyle it: scripts and style sheets come only from files of the
# site, and there is no `style` attribute. `script` is "'none'" for a page without the kit's script. `extra` adds sources to a directive. With `https` browsers that
# were here once use only https for this name for two years, with `subdomains` also for every name below it.
def security_headers(extra: dict[str, str] = {}, https: bool = False, frames: bool = False, script: str = "'self'", subdomains: bool = False) -> dict[str, str]:
    if script not in ["'self'", "'none'"] and not script.startswith("'sha256-"): raise ValueError(f"not a source of scripts: {script!r}")
    policy = {"default-src": "'none'", "script-src": script, "style-src": "'self'", "style-src-attr": "'none'", "img-src": "'self'", "font-src": "'self'",
              "connect-src": "'self'", "form-action": "'self'", "base-uri": "'none'", "object-src": "'none'", "frame-ancestors": "'self'" if frames else "'none'",
              "require-trusted-types-for": "'script'", "trusted-types": "'none'"}
    for name, sources in extra.items():
        if not _plain(sources) or ";" in sources or not _plain(name) or ";" in name or " " in name: raise ValueError(f"not a source of a policy: {name} {sources!r}")
        old = policy.get(name, "")
        policy[name] = f"{old} {sources}" if old and old != "'none'" else sources
    out = {"Content-Security-Policy": "; ".join([f"{n} {v}" for n, v in policy.items()]),
           "X-Content-Type-Options": "nosniff",
           "Referrer-Policy": "strict-origin-when-cross-origin",
           "Permissions-Policy": "camera=(), microphone=(), geolocation=()",
           "Cross-Origin-Opener-Policy": "same-origin",
           "Cross-Origin-Resource-Policy": "same-origin",
           "X-Frame-Options": "SAMEORIGIN" if frames else "DENY"}
    if https: out["Strict-Transport-Security"] = "max-age=63072000; includeSubDomains" if subdomains else "max-age=63072000"
    return out

# ---------------------------------------------------------------- cookies and forged forms

def cookies(header: str) -> dict[str, str]:             # of the header "Cookie"
    out: dict[str, str] = {}
    for part in header.split(";"):
        name, eq, value = part.partition("=")
        name = name.strip(" \t")                          # not strip(): a name with other white space is another name
        if eq and name and name not in out: out[name] = value.strip(" \t")
    return out

_COOKIE_OK = "!#$%&'*+-.^_`|~"
def _token(s: str) -> bool: return len(s) > 0 and all(c.isascii() and c.isalnum() or c in _COOKIE_OK for c in s)

# The value of a Set-Cookie header. Hidden from scripts, sent only by https (browsers count localhost too), and not sent along with requests of other sites.
def cookie(name: str, value: str, seconds: int = 0, script: bool = False, secure: bool = True, same_site: str = "Lax") -> str:
    if not _token(name) or not all(c.isascii() and c.isalnum() or c in "-_.=+/" for c in value): raise ValueError(f"not a cookie: {name}={value!r}")
    if same_site not in ["Lax", "Strict", "None"]: raise ValueError(f"same_site is Lax, Strict or None, not {same_site!r}")
    out = f"{name}={value}; Path=/; SameSite={same_site}"
    if seconds > 0: out += f"; Max-Age={seconds}"
    if secure: out += "; Secure"
    if not script: out += "; HttpOnly"
    return out

def new_token() -> str: return secrets.token_urlsafe(24)

# A form is from this site when it carries a token that only this site can make for this visitor: the HMAC of the visitor's number (a cookie) with a secret of
# the server, so that no list of visitors is kept. It is masked with fresh random bytes in every answer, so a compressed page tells nothing about it (BREACH).
def _mac(secret: list[u8], visitor: str) -> list[u8]: return hmac.new(secret, visitor.encode(), "sha256").digest()

def form_token(secret: list[u8], visitor: str) -> str:
    mac = _mac(secret, visitor)
    pad = secrets.token_bytes(len(mac))
    return base64.urlsafe_b64encode(pad + [a ^ b for a, b in zip(pad, mac)]).decode()

def token_ok(secret: list[u8], visitor: str, token: str) -> bool:
    if not visitor or len(token) != 88 or not token.isascii() or not all(c.isalnum() or c in "-_=" for c in token) or not token.endswith("=="): return False
    try: raw = base64.urlsafe_b64decode(token)
    except ValueError: return False
    n = len(raw) // 2
    if n * 2 != len(raw) or n != 32: return False
    return hmac.compare_digest([a ^ b for a, b in zip(raw[:n], raw[n:])], _mac(secret, visitor))

_NO_TOKEN = "the form has no valid token"
# Why a POST is refused, "" when it is fine. `site`: the header Sec-Fetch-Site; `origin`: the header Origin; `own`: the origin of this site as the program says it
# (never the header Host, which anybody sets).
def refused(secret: list[u8], visitor: str, token: str, site: str = "", origin: str = "", own: str = "") -> str:
    if site:
        if site not in ["same-origin", "none"]: return "the form came from another site"
    elif not origin or not own or origin.lower() != own.lower(): return "the form does not say that it came from this site"
    if not token_ok(secret, visitor, token): return _NO_TOKEN
    return ""
