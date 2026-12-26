import textwrap

TEXT = "The quick brown fox jumps over the lazy dog, and the well-known supercalifragilistic word follows."

test "wrap and fill":
    assert textwrap.wrap(TEXT, 30) == ["The quick brown fox jumps over", "the lazy dog, and the well-", "known supercalifragilistic", "word follows."]
    assert textwrap.wrap(TEXT, 30, break_on_hyphens=False) == ["The quick brown fox jumps over", "the lazy dog, and the", "well-known", "supercalifragilistic word", "follows."]
    assert textwrap.wrap("abcdefghij kl", 4) == ["abcd", "efgh", "ij", "kl"]
    assert textwrap.wrap("abcdefghij kl", 4, break_long_words=False) == ["abcdefghij", "kl"]
    assert textwrap.fill("a b c d", 3) == "a b\nc d" and textwrap.wrap("") == [] and textwrap.wrap("  \n ") == []
    assert textwrap.fill("aaa bbb ccc", 9, initial_indent="* ", subsequent_indent="  ") == "* aaa bbb\n  ccc"
    assert textwrap.wrap("a\tb\nc", 20) == ["a       b c"] and textwrap.wrap("a\tb", 20, tabsize=2) == ["a b"]
    assert textwrap.wrap("one -- two--three", 6) == ["one --", "two--", "three"]
    assert textwrap.wrap("End. Next one.", 40, fix_sentence_endings=True) == ["End.  Next one."]
    w = textwrap.TextWrapper(width=5)
    assert w.wrap("aa bb cc") == ["aa bb", "cc"]

test "max_lines":
    assert textwrap.wrap(TEXT, 20, max_lines=2) == ["The quick brown fox", "jumps over the [...]"]
    assert textwrap.shorten("Hello  world!\nHow are you?", 21) == "Hello world! [...]"
    assert textwrap.shorten("Hello world", 5, placeholder="...") == "..." and textwrap.shorten("Hello", 5) == "Hello"

test "errors":
    n = 0
    try: textwrap.wrap("a", 0)
    except ValueError as e:
        assert str(e) == "invalid width 0 (must be > 0)"
        n += 1
    try: textwrap.shorten("a b c d", 3)
    except ValueError as e:
        assert str(e) == "placeholder too large for max width"
        n += 1
    assert n == 2

test "a long word next to a deep indent ends":
    assert textwrap.wrap("abc", 2, subsequent_indent="    ", drop_whitespace=False) == ["ab", "    c"]

test "dedent":
    assert textwrap.dedent("  a\n    b\n\n  c") == "a\n  b\n\nc"
    assert textwrap.dedent("\n    x\n   \n    y\n") == "\nx\n\ny\n"
    assert textwrap.dedent("\ta\n  b") == "\ta\n  b" and textwrap.dedent("a\n  b") == "a\n  b" and textwrap.dedent("") == ""

test "indent":
    assert textwrap.indent("a\n\n  b\n", "> ") == "> a\n\n>   b\n"
    assert textwrap.indent("a\n\nb", "+", lambda line: True) == "+a\n+\n+b"
    assert textwrap.indent("a\r\nb\rc", "-") == "-a\r\n-b\r-c"
