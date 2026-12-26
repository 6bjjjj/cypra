# EXPECTED: OverflowError
# ACTUAL:   i wraps around to -9223372036854775808 silently
def main():
    xs = [1, 2, 3, 4]
    try:
        for i, x in enumerate(xs, 9223372036854775805):
            print(i, i + 1)
    except OverflowError as e:
        print("ok", e)
    try:
        t = 0
        for i, x in enumerate(xs, 4611686018427387904):
            t += i * 2
        print("t", t)
    except OverflowError as e:
        print("ok", e)
main()
