# default options + options of the user
BASE = ["-O2", "-g"]
def command(file: str) -> str: return " ".join(BASE + [file])
def main():
    ts = [spawn command(f) for f in ["a.c", "b.c"]]
    extra = BASE + ["-v"]
    extra.append("main.c")
    print([t.join() for t in ts], extra)
main()
