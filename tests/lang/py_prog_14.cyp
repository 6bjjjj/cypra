class Stack:
    def __init__(self):
        self._items = []
    def push(self, x):
        self._items.append(x)
    def pop(self):
        if not self._items:
            raise IndexError("stack is empty")
        return self._items.pop()
    def peek(self):
        return self._items[-1]
    def __len__(self):
        return len(self._items)
    def __bool__(self):
        return bool(self._items)

PREC = {"+": 1, "-": 1, "*": 2, "/": 2, "^": 3}

def tokenize(s):
    tokens = []
    i = 0
    while i < len(s):
        c = s[i]
        if c.isspace():
            i += 1
        elif c.isdigit() or c == ".":
            j = i
            while j < len(s) and (s[j].isdigit() or s[j] == "."):
                j += 1
            tokens.append(s[i:j])
            i = j
        else:
            tokens.append(c)
            i += 1
    return tokens

def to_rpn(tokens):
    out = []
    ops = Stack()
    for t in tokens:
        if t[0].isdigit():
            out.append(t)
        elif t == "(":
            ops.push(t)
        elif t == ")":
            while ops.peek() != "(":
                out.append(ops.pop())
            ops.pop()
        else:
            while ops and ops.peek() != "(" and PREC[ops.peek()] >= PREC[t]:
                out.append(ops.pop())
            ops.push(t)
    while ops:
        out.append(ops.pop())
    return out

def evaluate(rpn):
    st = []
    for t in rpn:
        if t in PREC:
            b, a = st.pop(), st.pop()
            if t == "+":
                st.append(a + b)
            elif t == "-":
                st.append(a - b)
            elif t == "*":
                st.append(a * b)
            elif t == "/":
                if b == 0:
                    raise ZeroDivisionError("division by zero in expression")
                st.append(a / b)
            else:
                st.append(a ** b)
        else:
            st.append(float(t))
    return st.pop()

for e in ["1 + 2 * 3", "(1 + 2) * 3", "10 / 4 - 1", "2 ^ 3 + 1", "1 / 0"]:
    try:
        print(e, "=", evaluate(to_rpn(tokenize(e))))
    except ZeroDivisionError as err:
        print(e, "->", err)
print(len(Stack()), bool(Stack()))
try:
    Stack().pop()
except IndexError as ex:
    print("IndexError:", ex)
