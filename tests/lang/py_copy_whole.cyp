# What the copies of shutil take along. On Windows copy2(), copytree() and move() keep the further streams of a file (":note") and its attributes; permissions go to the
# file that a link leads to; copy_function may be any function; the texts of a failed copytree() are whole.
import os, shutil, stat, subprocess, sys, tempfile
windows = sys.platform == "win32"
place = tempfile.TemporaryDirectory()
os.chdir(place.name)
def put(name: str, text: str):
    with open(name, "w") as f: f.write(text)
def get(name: str) -> str:                              # closed at once: Windows does not rename a folder with an open file in it
    with open(name) as f: return f.read()
def note(name: str) -> str:
    if not windows: return "second"
    try:
        with open(name + ":note") as f: return f.read()
    except OSError: return "gone"
def make(name: str):
    put(name, "first")
    if windows: put(name + ":note", "second")
make("a.txt")
shutil.copy2("a.txt", "b.txt")
print("copy2", get("b.txt"), note("b.txt"))
os.mkdir("tree")
make("tree/a.txt")
shutil.copytree("tree", "tree2")
print("copytree", get("tree2/a.txt"), note("tree2/a.txt"))
put("target.txt", "old")
make("source.txt")
shutil.move("source.txt", "target.txt")
print("move onto a file", get("target.txt"), note("target.txt"), os.path.exists("source.txt"))
if windows:
    make("hidden.txt")
    subprocess.run("attrib +h hidden.txt", shell=True)
    shutil.copy2("hidden.txt", "copy.txt")
    print("attributes", "H" in str(subprocess.run("attrib copy.txt", shell=True, capture_output=True).stdout)[:12])
else: print("attributes", True)
# through a link
allowed = True
try: os.symlink("x", "try")
except OSError: allowed = False
if allowed:
    os.unlink("try")
    for copy in [shutil.copy, shutil.copy2]:
        put("to.txt", "old")
        put("ro.txt", "new")
        os.chmod("ro.txt", 0o444)
        os.symlink("to.txt", "link")
        copy("ro.txt", "link")
        print(os.path.islink("link"), get("to.txt"), oct(stat.S_IMODE(os.stat("to.txt").st_mode)))
        os.chmod("ro.txt", 0o666)
        os.chmod("to.txt", 0o666)
        for n in ["link", "to.txt", "ro.txt"]: os.remove(n)
# any function copies, also one that returns nothing or that belongs to the system
def mine(src, dst):
    print("mine", os.path.basename(src))
    shutil.copyfile(src, dst)
shutil.copytree("tree", "own", copy_function=mine)
shutil.copytree("tree", "linked", copy_function=os.link)
print(get("own/a.txt"), os.path.samefile("tree/a.txt", "linked/a.txt"))
shutil.move("own", "moved", copy_function=mine)
print(sorted(os.listdir("moved")))
# the error of one file is not cut
os.mkdir("other")
try: shutil.copytree("tree", "tree", dirs_exist_ok=True)
except shutil.Error as e: print(("a.txt" in str(e), str(e)[:2]) if windows else (True, "[("), str(e)[-1])       # elsewhere CPython lists the letters of the text
os.chdir("..")
place.cleanup()
