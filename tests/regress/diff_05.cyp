# expected (Python): 20 1234 1200   -- actual: 20.0 1234.0 1200.0
# round(int, n) must stay an int
print(round(15, -1), round(1234, 2), round(1234, -2))
