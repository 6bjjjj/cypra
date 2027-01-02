# error: data race
# seek() and readline() of one file are two steps: another round may move the position between them
with open("rec.bin", "wb") as w:
    for i in range(100): w.write(f"{i:07d}\n".encode())
f = open("rec.bin", "rb")
bad = 0
parallel for i in range(100):
    f.seek(i * 8)
    bad += 1
print(bad)
