# Tables, also ones that the visitor sorts and pages through: it is the server that sorts, and the links of the headers do it without any script.
import http, math
from web.core import Html, render
from web._markup import attr
from web.secure import safe_url
from web.icons import icon

_ROWS = 1000                       # on one page; more would not be read

struct Cell:
    kind: int                      # 0 text, 1 number, 2 a part of a page
    text: str
    number: float
    part: Html

def cell(value: str) -> Cell: return Cell(0, value, 0.0, Html(""))
def num(value: float, shown: str = "") -> Cell:
    if not math.isfinite(value): raise ValueError(f"a table cannot show {value}")
    if not shown:
        if abs(value) >= 1e15: shown = f"{value:.6g}"
        elif value == math.floor(value): shown = f"{value:,.0f}"
        else: shown = f"{value:,.2f}"
    return Cell(1, shown, value, Html(""))
# A part of a page, such as a badge; `key` is what the column sorts it by
def mark(part: Html, key: str = "") -> Cell: return Cell(2, key, 0.0, part)

def _shown(c: Cell) -> str:
    cls = ' class="kit-num"' if c.kind == 1 else ""
    return f"<td{cls}>{c.part.markup if c.kind == 2 else render(c.text)}</td>"

def _checked(head: list[str], rows: list, what: str):
    for r in rows:
        if len(r) != len(head): raise ValueError(f"a row of {what} has {len(r)} cells for {len(head)} columns")

def table(head: list[str], rows: list[list[str]], caption: str = "") -> Html:
    if len(rows) > _ROWS: raise ValueError(f"a table shows up to {_ROWS} rows, not {len(rows)}; data_table() shows them in pages")
    _checked(head, rows, "a table")
    top = "".join([f'<th scope="col">{render(h)}</th>' for h in head])
    body = "".join(["<tr>" + "".join([f"<td>{render(c)}</td>" for c in r]) + "</tr>" for r in rows])
    cap = f"<caption>{render(caption)}</caption>" if caption else ""
    return Html(f'<div class="kit-table-wrap" role="region" tabindex="0"{attr("aria-label", caption if caption else "Table")}><table class="kit-table">{cap}<thead><tr>{top}</tr></thead><tbody>{body}</tbody></table></div>')

def _int(s: str, default: int) -> int:
    if not s or len(s) > 6 or not all("0" <= c <= "9" for c in s): return default     # not isdigit(): it takes "²" for a digit
    return int(s)

def _sortable(rows: list[list[Cell]], col: int) -> bool: return any(r[col].kind != 2 or r[col].text != "" for r in rows)

# Numbers by their size and texts by their letters; in a column with both, the numbers come first
def _order(rows: list[list[Cell]], col: int, down: bool) -> list[list[Cell]]:
    numbers = [r for r in rows if r[col].kind == 1]
    others = [r for r in rows if r[col].kind != 1]
    numbers.sort(key=lambda r: r[col].number, reverse=down)
    others.sort(key=lambda r: r[col].text.lower(), reverse=down)
    return numbers + others

# Any number of rows, `size` of them on a page. `sort`, `dir` and `page` of the address say what to show (each name begins with `key`, for several tables on a page); the other parameters are kept.
# `ctx` is the Ctx of the request.
def data_table(ctx, head: list[str], rows: list[list[Cell]], size: int = 25, caption: str = "", key: str = "") -> Html:
    _checked(head, rows, "a table")
    size = max(1, min(size, _ROWS))
    col = _int(ctx.query(key + "sort"), -1)
    if not 0 <= col < len(head) or not _sortable(rows, col): col = -1
    down = col >= 0 and ctx.query(key + "dir") == "desc"
    shown = _order(rows, col, down) if col >= 0 else rows[:]
    pages = max(1, (len(shown) + size - 1) // size)
    page = max(1, min(_int(ctx.query(key + "page"), 1), pages))
    path = http.quote(ctx.req.path)
    def at(sort: int, direction: str, p: int) -> str:
        q = {k: v for k, v in ctx.req.query.items() if k != key + "sort" and k != key + "dir" and k != key + "page"}
        if sort >= 0:
            q[key + "sort"] = str(sort)
            q[key + "dir"] = direction
        q[key + "page"] = str(p)
        return safe_url(f"{path}?{http.urlencode(q)}")
    top = ""
    for i, h in enumerate(head):
        # (the head of numbers stands above them, at the end of the column)
        place = ' class="kit-num"' if rows and all([r[i].kind == 1 for r in rows]) else ""
        if not _sortable(rows, i):
            top += f'<th scope="col"{place}>{render(h)}</th>'
            continue
        now = ' aria-sort="descending"' if col == i and down else ' aria-sort="ascending"' if col == i else ""
        mark_ = icon("chevron-down", 14).markup if col == i else ""
        top += f'<th scope="col"{place}{now}><a class="kit-sort"{attr("href", at(i, "desc" if col == i and not down else "asc", 1))}>{render(h)}{mark_}</a></th>'
    body = "".join(["<tr>" + "".join([_shown(c) for c in r]) + "</tr>" for r in shown[(page - 1) * size:page * size]])
    cap = f"<caption>{render(caption)}</caption>" if caption else ""
    nav = ""
    if pages > 1:
        steps = ""
        for p in range(max(1, page - 2), min(pages, page + 2) + 1):
            now = ' aria-current="page"' if p == page else ""
            steps += f'<a class="kit-page"{attr("href", at(col, "desc" if down else "asc", p))}{now}>{p}</a>'
        nav = f'<nav class="kit-pages" aria-label="Pages">{steps}</nav>'
    label = attr("aria-label", caption if caption else "Table")
    return Html(f'<div class="kit-table-wrap" role="region" tabindex="0"{label}><table class="kit-table">{cap}<thead><tr>{top}</tr></thead><tbody>{body}</tbody></table></div>{nav}')
