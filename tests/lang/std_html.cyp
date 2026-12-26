# The same output as Python 3.12.10; older versions word some messages differently, so it is kept in the .out file
import html, mimetypes, keyword
print(html.escape("<a href='x'>&\"</a>"), html.escape("\"q\"", quote=False), html.unescape("&lt;b&gt; &amp; &eacute; &#8364; &#x41; &copy; &nbsp;| &unknown; &amp &notit; &hearts; &#128; &#0; &#xD800; a&b & &;"))
print(html.unescape("&quot;&apos;&#39;&mdash;&hellip;&rarr;&alpha;&Omega;&ccedil;&scaron;&euro;&trade;"), html.unescape("no refs"), html.unescape("&#32;&#9;x&#1;y"))
for n in ["a.html", "b.tar.gz", "x.PNG", "noext", "c.json", "d.tgz", "e.svg", "http://h/p.css?x=1", "f.txt.gz", ".hidden", "h.mp4", "i.webp", "j.pdf"]: print(n, mimetypes.guess_type(n), end="; ")
print(mimetypes.guess_extension("text/html"), mimetypes.guess_extension("image/jpeg"), mimetypes.guess_extension("x/y"), keyword.iskeyword("for"), keyword.iskeyword("foo"), len(keyword.kwlist))
