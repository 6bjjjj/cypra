# shutil.move() deletes the source only when all of it has arrived. A folder is not moved into itself, whatever its name looks like there: with other letters (Windows)
# or through a link. (CPython compares the names only and loses the data in both cases, so this test has a fixed output.)
import os, shutil, subprocess, sys, tempfile
windows = sys.platform == "win32"
place = tempfile.TemporaryDirectory()
os.chdir(place.name)
def link_to(target: str, name: str):
    if windows: subprocess.run(f"mklink /J {name} {target}", shell=True, capture_output=True)       # a junction: everybody may make one
    else: os.symlink(target, name)
def kept(top: str) -> bool: return os.path.isfile(os.path.join(top, "keep", "data.txt"))
os.makedirs("Box/keep")
with open("Box/keep/data.txt", "w") as f: f.write("data")
link_to("Box", "other")
os.mkdir("Box/sub")
link_to(os.path.join("Box", "sub"), "deep")
for to in ["Box/new", "box/new" if windows else "Box/x/new", "other/new", "deep/new", "Box/./keep/../new"]:
    try: print("moved", shutil.move("Box", to))
    except shutil.Error as e: print("refused:", str(e).startswith("Cannot move a directory 'Box' into itself"), kept("Box"))
# a target that only looks alike is none
print(shutil.move("Box", "Box2"), kept("Box2"), os.path.exists("Box"))
# what a copy function of the program leaves out is its own business
os.mkdir("made")
calls: list[str] = []
def mine(src: str, dst: str):
    calls.append(os.path.basename(src))
    shutil.copyfile(src, dst)
shutil.copytree("Box2", "made/copy", copy_function=mine)
print(calls, kept("made/copy"))
# a further stream (Windows) that did not arrive, as on a disk that has none, is noticed before anything is deleted; copyfile() leaves it out
noticed = True
if windows:
    os.makedirs("src/sub")
    with open("src/sub/a.txt", "w") as f: f.write("main")
    with open("src/sub/a.txt:note", "w") as f: f.write("second")
    shutil.copytree("src", "less", copy_function=shutil.copyfile)
    shutil.copytree("src", "all")
    shutil._all_there("src", "all")
    noticed = False
    try: shutil._all_there("src", "less")
    except shutil.Error: noticed = True
print("noticed", noticed)
os.chdir("..")
place.cleanup()
