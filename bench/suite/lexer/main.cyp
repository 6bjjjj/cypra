# lexer: tokenises a generated source text (input.src) of a small language and counts the tokens by kind.
# Identifiers, keywords, integers (decimal or 0x hex), floats, strings with backslash escapes, operators of one or two
# characters; comments run from '#' to the end of the line and are counted but not kept. Then it adds up the values of
# the integer and float literals, the lengths of the decoded strings, and counts every operator.

from dataclasses import dataclass

KINDS = ["ident", "keyword", "int", "float", "string", "op"]
KEYWORDS = {"fn", "let", "if", "else", "while", "for", "in", "return", "true", "false", "null", "and", "or", "not",
            "break", "continue", "struct"}
OPERATORS = {"==", "!=", "<=", ">=", "&&", "||", "->", "+=", "-=", "*=", "/=", "::",
             "+", "-", "*", "/", "%", "<", ">", "=", "!", "&", "|", "^", "~", "(", ")", "{", "}", "[", "]", ",", ";", ".", ":"}
ESCAPES = {"n": "\n", "t": "\t", '"': '"', "\\": "\\"}
HEX_DIGITS = "0123456789abcdefABCDEF"


@dataclass
class Token:
    kind: str
    text: str
    line: int


class LexError(Exception):
    pass


def tokenize(src: str) -> tuple[list[Token], int, int]:
    """the tokens, the number of comments and the number of lines"""
    tokens: list[Token] = []
    comments = 0
    line = 1
    i = 0
    n = len(src)
    while i < n:
        c = src[i]
        if c == "\n":
            line += 1
            i += 1
        elif c == " " or c == "\t" or c == "\r":
            i += 1
        elif c == "#":
            end = src.find("\n", i)
            i = n if end < 0 else end
            comments += 1
        elif c.isalpha() or c == "_":
            start = i
            i += 1
            while i < n and (src[i].isalnum() or src[i] == "_"):
                i += 1
            word = src[start:i]
            tokens.append(Token("keyword" if word in KEYWORDS else "ident", word, line))
        elif c.isdigit():
            start = i
            if src.startswith("0x", i):
                i += 2
                while i < n and src[i] in HEX_DIGITS:
                    i += 1
                tokens.append(Token("int", src[start:i], line))
            else:
                while i < n and src[i].isdigit():
                    i += 1
                if i + 1 < n and src[i] == "." and src[i + 1].isdigit():
                    i += 1
                    while i < n and src[i].isdigit():
                        i += 1
                    tokens.append(Token("float", src[start:i], line))
                else:
                    tokens.append(Token("int", src[start:i], line))
        elif c == '"':
            i += 1
            start = i
            parts: list[str] = []
            while True:
                if i >= n or src[i] == "\n":
                    raise LexError(f"line {line}: unterminated string")
                ch = src[i]
                if ch == '"':
                    break
                if ch == "\\":
                    parts.append(src[start:i])
                    escaped = src[i + 1]
                    parts.append(ESCAPES.get(escaped, escaped))
                    i += 2
                    start = i
                else:
                    i += 1
            parts.append(src[start:i])
            i += 1
            tokens.append(Token("string", "".join(parts), line))
        elif src[i:i + 2] in OPERATORS:
            tokens.append(Token("op", src[i:i + 2], line))
            i += 2
        elif c in OPERATORS:
            tokens.append(Token("op", c, line))
            i += 1
        else:
            raise LexError(f"line {line}: unexpected character {c!r}")
    return tokens, comments, line


def main():
    with open("input.src", encoding="utf-8") as f:
        src = f.read()
    tokens, comments, lines = tokenize(src)
    counts = {kind: 0 for kind in KINDS}
    operators: dict[str, int] = {}
    int_sum = 0
    float_sum = 0.0
    string_chars = 0
    for token in tokens:
        counts[token.kind] += 1
        if token.kind == "op":
            operators[token.text] = operators.get(token.text, 0) + 1
        elif token.kind == "int":
            int_sum += int(token.text, 16) if token.text.startswith("0x") else int(token.text)
        elif token.kind == "float":
            float_sum += float(token.text)
        elif token.kind == "string":
            string_chars += len(token.text)
    print(f"{len(src)} chars, {lines} lines, {len(tokens)} tokens, {comments} comments")
    for kind in KINDS:
        print(f"{kind:8} {counts[kind]}")
    print(f"int sum {int_sum}, float sum {float_sum:.3f}, string chars {string_chars}")
    for op, count in sorted(operators.items()):
        print(f"op {op:3} {count}")


if __name__ == "__main__":
    main()
