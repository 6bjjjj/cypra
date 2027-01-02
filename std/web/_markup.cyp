# Attributes and elements for the modules of the kit, which write the names themselves. A program has attr() and el() of web.core, which check them.
from web.core import Html
from web.secure import escape

def attr(name: str, value: str) -> str: return f' {name}="{escape(value)}"'
def el(tag: str, cls: str, inner: Html, attrs: str = "") -> Html:
    c = f' class="{cls}"' if cls else ""
    return Html(f"<{tag}{c}{attrs}>{inner.markup}</{tag}>")
