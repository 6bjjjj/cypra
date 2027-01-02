# Small line drawings for buttons, menus and cards, drawn for this kit on a field of 24 by 24. They take the colour of the text around them.
# A drawing is a list of SVG paths; `icon(name)` writes it into the page. Names that are not here raise, so a typo is found at once.

from web.core import Html
from web.secure import escape

_DRAWINGS: dict[str, str] = {
    "check": "M5 12.5l4.5 4.5L19 7.5",
    "x": "M6 6l12 12|M18 6L6 18",
    "plus": "M12 5v14|M5 12h14",
    "minus": "M5 12h14",
    "arrow-right": "M4 12h15|M13 6l6 6-6 6",
    "arrow-left": "M20 12H5|M11 6l-6 6 6 6",
    "arrow-up": "M12 20V5|M6 11l6-6 6 6",
    "chevron-down": "M6 9l6 6 6-6",
    "chevron-right": "M9 6l6 6-6 6",
    "menu": "M4 7h16|M4 12h16|M4 17h16",
    "search": "M11 4a7 7 0 1 0 0 14 7 7 0 0 0 0-14z|M20 20l-4-4",
    "user": "M12 12a4 4 0 1 0 0-8 4 4 0 0 0 0 8z|M4.5 20c1.4-3.6 4.2-5.4 7.5-5.4s6.1 1.8 7.5 5.4",
    "mail": "M4 6h16v12H4z|M4.5 7l7.5 6 7.5-6",
    "phone": "M6 4h4l1.6 4.6-2.2 1.5a11 11 0 0 0 4.5 4.5l1.5-2.2L20 14v4a2 2 0 0 1-2 2A14 14 0 0 1 4 6a2 2 0 0 1 2-2z",
    "lock": "M7 11h10a2 2 0 0 1 2 2v5a2 2 0 0 1-2 2H7a2 2 0 0 1-2-2v-5a2 2 0 0 1 2-2z|M8 11V8a4 4 0 0 1 8 0v3",
    "shield": "M12 3l7 3v5c0 4.6-3 8-7 10-4-2-7-5.4-7-10V6z|M8.8 12l2.3 2.3 4.2-4.4",
    "bolt": "M13 3L5.5 13H11l-1 8 8.5-11H13z",
    "star": "M12 4l2.4 5 5.4.7-4 3.8 1 5.4-4.8-2.6-4.8 2.6 1-5.4-4-3.8 5.4-.7z",
    "heart": "M12 20s-7.5-4.5-7.5-10a4 4 0 0 1 7.5-2 4 4 0 0 1 7.5 2c0 5.5-7.5 10-7.5 10z",
    "sun": "M12 8a4 4 0 1 0 0 8 4 4 0 0 0 0-8z|M12 2.5v2|M12 19.5v2|M2.5 12h2|M19.5 12h2|M5.3 5.3l1.4 1.4|M17.3 17.3l1.4 1.4|M5.3 18.7l1.4-1.4|M17.3 6.7l1.4-1.4",
    "moon": "M20 14.5A8 8 0 0 1 9.5 4a8 8 0 1 0 10.5 10.5z",
    "globe": "M12 3a9 9 0 1 0 0 18 9 9 0 0 0 0-18z|M3 12h18|M12 3c2.6 2.8 3.6 5.8 3.6 9s-1 6.2-3.6 9c-2.6-2.8-3.6-5.8-3.6-9s1-6.2 3.6-9z",
    "clock": "M12 3a9 9 0 1 0 0 18 9 9 0 0 0 0-18z|M12 7.5V12l3 2",
    "calendar": "M5 6h14a1 1 0 0 1 1 1v12a1 1 0 0 1-1 1H5a1 1 0 0 1-1-1V7a1 1 0 0 1 1-1z|M4 10h16|M8 3.5v4|M16 3.5v4",
    "chart": "M4 4v16h16|M8 16v-4|M12 16V8|M16 16v-6",
    "code": "M9 7l-5 5 5 5|M15 7l5 5-5 5",
    "terminal": "M4 5h16v14H4z|M7 9l3 3-3 3|M12.5 15H17",
    "box": "M12 3l8 4.5v9L12 21l-8-4.5v-9z|M4 7.5l8 4.5 8-4.5|M12 12v9",
    "layers": "M12 3l9 5-9 5-9-5z|M3 13l9 5 9-5",
    "download": "M12 4v11|M7 11l5 5 5-5|M5 20h14",
    "upload": "M12 16V5|M7 9l5-5 5 5|M5 20h14",
    "trash": "M5 7h14|M10 4h4|M7 7l1 13h8l1-13|M10 11v5|M14 11v5",
    "edit": "M5 19l1-4L16 5l3 3L9 18z|M13.5 7.5l3 3",
    "eye": "M2.5 12S6 5.5 12 5.5 21.5 12 21.5 12 18 18.5 12 18.5 2.5 12 2.5 12z|M12 9.5a2.5 2.5 0 1 0 0 5 2.5 2.5 0 0 0 0-5z",
    "info": "M12 3a9 9 0 1 0 0 18 9 9 0 0 0 0-18z|M12 11v6|M12 7.5v.5",
    "alert": "M12 4l9 16H3z|M12 10v4|M12 17v.5",
    "external": "M14 4h6v6|M20 4l-9 9|M18 14v5a1 1 0 0 1-1 1H5a1 1 0 0 1-1-1V7a1 1 0 0 1 1-1h5",
    "home": "M4 11l8-7 8 7|M6 10v10h12V10|M10 20v-6h4v6",
    "settings": "M12 9a3 3 0 1 0 0 6 3 3 0 0 0 0-6z|M12 3v3|M12 18v3|M3 12h3|M18 12h3|M5.6 5.6l2.1 2.1|M16.3 16.3l2.1 2.1|M5.6 18.4l2.1-2.1|M16.3 7.7l2.1-2.1",
}

def names() -> list[str]: return sorted(_DRAWINGS.keys())

# The paths of a drawing; raises for a name that is not one of names()
def paths(name: str) -> list[str]:
    if name not in _DRAWINGS: raise ValueError(f"there is no icon {name!r}; see icons.names()")
    return _DRAWINGS[name].split("|")

# The drawing as SVG. `size` in pixels; `label` says to a screen reader what it means, without one it is only decoration.
def icon(name: str, size: int = 20, line: float = 1.8, label: str = "") -> Html:
    d = "".join([f'<path pathLength="1" d="{p}"/>' for p in paths(name)])
    said = f'role="img" aria-label="{escape(label)}"' if label else 'aria-hidden="true"'
    return Html(f'<svg class="kit-ic" viewBox="0 0 24 24" width="{size}" height="{size}" fill="none" stroke="currentColor" stroke-width="{line:g}" stroke-linecap="round" stroke-linejoin="round" {said}>{d}</svg>')
