import configparser, io
c = configparser.ConfigParser()
c.read_string("""
[DEFAULT]
base = /srv
timeout = 30

[server]
; a comment
name = web 1
Port: 8080
debug = yes
root = %(base)s/www
long = one
  two
  three

[empty]
""")
print(c.sections(), c.options("server"), c["server"]["name"], c.getint("server", "port"), c.getboolean("server", "debug"), c.getfloat("server", "timeout"), c.get("server", "root"), repr(c.get("server", "long")))
print(c.get("server", "nothing", fallback="-"), c.getint("server", "nothing", fallback=7), "server" in c, "nope" in c, c.has_option("server", "NAME"), c.has_section("empty"), c["server"].getint("port"), c["server"].get("x", "y"), c["server"].getboolean("debug"))
print(c.items("empty"), dict(c["empty"]), c.get("server", "root", raw=True))
c["new"] = {"a": "1", "b": "x"}
c.set("new", "c", "z")
c.add_section("more")
c["more"]["k"] = "v"
c.remove_option("server", "long")
print(c.remove_section("empty"), c.remove_section("empty"))
out = io.StringIO()
c.write(out)
print(out.getvalue())
for f in [lambda: c.get("nope", "x"), lambda: c.get("server", "x"), lambda: str(c.getint("server", "name"))]:
    try: f()
    except (configparser.Error, ValueError) as e: print(e)
for bad in ["a = 1\n", "[s]\na\n", "[s]\na=1\na=2\n", "[s]\n[s]\n"]:
    d = configparser.ConfigParser()
    try: d.read_string(bad)
    except configparser.Error as e: print(str(e).split(":")[0])
d = configparser.ConfigParser(allow_no_value=True, interpolation=None, delimiters=("=",))
d.read_string("[m]\nskip\nx = 5%\ny:z = 1\n")
print(d.items("m")[1:], d.has_option("m", "skip"))
e = configparser.ConfigParser(interpolation=configparser.ExtendedInterpolation())
e.read_string("[a]\nx = 1\n[b]\ny = ${a:x}/$$${z}\nz = 2\n")
print(e["b"]["y"])
again = io.StringIO()
c.write(again)
g = configparser.ConfigParser()
g.read_file(io.StringIO(again.getvalue()))
print(g.read(["not_there.ini"]), g.sections(), len(g), list(g))
