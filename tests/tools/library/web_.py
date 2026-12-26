# html, urllib.parse, textwrap
import urllib.parse as u
W = ["a", "b c", "%41", "%zz", "%e4", "%C3%A9", "é", "٣", "+", "&", "=", ";", "/", "//", "?", "#", ":", "@", "[", "]", "..", ".", "http:", "HTTP://", "https://x.org:80/a", "ftp://u:p@h", "mailto:x@y", "\u200b", " ", "x=1", "x=2&x=3", "~", "-_", "!*'()", "\t", "%", "%2", "%F0%9F%98%80", "😀", "a=b=c", "&&", "//h", "file:///c:/x", "::1", "[::1]:80"]
H = ["&", "&amp;", "&lt;", "&gt", "&#65;", "&#x41;", "&#0;", "&#128;", "&#xD800;", "&#1114112;", "&copy", "&notit;", "&not;in", "<b>", "\"", "'", "&quot;", "&#39;", "x", " ", "&;", "&#;", "&#x;", "&eacute;", "&ampamp", "é", "&#x110000;", "&#10;", "&#13;", "&#150;", "&CounterClockwiseContourIntegral;", "&ltx", "&#65x", "&nbsp;"]
T = ["word", "a", "longerwordthanthewidth", "hyphen-ated-word", "em--dash", "  ", " ", "\n", "\t", "end.", "é٣", "x.  y", "--", "-5", "\n\n", "one two three", "e.g.", "\u00a0", "ab-\n", "(paren)"]
def cases(R, n):
    j = lambda L, m: "".join(R.choice(L) for _ in range(R.randint(0, m)))
    for _ in range(n):
        k = R.choice(["Q", "q", "U", "S", "J", "P", "E", "h", "H", "W", "w", "D", "I", "Z"])
        if k in "QqUSPhH": a = [j(H if k in "hH" else W, 7), str(R.randint(0, 1))]
        elif k == "J": a = [j(W, 5), j(W, 4)]
        elif k == "E": a = [j(W, 3), j(W, 3), str(R.randint(0, 1))]
        elif k in "WwZ": a = [j(T, 14), str(R.choice([4, 5, 8, 10, 20, 70])), str(R.randint(0, 63))]
        else: a = [j(T, 10), "0"]
        yield k + "\t" + "\t".join(x.encode().hex() for x in a)
def known(case, x, y):
    if x.replace(":///", ":") == y.replace(":///", ":") and ":///" in x: return "a scheme without a host keeps a relative path as it is, as in CPython 3.12.10; 3.12.3 writes http:///x"
    if case[0] in "JS" and "////" in y and x.replace("////", "//") == y.replace("////", "//"): return "//// stays as it is, as in CPython 3.12.10; 3.12.3 makes // of it"
