# The text of an OSError shows names as repr() does, both of them where there are two, and errno, strerror and filename give the parts back
import os, shutil, tempfile
from pathlib import Path
# On Windows CPython has the texts and numbers of Windows ([WinError 2] ...), so only the part with the names is compared there
def text(e) -> str: return str(e)[str(e).find(": "):] if os.name == "nt" else f"{e.strerror} | {e}"
place = tempfile.TemporaryDirectory()
os.chdir(place.name)
def tell(f):
    try: print("no error", f())
    except OSError as e: print(type(e).__name__, e.errno, repr(e.filename), "|", text(e))
os.mkdir("folder")
with open("folder/a.txt", "w") as f: f.write("x")
for name in ["none", "it's", "folder/it's: 'no'", "tab\there", "\u0645\u0644\u0641", "x\u200by", "no/such/file"]:
    tell(lambda: open(name).read())
    tell(lambda: str(os.stat(name).st_size))
    tell(lambda: str(os.listdir(name)))
tell(lambda: open(os.path.join("folder", "none.txt")).read())
tell(lambda: open("folder").read())
tell(lambda: open("folder", "w").write("x"))
tell(lambda: Path("folder", "b", "c").read_text())
def two(f):
    try: f()
    except OSError as e: print(type(e).__name__, e.errno, repr(e.filename), repr(e.filename2), "|", text(e))
two(lambda: os.rename("it's", "b"))
two(lambda: os.replace(os.path.join("folder", "x"), "b"))
two(lambda: os.rename("folder/a.txt", "no/b"))
two(lambda: Path("gone").rename("b"))
two(lambda: os.link("gone", "b"))
try: raise OSError("only a text: 'a'")
except OSError as e: print(e.errno, e.strerror, e.filename, e)
os.chdir("..")
place.cleanup()
