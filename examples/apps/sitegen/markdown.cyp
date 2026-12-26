# Markdown to HTML: headings, paragraphs, lists (nested, ordered, tasks), quotes, code, tables, rules, links, images, footnotes.
#
#   doc = Document(text);  doc.to_html();  doc.toc      # [(level, text, id)]
#
# Works in two steps, as most converters do: parse() splits the text into blocks, and every block renders itself with the help of
# an Inline, which handles the markup inside of a line. The patterns are compiled once: re.sub(r"...", ...) compiles its pattern at
# every call.
import re

ESCAPED = {"&": "&amp;", "<": "&lt;", ">": "&gt;", '"': "&quot;"}

def escape(text):
    return "".join(ESCAPED.get(c, c) for c in text)

NOT_IN_ID = re.compile(r"[^\w\s-]")
GAPS = re.compile(r"[\s_]+")

# The id of a heading: "Hello, World!" is hello-world, the second one hello-world-1
def slugify(text, taken):
    slug = GAPS.sub("-", NOT_IN_ID.sub("", text.lower())).strip("-") or "section"
    if slug in taken:
        taken[slug] += 1
        slug = f"{slug}-{taken[slug]}"
    else:
        taken[slug] = 0
    return slug

# --- inline text

CODE = re.compile(r"(`+)(.+?)\1")
ESCAPE = re.compile(r"\\([\\`*_{}\[\]()#+.!|~-])")
AUTOLINK = re.compile(r"<(https?://[^>\s]+)>")
NOTE = re.compile(r"\[\^([\w-]+)\]")
LINK = re.compile(r'(!?)\[((?:[^\[\]]|\[[^\]]*\])*)\]\(\s*<?([^\s)>]*)>?(?:\s+"([^"]*)")?\s*\)')
REFERENCE_LINK = re.compile(r"(!?)\[([^\[\]]+)\](?:\[([^\[\]]*)\])?")
STYLES = [
    (re.compile(r"\*\*\*(.+?)\*\*\*"), r"<strong><em>\1</em></strong>"),
    (re.compile(r"(\*\*|__)(?=\S)(.+?)(?<=\S)\1"), r"<strong>\2</strong>"),
    (re.compile(r"\*(?=\S)(.+?)(?<=\S)\*"), r"<em>\1</em>"),
    (re.compile(r"\b_(?=\S)(.+?)(?<=\S)_\b"), r"<em>\1</em>"),
    (re.compile(r"~~(.+?)~~"), r"<del>\1</del>"),
    (re.compile(r"(?: {2,}|\\)\n"), "<br>\n"),
]
SAVED = re.compile(r"\x00(\d+)\x00")

class Inline:
    def __init__(self, refs: dict[str, (str, str)]):
        self.refs = refs
        self.saved = []
        self.notes = []

    # Finished HTML is replaced by a mark, so that later steps leave it alone
    def save(self, html):
        self.saved.append(html)
        return f"\x00{len(self.saved) - 1}\x00"

    def link(self, m):
        return self.make_link(m.group(1), m.group(2), m.group(3), m.group(4))

    def make_link(self, bang, text, url, title):
        attr = f' title="{escape(title)}"' if title else ""
        if bang:
            return self.save(f'<img src="{escape(url)}" alt="{escape(text)}"{attr}>')
        return self.save(f'<a href="{escape(url)}"{attr}>') + text + self.save("</a>")

    def reference(self, m):
        label = (m.group(3) or m.group(2)).lower()
        if label not in self.refs:
            return m.group()
        url, title = self.refs[label]
        return self.make_link(m.group(1), m.group(2), url, title)

    def footnote(self, m):
        name = m.group(1)
        if name not in self.notes:
            self.notes.append(name)
        n = self.notes.index(name) + 1
        return self.save(f'<sup><a href="#fn-{n}">{n}</a></sup>')

    def render(self, text):
        text = CODE.sub(lambda m: self.save(f"<code>{escape(m.group(2).strip())}</code>"), text)
        text = ESCAPE.sub(lambda m: self.save(m.group(1)), text)
        text = AUTOLINK.sub(lambda m: self.save(f'<a href="{escape(m.group(1))}">{escape(m.group(1))}</a>'), text)
        text = NOTE.sub(self.footnote, text)
        text = LINK.sub(self.link, text)
        text = REFERENCE_LINK.sub(self.reference, text)
        text = escape(text)
        for pattern, replacement in STYLES:
            text = pattern.sub(replacement, text)
        while "\x00" in text:
            text = SAVED.sub(lambda m: self.saved[int(m.group(1))], text)
        return text

# --- blocks

class Block:
    def html(self, inline: Inline) -> str:
        raise NotImplementedError("html")

