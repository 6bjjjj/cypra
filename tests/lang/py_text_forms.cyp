# Texts for other programs and back: every name of HTML 5, brackets in addresses, both alphabets of base64, base85 and its relatives, ascii()
# (tests/tools/random_library.py -k base, web, struct ask for many more)
import base64, csv, datetime, html, io, json, struct
import urllib.parse as u

names = "CounterClockwiseContourIntegral NotEqualTilde lang rang fjlig ThickSpace nvlt bne amp AMP eacute hopf Zopf ZeroWidthSpace nonsense".split()
print([ascii(html.unescape(f"&{n};")) for n in names])
print(ascii(html.unescape("&copy&notit;&notin;&ampamp &#x80;&#0;&#x110000;&#xD800; &lt &ltx &nosuch; & &; &#; &#x; &CounterClockwiseContourIntegralx;")))

def attempt(f):
    try: print(f())
    except ValueError as e: print("ValueError:", e)
for s in ["//h[::1]:80", "//[::1", "//a]", "//[::1]x:80", "//[v1.a]:8", "//[vz.a]"]: attempt(lambda: u.urlsplit(s).netloc)
for s in ["::1", "::", "1:2:3:4:5:6:7:8", "1::8", "::ffff:1.2.3.4", "fe80::1%eth0"]: print(u.urlsplit(f"http://u@[{s}]:8080/p").hostname)
print(u.urlsplit("http://H%41B.org/").hostname, u.urlsplit("//[FE80::1%Eth0]").hostname)
r = u.urldefrag("http://a/b?c#d")
print(r[0], r[1], len(r), list(r), r.url, r.fragment)

print(base64.urlsafe_b64decode(b"o5Q/o5Q_-+-+").hex(), base64.b64decode("o5Q/o5Q!--++", b"-!").hex())
for n in range(10):
    d = bytes([255 - i * 7 for i in range(n)])
    print(base64.b85encode(d), base64.a85encode(d), base64.b32hexencode(d), base64.b85decode(base64.b85encode(d)) == d, base64.a85decode(base64.a85encode(d)) == d, base64.b32hexdecode(base64.b32hexencode(d)) == d)
print(base64.a85encode(b"    \0\0\0\0 x\0\0", foldspaces=True), base64.a85encode(b"\0\0", pad=True), base64.b85encode(b"abc", pad=True), base64.a85encode(bytes(range(40)), wrapcol=20, adobe=True))
print(base64.a85decode(b"<~y z!!~>", foldspaces=True, adobe=True))
attempt(lambda: base64.a85decode(b"abc", adobe=True))
attempt(lambda: base64.a85decode(b"!z"))
attempt(lambda: base64.a85decode(b"uuuuu"))
attempt(lambda: base64.b85decode(b"~~~~~"))
attempt(lambda: base64.b85decode(b"ab c"))
attempt(lambda: base64.b32hexdecode("W======="))

print(struct.pack("f", 1e39).hex(), struct.pack("f", -1e300).hex(), struct.pack("<d", 1e300).hex())
try: struct.pack("<f", 1e39)
except OverflowError as e: print("OverflowError:", e)
try: struct.pack("<Q", -1)
except struct.error as e: print("error:", e)
print(ascii("aé\u0663😀\n'"), ascii(["é", 1.5]), ascii(12))

# csv: an escape character that is the quote as well, and an escaped line end before the end of the text; json: every kind of indentation
print(list(csv.reader(['"a""b",c\n', '"x"y"'], escapechar='"')), list(csv.reader(io.StringIO("a\\\nb,c\\\r", newline=""), escapechar="\\")), list(csv.reader(["a\\\n", "b"], escapechar="\\")))
try: print(list(csv.reader(["a\\\n", "b"], escapechar="\\", strict=True)))
except csv.Error as e: print(e)
for n in [-3, 0, 2]: print(json.dumps([1, {"a": []}], indent=n))
iso = datetime.date(2024, 12, 30).isocalendar()
year, week, day = iso
print(iso[0], iso[1], iso[2], year, week, day, iso.week, list(iso), len(iso))
