# EXPECTED: a b
# ACTUAL:   see output
def main():
    s = "ab"
    s, t = s
    print(s, t)
