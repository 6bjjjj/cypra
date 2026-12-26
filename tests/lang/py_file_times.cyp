# The numbers of os.stat, setting the times, what the copies keep, and rights of new files and directories
import os, shutil, stat, sys, tempfile, time
from pathlib import Path
place = tempfile.TemporaryDirectory()
os.chdir(place.name)
with open("a", "wb") as f: f.write(b"12345")
os.utime("a", (1000000000.25, 1100000000.5))
s = os.stat("a")
print(s.st_size, s.st_atime, s.st_mtime, s.st_atime_ns, s.st_mtime_ns, s[6], s[7], s[8], len(s), stat.S_ISREG(s.st_mode), stat.S_IMODE(s.st_mode) & 0o600 == 0o600)
print(os.path.getmtime("a"), os.path.getatime("a"), Path("a").stat().st_mtime)
os.utime("a", ns=(1234567890123456700, 1234567890987654300))
print(os.stat("a").st_mtime_ns, os.stat("a").st_mtime, os.path.getmtime("a"), os.path.getmtime("a") == os.stat("a").st_mtime_ns / 1e9)
os.utime("a", (-1.5, 0))
print(os.stat("a").st_atime, os.stat("a").st_mtime)
os.utime("a", (5e8, 6e8))
for name, copy in [("copyfile", shutil.copyfile), ("copy", shutil.copy), ("copy2", shutil.copy2)]:
    copy("a", "b")
    print(name, os.path.getmtime("b") == 6e8, os.path.getsize("b"))
shutil.copystat("a", "b")
print(os.path.getmtime("b"))
os.utime("a")
Path("b").touch()
print(abs(os.path.getmtime("a") - time.time()) < 60, abs(os.path.getmtime("b") - time.time()) < 60)
if sys.platform != "win32":
    old = os.stat(".").st_mode
    os.chmod("a", 0o750)
    for copy in [shutil.copyfile, shutil.copy]:
        if os.path.exists("b"): os.remove("b")
        copy("a", "b")
        print(oct(stat.S_IMODE(os.stat("b").st_mode)), stat.filemode(os.stat("b").st_mode))
    os.mkdir("private", 0o700)
    print(stat.filemode(os.stat("private").st_mode), stat.filemode(os.stat(tempfile.mkdtemp(dir=".")).st_mode), stat.filemode(os.stat(tempfile.mkstemp(dir=".")[1]).st_mode))
with open("c", "w") as f: f.write("c")
try:
    os.rename("a", "c")
    print("replaced", sys.platform != "win32")
except FileExistsError as e: print("replaced", sys.platform == "win32")
with open("a", "w") as f: f.write("a")
os.replace("a", "c")
print(os.path.exists("a"), open("c").read())
print([stat.filemode(m) for m in [0o100644, 0o040755, 0o120777, 0o104711, 0o041777, 0o102070]], stat.S_ISDIR(0o040755), oct(stat.S_IMODE(0o104711)))
os.chdir("..")
place.cleanup()
