# expected (Python): 6756257300944994.0   -- actual: 6756257300944995.0
# int / int converts both sides to double first; above 2**53 that rounds twice (CPython rounds the exact quotient once)
print(20268771902834983 / 3)
