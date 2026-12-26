print("%s has %d items costing %.2f" % ("cart", 3, 9.99))
print("%5d|%-5d|%05d|%+d|% d|%x|%X|%#x|%o" % (42, 42, 42, 42, 42, 255, 255, 255, 8))
print("%10s|%-10s|%.2s|%r|%c%c" % ("ab", "ab", "abcdef", "q'", "x", 65))
print("%e %E %g %G %.3g %10.3f %-10.2f|" % (12345.678, 0.00012, 1e10, 1e-7, 3.14159, 2.5, 2.5))
print("%d%%" % 50, "%s" % None, "%s" % [1, 2], "%d" % 3.99, "%s" % True, "%d" % True)
print("%(name)s is %(age)d years" % {"name": "Ali", "age": 30})
person = {"name": "Sara", "city": "Basra"}
print("%(name)s from %(city)s" % person)
pair = (1, "two")
print("%s-%s" % pair)
print("%*d|%-*d|" % (6, 42, 6, 42))
fmt = "%-8s|%6.2f|%3d"
for row in [("a", 1.5, 2), ("bb", 22.75, 13)]:
    print(fmt % row)
print("{} and {}".format("a", "b"), "{0}-{1}-{0}".format(1, 2), "{name}:{age:03d}".format(name="Z", age=7))
print("{:>8}|{:<8}|{:^8}|{:*^9}".format("r", "l", "c", "m"))
print("{:,} {:.3f} {:e} {:%} {:b} {:x}".format(1234567, 3.14159, 12345.6789, 0.25, 10, 255))
print("{!r} {!s:>5}".format("q", 12), "{{}} {}".format(1))
class P:
    def __init__(self, x, y):
        self.x = x
        self.y = y
p = P(3, 4)
print("({0.x}, {0.y})".format(p), "{0[1]} {d[k]}".format([5, 6], d={"k": "v"}))
print("{:{w}.{p}f}|{:>{w}}".format(3.14159, "z", w=8, p=2))
line = "{:<10}{:>5}"
for a, b in [("x", 1), ("yy", 22)]:
    print(line.format(a, b))
xs = ["p", "q", "r"]
print("{}/{}/{}".format(*xs))
print("{2}{1}{0}".format(*"abc"))
data = {"first": "Ada", "last": "Lovelace"}
print("{first} {last}".format(**data))
template = "Dear {name}, you owe {amount:.2f}"
print(template.format(name="Bob", amount=12.5))
print("%s" % p.x, "%s, %s" % (p.x, p.y))
print("=" * 10 + "%3d" % 7)
print("%.1f%%" % 12.345, "%5.1f%%" % 5)
print("{0:<{1}}|".format("ab", 5))
print("Total: {:8.2f}".format(3), "{:5}|{:<5}|".format(42, 42), "{:05.1f}".format(2.25))
n = 3
print("n = {}".format(n) + "!", "{} {}".format(n, [n]), "{:d}".format(n))
