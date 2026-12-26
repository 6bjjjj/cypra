def outer(n):
    def f(k):
        return 0 if k <= 0 else g(k - 1) + 1
    def g(k):
        return 0 if k <= 0 else f(k - 2) + 10
    return f(n)
print(outer(9))
def late():
    def show():
        print("x is", x)
    x = 5
    show()
    x = 6
    show()
late()
def three(n):
    log = []
    def a(k):
        log.append("a")
        if k > 0: b(k - 1)
    def b(k):
        log.append("b")
        if k > 0: c(k - 1)
    def c(k):
        log.append("c")
        if k > 0: a(k - 1)
    a(n)
    return "".join(log)
print(three(7))
def parse(text):
    pos = 0
    def peek():
        return text[pos] if pos < len(text) else ""
    def take():
        nonlocal pos
        c = text[pos]
        pos += 1
        return c
    def expr():
        v = term()
        while peek() in ("+", "-") and peek():
            if take() == "+":
                v += term()
            else:
                v -= term()
        return v
    def term():
        v = atom()
        while peek() == "*":
            take()
            v *= atom()
        return v
    def atom():
        if peek() == "(":
            take()
            v = expr()
            take()
            return v
        n = ""
        while peek().isdigit():
            n += take()
        return int(n)
    return expr()
print(parse("2*(3+4)-5"), parse("10"))
def counter():
    def show():
        return f"{name}: {count}"
    name = "c"
    count = 0
    def bump():
        nonlocal count
        count += 1
    bump(); bump()
    return show()
print(counter())
def main():
    def helper(x):
        return x * factor
    factor = 3
    for i in range(2):
        print(helper(i))
main()
