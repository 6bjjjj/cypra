import csv
extern def cys_tempdir() -> str
extern def cys_pid() -> int
extern def cys_remove(path: str)

def rows(text: str) -> list[list[str]]: return list(csv.reader(text))

test "reading":
    assert rows("a,b,c\n1,2,3\n") == [["a", "b", "c"], ["1", "2", "3"]]
    assert rows("a,b\r\n1,2") == [["a", "b"], ["1", "2"]]
    assert rows("x\n\n,\n") == [["x"], [], ["", ""]] and rows("") == []
    assert rows("\"a, b\",\"say \"\"hi\"\"\",\"\"\n") == [["a, b", "say \"hi\"", ""]]
    assert rows("1,\"two\nlines\",3\n4,5,6") == [["1", "two\nlines", "3"], ["4", "5", "6"]]
    assert rows("é,\"漢,字\"\n") == [["é", "漢,字"]]
    assert rows("a \"b\" c,\"x\"y\n") == [["a \"b\" c", "xy"]]

test "sources and options":
    assert list(csv.reader(["a;b\n", "'x;y';z"], delimiter=";", quotechar="'")) == [["a", "b"], ["x;y", "z"]]
    assert list(csv.reader("a, b, \"c d\"\n", skipinitialspace=True)) == [["a", "b", "c d"]]
    assert list(csv.reader("a\\,b,\"c\\\"d\"\n", escapechar="\\", doublequote=False)) == [["a,b", "c\"d"]]
    assert list(csv.reader("\"a\",b\n", quoting=csv.QUOTE_NONE)) == [["\"a\"", "b"]]
    n = 0
    try: list(csv.reader("\"abc", strict=True))
    except csv.Error as e:
        assert str(e) == "unexpected end of data"
        n += 1
    try: list(csv.reader("\"a\"b,c", strict=True))
    except csv.Error as e:
        assert str(e) == "',' expected after '\"'"
        n += 1
    try: csv.reader("a", delimiter="ab").__next__()
    except TypeError: n += 1
    assert n == 3 and rows("\"abc") == [["abc"]]

test "DictReader":
    r = csv.DictReader("name,age\nAli,30\n\nSara\nBob,5,extra\n", restval="?")
    assert r.fieldnames == ["name", "age"]
    assert [d for d in r] == [{"name": "Ali", "age": "30"}, {"name": "Sara", "age": "?"}, {"name": "Bob", "age": "5"}]
    assert [d["b"] for d in csv.DictReader("1,2\n3,4", fieldnames=["a", "b"])] == ["2", "4"]

class Sink:
    text: str = ""
    def write(self, s: str): self.text += s

test "writing":
    out = Sink()
    w = csv.writer(out)
    w.writerow(["id", "a, b", "say \"hi\"", "", "x\ny"])
    w.writerow([1, 2, 3])
    w.writerows([[0.5, 1e100], [-1.0, 2.0]])
    assert out.text == "id,\"a, b\",\"say \"\"hi\"\"\",,\"x\ny\"\r\n1,2,3\r\n0.5,1e+100\r\n-1.0,2.0\r\n"
    some: list[int?] = [1, None, 3]
    assert csv.to_text([some]) == "1,,3\n" and csv.to_text([[""]]) == "\"\"\n" and csv.to_text([["None"]]) == "None\n"
    assert csv.to_text([["a", "b"]], quoting=csv.QUOTE_ALL, delimiter=";", lineterminator="\r\n") == "\"a\";\"b\"\r\n"
    assert csv.to_text([["a", "b"]], quoting=csv.QUOTE_NONNUMERIC) == "\"a\",\"b\"\n" and csv.to_text([[1, 2]], quoting=csv.QUOTE_NONNUMERIC) == "1,2\n"
    assert csv.to_text([["a,b", "c"]], quoting=csv.QUOTE_NONE, escapechar="\\") == "a\\,b,c\n"
    n = 0
    try: csv.to_text([["a,b"]], quoting=csv.QUOTE_NONE)
    except csv.Error: n += 1
    assert n == 1

test "DictWriter":
    out = Sink()
    w = csv.DictWriter(out, ["b", "a"], restval="-")
    w.writeheader()
    w.writerow({"a": 1, "b": 2})
    w.writerows([{"a": 3}])
    assert out.text == "b,a\r\n2,1\r\n-,3\r\n"
    n = 0
    try: w.writerow({"c": 1})
    except ValueError as e:
        assert str(e) == "dict contains fields not in fieldnames: 'c'"
        n += 1
    assert n == 1

test "there and back, through a file":
    data = [["a", "b,c", "d\"e", "f\ng", " h ", ""], ["1", "", "", "", "", "é"], ["\r"]]
    assert rows(csv.to_text(data)) == data
    path = f"{cys_tempdir()}/cypra_csv_test_{cys_pid()}.csv"
    with open(path, "w", newline="") as f: csv.writer(f).writerows(data[:2])
    with open(path, newline="") as f: assert list(csv.reader(f)) == data[:2]
    cys_remove(path)

test "records of every form next to each other":
    text = "a,b\r\n\"x,\"\"y\"\"\",3\n\n,\n\"two\nlines\",q\na\"b,\"c\"d,e\n" + ",".join([str(i) for i in range(400)]) + "\nlast"
    got = rows(text)
    assert got[:7] == [["a", "b"], ["x,\"y\"", "3"], [], ["", ""], ["two\nlines", "q"], ["a\"b", "cd", "e"], [str(i) for i in range(400)]] and got[7] == ["last"]
    assert list(csv.reader(text.splitlines(keepends=True))) == got and rows("\"open,1\nz") == [["open,1\nz"]]
    long = "ب" * 700 + "\"" + "x" * 700
    assert rows(csv.to_text([[long, "1"]])) == [[long, "1"]]
test "many records that need the careful reader":
    text = "".join([f"\"a\"{i},b\n" if i % 2 == 0 else f"{i},\"x\"\n" for i in range(60000)])
    n = 0
    for row in csv.reader(text):
        assert row == ([f"a{n}", "b"] if n % 2 == 0 else [str(n), "x"])
        n += 1
    assert n == 60000
test "numbers and texts in one row":
    assert csv.to_text([(1, "a", 2.5, None, True), (-3, "b,", -1.0, None, False)]) == "1,a,2.5,,True\n-3,\"b,\",-1.0,,False\n"
    assert csv.to_text([(-1, 2)], delimiter="-") == "\"-1\"-2\n" and csv.to_text([[""], ["a"]]) == "\"\"\na\n"

test "numbers are not read as numbers":
    try:
        for row in csv.reader("1,\"a\"\n", quoting=csv.QUOTE_NONNUMERIC): assert False
        assert False
    except ValueError as e: assert "gives texts only" in str(e)