class Heading(Block):
    level: int
    text: str
    slug: str
    def html(self, inline):
        return f'<h{self.level} id="{self.slug}">{inline.render(self.text)}</h{self.level}>'

class Paragraph(Block):
    text: str
    def html(self, inline):
        return f"<p>{inline.render(self.text)}</p>"

class Code(Block):
    language: str
    lines: list[str]
    def html(self, inline):
        attr = f' class="language-{escape(self.language)}"' if self.language else ""
        return f"<pre><code{attr}>" + "".join(escape(line) + "\n" for line in self.lines) + "</code></pre>"

class Rule(Block):
    def html(self, inline):
        return "<hr>"

class Raw(Block):
    text: str
    def html(self, inline):
        return self.text

class Quote(Block):
    children: list[Block]
    def html(self, inline):
        return "<blockquote>\n" + render_all(self.children, inline) + "\n</blockquote>"

class Item:
    children: list[Block]
    done: bool? = None

class Listing(Block):
    ordered: bool
    start: int
    tight: bool
    items: list[Item]
    def html(self, inline):
        tag = "ol" if self.ordered else "ul"
        attr = f' start="{self.start}"' if self.ordered and self.start != 1 else ""
        out = [f"<{tag}{attr}>"]
        for item in self.items:
            box = ""
            if item.done is not None:
                box = f'<input type="checkbox" disabled{" checked" if item.done else ""}> '
            parts = []
            for child in item.children:
                if self.tight and isinstance(child, Paragraph):
                    parts.append(inline.render(child.text))
                else:
                    parts.append(child.html(inline))
            out.append(f"<li>{box}" + "\n".join(parts) + "</li>")
        out.append(f"</{tag}>")
        return "\n".join(out)

class Table(Block):
    header: list[str]
    align: list[str]
    rows: list[list[str]]
    def row(self, cells, tag, inline):
        out = "<tr>"
        for i, align in enumerate(self.align):
            attr = f' style="text-align:{align}"' if align else ""
            cell = cells[i] if i < len(cells) else ""
            out += f"<{tag}{attr}>{inline.render(cell)}</{tag}>"
        return out + "</tr>"
    def html(self, inline):
        out = ["<table>", "<thead>", self.row(self.header, "th", inline), "</thead>"]
        if self.rows:
            out += ["<tbody>"] + [self.row(r, "td", inline) for r in self.rows] + ["</tbody>"]
        return "\n".join(out + ["</table>"])

def render_all(blocks, inline):
    return "\n".join(b.html(inline) for b in blocks)

FENCE = re.compile(r"^( {0,3})(```+|~~~+)\s*([^\s`]*)")
HEADING = re.compile(r"^ {0,3}(#{1,6})\s+(.*?)\s*#*$")
RULE = re.compile(r"^ {0,3}([-*_])\s*(?:\1\s*){2,}$")
BULLET = re.compile(r"^( {0,3})([-*+]|\d{1,9}[.)])(\s+|$)(.*)$")
TASK = re.compile(r"^\[([ xX])\]\s+(.*)$")
REFERENCE = re.compile(r'^ {0,3}\[([^\]^][^\]]*)\]:\s*(\S+)(?:\s+"(.*)")?\s*$')
FOOTNOTE = re.compile(r"^\[\^([\w-]+)\]:\s*(.*)$")
TABLE_RULE = re.compile(r"^\s*\|?\s*:?-+:?\s*(\|\s*:?-+:?\s*)*\|?\s*$")

UNDERLINE = re.compile(r"^ {0,3}(=+|-+)\s*$")
QUOTE_MARK = re.compile(r"^ {0,3}> ?")
HTML_BLOCK = re.compile(r"^</?(div|p|table|section|details|summary|script|style|!--)\b")
CELL_BORDER = re.compile(r"(?<!\\)\|")

def split_row(line):
    line = line.strip().removeprefix("|")
    if line.endswith("|") and not line.endswith("\\|"):
        line = line[:-1]
    return [c.strip().replace("\\|", "|") for c in CELL_BORDER.split(line)]

