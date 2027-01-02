# html.escape of texts of every length with marks at every place, alone and as a piece of another text
import html
def simple(s: str, quote: bool) -> str:
    s = s.replace("&", "&amp;").replace("<", "&lt;").replace(">", "&gt;")
    return s.replace('"', "&quot;").replace("'", "&#x27;") if quote else s
def main():
    bad = 0
    n = 0
    marks = "&<>\"'"
    for size in range(0, 70):
        base = "".join([chr(97 + k % 26) for k in range(size)])
        texts = [base, "é" + base, base + "€", "\U0001F600" + base]
        for a in range(size):
            for m in marks:
                texts.append(base[:a] + m + base[a + 1:])
                texts.append(base[:a] + m + base[a + 1:size - 1] + m)
                texts.append(base[:a] + m * 3 + base[a:])
        texts += [m * size for m in marks] + [(marks * size)[:size]]
        for t in texts:
            for q in [True, False]:
                n += 1
                w = simple(t, q)
                if html.escape(t, q) != w or f"<{size}{html.escape(t, q)}|{html.escape(t[1:], q)}>" != f"<{size}{w}|{simple(t[1:], q)}>": bad += 1
    print(n, "texts, wrong:", bad)
    long = "".join([f"{k}<&>" if k % 7 == 0 else f"{k} plain words " for k in range(5000)])
    print(html.escape(long) == simple(long, True), len(html.escape(long)), len(f"{html.escape(long)}{html.escape(long, False)}"))
main()
