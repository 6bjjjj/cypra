# expected (Python): ... 3 / 1.5 ... (1, 2) / (1.5, 'a')
# actual (binary of 12:43): 3.0 / 1.5 and (1.0, 2) / (1.5, 'a'); the other lines were wrong in older builds and are right now
# A LATER plain assignment changes the type, and so the printed value, of an EARLIER finished int variable.
for a in [7]:
    print(a, a // 2)
for a in [7.5]:
    print(a)
total = 0
for i in [1, 2]: total += i
print(total)
total = 0
for v in [0.5, 1.0]: total += v
print(total)
x = 5
print(x)
x = 2.5
print(x)
def g():
    for i in range(2):
        y = 1
        print(y)
    y = 2.5
    print(y)
g()
p = (1, 2)
print(p)
p = (1.5, "a")
print(p)
