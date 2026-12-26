# Command lines as lists of words and back, by the rules of the Unix shell, like Python's shlex.
#
#     import shlex
#     print(shlex.split("cp 'my file.txt' dir\\ 2 # note", comments=True), shlex.quote("a b"), shlex.join(["echo", "x y"]))
#
# There is no class shlex: split() covers what it is used for.

# posix=False keeps the quotes and gives backslashes no meaning.
def split(s: str, comments: bool = False, posix: bool = True) -> list[str]:
    out: list[str] = []
    word = ""
    inside = False              # is there a word, which may be empty?
    quote = ""
    i = 0
    while i < len(s):
        c = s[i]
        if quote:
            if c == quote:
                quote = ""
                if not posix: word += c
            elif posix and c == "\\" and quote == "\"" and i + 1 < len(s) and s[i + 1] in "\"\\":
                i += 1
                word += s[i]
            else: word += c
        elif c in " \t\r\n":
            if inside: out.append(word)
            word = ""
            inside = False
        elif comments and c == "#":
            while i < len(s) and s[i] != "\n": i += 1
            continue
        elif c == "'" or c == "\"":
            quote = c
            inside = True
            if not posix: word += c
        elif c == "\\" and posix:
            i += 1
            if i == len(s): raise ValueError("No escaped character")
            word += s[i]
            inside = True
        else:
            word += c
            inside = True
        i += 1
    if quote: raise ValueError("No closing quotation")
    if inside: out.append(word)
    return out
# s as one word for the shell
def quote(s: str) -> str:
    if not s: return "''"
    if all(c.isascii() and c.isalnum() or c in "@%+=:,./-_" for c in s): return s
    return "'" + s.replace("'", "'\"'\"'") + "'"
def join(split_command) -> str: return " ".join([quote(w) for w in split_command])
