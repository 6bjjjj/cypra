# Texts that begin empty and grow by texts that are put together: the first step must not keep the memory of the pieces.
class Log:
    def __init__(self): self.text = ""

def use_stack(n: int) -> int: # writes over what a finished call left on the stack
    return len(f"{n:>150}") + len(f"{'#' * 90}{n}")

def once(name: str, n: int) -> str:
    s = ""
    s += f"{name} has {n} things and more text"
    use_stack(n)
    return s

def lines(n: int) -> str:
    s = ""
    for i in range(n):
        s += f"line {i} of this text, " + str(i * 0.5) + "\n"
        use_stack(i)
    return s

def field(n: int) -> str:
    l = Log()
    for i in range(n):
        l.text += "<" + ",".join(str(j) for j in range(i % 9)) + ">"
        use_stack(i)
    return l.text

def reset(n: int) -> list[str]:
    out: list[str] = []
    s = ""
    for i in range(n):
        s = s + f"part {i} é" + ("|" if i % 2 else "")
        if i % 7 == 6:
            out.append(s)
            s = ""
        use_stack(i)
    return out + [s]

g = ""
for i in range(5):
    g += f"{i}: " + "ab" * 10 + ";"
    use_stack(i)
print(once("somebody", 3), once("", 123456789))
print(len(lines(300)), lines(3), hash(lines(20)) == hash(lines(20)))
print(field(12))
print(reset(20))
print(g, len(g))
