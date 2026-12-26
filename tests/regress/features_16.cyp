# EXPECTED: compile error
# ACTUAL:   compiles; 32154 instead of 300001: shared object reached through a caught exception
class E(Exception):
    data: list[int]
def main():
    xs = [1]
    parallel for i in range(300000):
        try:
            raise E("a", xs)
        except E as e:
            e.data.append(i)
    print(len(xs), "expected 300001")
main()
