import glob
from glob import path, fnmatch, fnmatchcase

extern def cys_tempdir() -> str
extern def cys_pid() -> int
extern def cys_mkdir(path: str, parents: bool)
extern def cys_remove(path: str)
extern def cys_rmdir(path: str)

test "fnmatch":
    for n, p, want in [("a.txt", "*.txt", True), ("a.txt", "*.tx", False), ("abc", "a?c", True), ("abc", "a??c", False), ("", "*", True), ("", "", True), ("", "?", False),
                       ("a", "[abc]", True), ("d", "[a-c]", False), ("d", "[!a-c]", True), ("]", "[]]", True), ("-", "[a-]", True), ("[x", "[x", True), ("x", "[x", False),
                       ("aXbXc", "a*b*c", True), ("aXbXcd", "a*b*c", False), ("a" * 60, "a*" * 20 + "b", False), ("é.é", "?.?", True), ("a/b", "a*b", True), ("ab", "**b", True)]:
        assert fnmatchcase(n, p) == want, f"{n} {p}"
    assert not fnmatchcase("A", "a") and glob.filter(["a.c", "b.h", "c.c"], "*.c") == ["a.c", "c.c"] and fnmatch("x", "X") == (path.sep == "\\")

test "glob":
    top = f"{cys_tempdir()}/cypra_glob_{cys_pid()}"
    files = ["a.txt", "b.txt", "c.md", ".hidden.txt", "d1/x.txt", "d1/y.md", "d1/e/z.txt", "d2/x.txt", ".git/h.txt", "[q].txt"]
    for d in ["", "/d1/e", "/d2", "/.git"]: cys_mkdir(top + d, True)
    for f in files: open(top + "/" + f, "w").close()
    def g(p: str, r: bool = False, h: bool = False) -> str:
        return " ".join([x.replace("\\", "/") for x in glob.glob(p, root_dir=top, recursive=r, include_hidden=h)])
    assert g("*.txt") == "[q].txt a.txt b.txt" and g("*.txt", h=True) == ".hidden.txt [q].txt a.txt b.txt" and g(".*.txt") == ".hidden.txt"
    assert g("*/x.txt") == "d1/x.txt d2/x.txt" and g("d?/*.md") == "d1/y.md" and g("a.txt") == "a.txt" and g("nope") == "" and g("nope/*") == ""
    assert g("**/*.txt", True) == "[q].txt a.txt b.txt d1/x.txt d1/e/z.txt d2/x.txt" and g("d1/**", True) == "d1/ d1/e d1/e/z.txt d1/x.txt d1/y.md"
    assert g("**/x.txt", True) == "d1/x.txt d2/x.txt" and g("d*/") == "d1/ d2/" and g("**/e/**/*.txt", True) == "d1/e/z.txt" and g("**/*.txt") == "d1/x.txt d2/x.txt"
    assert g("[[]q].txt") == "[q].txt" and glob.escape("[q]*.txt") == "[[]q][*].txt" and g(glob.escape("[q].txt")) == "[q].txt"
    assert len(glob.glob(top + "/*.txt")) == 3 and len(list(glob.iglob(top + "/**/*.txt", recursive=True))) == 6 and path.isfile(glob.glob(top + "/a*")[0])
    assert glob.has_magic("a[b") and not glob.has_magic("ab")
    for f in files: cys_remove(top + "/" + f)
    for d in ["/d1/e", "/d1", "/d2", "/.git", ""]: cys_rmdir(top + d)
