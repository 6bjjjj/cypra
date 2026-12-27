A = [[1, 2], [3, 4]]
B = [[5, 6], [7, 8]]
def work(k: int) -> int: return sum(r[0] for r in A) + k
def main():
    t = spawn work(1)
    for name, m in [("A", A), ("B", B)]: print(name, m)
    B.append([9, 9])
    print(t.join(), B)
main()
