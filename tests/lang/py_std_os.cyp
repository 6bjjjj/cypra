import os, shutil, tempfile, io
from pathlib import Path
print(os.path.join(Path("a"), "b") == os.path.join("a", "b"), os.fspath(Path("x")), os.fspath("y"), os.access(".", os.F_OK), os.access("nope", os.R_OK), os.getppid() > 0, os.SEEK_END, os.extsep, os.path.islink("."), os.path.lexists("."))
fd, p = tempfile.mkstemp(suffix=".tmp")
os.close(fd)
print(os.path.exists(p), os.path.getsize(p), p.endswith(".tmp"))
os.chmod(p, 0o444)
print(os.access(p, os.W_OK))
os.chmod(p, 0o666)
os.remove(p)
with tempfile.NamedTemporaryFile("w+", suffix=".txt", delete=False) as f:
    f.write("one\ntwo\n")
    f.seek(0)
    print(f.readline(), f.read())
print(os.path.exists(f.name))
os.unlink(f.name)
with tempfile.NamedTemporaryFile() as g:
    print(g.write(b"bytes"), g.seek(0), g.read(), os.path.basename(g.name).startswith("tmp"))
with tempfile.TemporaryDirectory() as d:
    q = Path(d) / "k.txt"
    q.write_text("data")
    print(shutil.disk_usage(d).total > 0, shutil.copy(q, Path(d) / "m.txt") is not None, sorted(os.listdir(d)))
    os.renames(os.path.join(d, "m.txt"), os.path.join(d, "sub", "n.txt"))
    print(sorted(os.listdir(d)))
a, b = io.BytesIO(b"abc" * 5), io.BytesIO()
shutil.copyfileobj(a, b)
print(b.getvalue(), shutil.get_terminal_size((100, 40)).columns > 0, os.strerror(2))
c, l = shutil.get_terminal_size()
print(c > 0, l > 0, os.path.ismount("/") if os.name != "nt" else True)
