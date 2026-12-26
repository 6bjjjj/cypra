import tempfile, os
from tempfile import path

test "directory":
    keep = ""
    with tempfile.TemporaryDirectory(prefix="cypra_") as d:
        keep = d
        assert path.isdir(d) and path.basename(d).startswith("cypra_") and path.samefile(path.dirname(d), tempfile.gettempdir())
        inner = tempfile.mkdtemp(dir=d)
        with open(path.join(inner, "f.txt"), "w") as f: f.write("x")
        p = tempfile.mkstemp(".log", "a", d)[1]
        assert path.getsize(p) == 0 and p.endswith(".log") and path.basename(p).startswith("a") and p != tempfile.mkstemp(".log", "a", d)[1]
    assert not path.exists(keep)

test "file":
    name = ""
    with tempfile.NamedTemporaryFile("w+", suffix=".txt") as f:
        name = f.name
        f.write("hello\n")
        f.file.write("world")
        assert f.read_back() == "hello\nworld" and name.endswith(".txt")
    assert not path.exists(name)
    g = tempfile.NamedTemporaryFile("wb", delete=False)
    g.write(b"\x00\x01")
    g.close()
    assert path.getsize(g.name) == 2
    os.unlink(g.name)
    assert not path.exists(g.name) and g.closed
