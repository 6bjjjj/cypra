import string

test "constants":
    assert string.ascii_letters == string.ascii_lowercase + string.ascii_uppercase and len(string.ascii_letters) == 52
    assert string.printable == string.digits + string.ascii_letters + string.punctuation + string.whitespace
    assert len(string.punctuation) == 32 and "~" in string.punctuation and len(string.whitespace) == 6
    assert int(string.hexdigits[15], 16) == 15 and string.octdigits == "01234567"

test "capwords":
    assert string.capwords("  hello   big\tworld ") == "Hello Big World" and string.capwords("a-bC-d", "-") == "A-Bc-D"
    assert string.capwords("") == ""

test "templates":
    t = string.Template("$who owes $${${what}} to $who_2, $who.")
    assert t.substitute({"who": "Ali", "what": "5", "who_2": "Sara"}) == "Ali owes ${5} to Sara, Ali."
    assert t.get_identifiers() == ["who", "what", "who_2"] and t.is_valid()
    assert string.Template("n = $n").substitute({"n": 3}) == "n = 3"
    assert t.safe_substitute({"who": "Ali"}) == "Ali owes ${${what}} to $who_2, Ali."
    try:
        t.substitute({"who": "Ali"})
        assert False
    except KeyError as e: assert e.message == "'what'"

test "stray dollar signs":
    bad = string.Template("costs\n 5$ or $1")
    assert not bad.is_valid() and bad.safe_substitute({"a": "b"}) == "costs\n 5$ or $1"
    try:
        bad.substitute({"a": "b"})
        assert False
    except ValueError as e: assert str(e) == "Invalid placeholder in string: line 2, col 3"
    assert not string.Template("${a").is_valid() and not string.Template("${a b}").is_valid() and not string.Template("$é").is_valid()