class Document:
    def __init__(self, text: str):
        self.refs: dict[str, (str, str)] = {}
        self.notes: dict[str, str] = {}
        self.slugs: dict[str, int] = {}
        self.toc: list[(int, str, str)] = []
        lines = []
        fenced = False
        for line in text.replace("\t", "    ").splitlines():
            if FENCE.match(line):
                fenced = not fenced
            if not fenced:
                if m := REFERENCE.match(line):
                    self.refs[m.group(1).lower()] = (m.group(2), m.group(3))
                    continue
                if m := FOOTNOTE.match(line):
                    self.notes[m.group(1)] = m.group(2)
                    continue
            lines.append(line)
        self.blocks = self.parse(lines)

    def parse(self, lines: list[str]) -> list[Block]:
        blocks: list[Block] = []
        paragraph = []
        i = 0

        def flush():
            if paragraph:
                blocks.append(Paragraph("\n".join(paragraph).strip()))
                paragraph.clear()

        while i < len(lines):
            line = lines[i]
            if not line.strip():
                flush()
                i += 1
            elif m := FENCE.match(line):
                flush()
                indent, fence, language = m.group(1), m.group(2), m.group(3)
                body = []
                i += 1
                while i < len(lines) and not lines[i].strip().startswith(fence):
                    body.append(lines[i].removeprefix(indent))
                    i += 1
                blocks.append(Code(language, body))
                i += 1
            elif line.startswith("    ") and not paragraph:
                body = []
                while i < len(lines) and (lines[i].startswith("    ") or not lines[i].strip()):
                    body.append(lines[i][4:])
                    i += 1
                while not body[-1].strip():
                    body.pop()
                blocks.append(Code("", body))
            elif m := HEADING.match(line):
                flush()
                self.heading(blocks, len(m.group(1)), m.group(2))
                i += 1
            elif paragraph and UNDERLINE.match(line):
                text = "\n".join(paragraph)
                paragraph.clear()
                self.heading(blocks, 1 if "=" in line else 2, text)
                i += 1
            elif RULE.match(line):
                flush()
                blocks.append(Rule())
                i += 1
            elif line.lstrip().startswith(">"):
                flush()
                body = []
                while i < len(lines) and lines[i].strip():
                    body.append(QUOTE_MARK.sub("", lines[i]))
                    i += 1
                blocks.append(Quote(self.parse(body)))
            elif BULLET.match(line) and (not paragraph or not line.strip()[0].isdigit()):
                flush()
                block, i = self.listing(lines, i)
                blocks.append(block)
            elif "|" in line and i + 1 < len(lines) and TABLE_RULE.match(lines[i + 1]) and "-" in lines[i + 1]:
                flush()
                align = []
                for cell in split_row(lines[i + 1]):
                    left, right = cell.startswith(":"), cell.endswith(":")
                    align.append("center" if left and right else "right" if right else "left" if left else "")
                rows = []
                header = split_row(line)
                i += 2
                while i < len(lines) and "|" in lines[i]:
                    rows.append(split_row(lines[i]))
                    i += 1
                blocks.append(Table(header, align, rows))
            elif HTML_BLOCK.match(line) and not paragraph:
                body = []
                while i < len(lines) and lines[i].strip():
                    body.append(lines[i])
                    i += 1
                blocks.append(Raw("\n".join(body)))
            else:
                paragraph.append(line.lstrip() if not paragraph else line)
                i += 1
        flush()
        return blocks

    def heading(self, blocks, level, text):
        slug = slugify(text, self.slugs)
        self.toc.append((level, text, slug))
        blocks.append(Heading(level, text, slug))

    # The list that starts at line i, and the index of the line behind it
    def listing(self, lines, i):
        first = BULLET.match(lines[i])!
        marker = first.group(2)
        ordered = marker[0].isdigit()
        items = []
        tight = True
        while i < len(lines):
            m = BULLET.match(lines[i])
            if not m or m.group(2)[0].isdigit() != ordered or (not ordered and m.group(2) != marker):
                break
            width = len(m.group(1)) + len(m.group(2)) + (len(m.group(3)) if 0 < len(m.group(3)) < 5 else 1)
            text = m.group(4)
            done = None
            if t := TASK.match(text):
                done = t.group(1) != " "
                text = t.group(2)
            body = [text]
            i += 1
            blank = False
            while i < len(lines):
                line = lines[i]
                if not line.strip():
                    blank = True
                    body.append("")
                elif line.startswith(" " * width):
                    if blank:
                        tight = False
                    blank = False
                    body.append(line[width:])
                elif blank or BULLET.match(line) or HEADING.match(line) or FENCE.match(line):
                    break
                else:
                    body.append(line.lstrip())
                i += 1
            if blank and i < len(lines) and BULLET.match(lines[i]):
                tight = False
            items.append(Item(self.parse(body), done))
        start = int(marker[:-1]) if ordered else 1
        return Listing(ordered, start, tight, items), i

    def to_html(self):
        inline = Inline(self.refs)
        out = render_all(self.blocks, inline)
        if inline.notes:
            out += '\n<ol class="footnotes">\n'
            for n, name in enumerate(inline.notes, 1):
                out += f'<li id="fn-{n}">{inline.render(self.notes.get(name, ""))}</li>\n'
            out += "</ol>"
        return out + "\n" if out else ""

    def to_toc(self):
        return "".join(f"{'  ' * (level - 1)}- {text} (#{slug})\n" for level, text, slug in self.toc)

def convert(text):
    return Document(text).to_html()
