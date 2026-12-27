# In a branch of a loop over instructions `continue` becomes a jump of its own: end of the round, `if (!(test)) break;`, the next instruction (dispatch.rs). When that `continue` stands
# in the else of a loop over a table of constant rows, it is inside of a C switch (few.rs), and the C `break` leaves only the switch. It matters when this is the last round.
WAYS = [[1, 2, 3], [5], [2, 4]]

def run(code: list[int]) -> tuple[int, int]:
    pc, acc = 0, 0
    while pc < len(code):
        c = code[pc]
        pc += 1
        if c == 0:
            for d in WAYS[acc % 3]:
                if d == 5: break
            else:
                continue
            acc += 100
        elif c == 1: acc += 1
        elif c == 2: acc += 2
        elif c == 3: acc -= 5
        elif c == 4: acc = acc * 2 % 100003
        elif c == 5: acc ^= 9
        else: acc += 7
        acc += 3
    return pc, acc

def walk(code: list[int]) -> list[int]:
    out: list[int] = []
    for i, c in enumerate(code):
        if c == 1: out.append(i)
        elif c == 2: out.append(-i)
        elif c == 3: out.append(i * i)
        elif c == 4:
            for d in WAYS[i % 3]:
                if d == 2: break
            else: continue
            out.append(1000 + i)
        elif c == 5: out.append(5)
        elif c == 6:
            for d in WAYS[i % 3]:
                if d == 2: break
            else: break
            out.append(2000 + i)
        out.append(0)
    return out

def main():
    for code in ([0], [0, 0], [1, 0], [2, 0], [3, 0], [0, 1], [1, 2, 3, 4, 5, 6, 0], [5, 0, 5, 0], [4, 4, 0, 0, 0], [6, 6, 0]): print(code, run(code))
    code = [(i * i + 3 * i) % 7 for i in range(500)]
    print(run(code), run(code + [0]), run(code + [1, 0]), run(code + [2, 0]))
    for code in ([4], [1, 4], [1, 1, 4], [1, 1, 1, 4], [4, 4, 4, 4, 4], [6, 1], [1, 6, 1], [1, 1, 6, 1], [5, 3, 4, 2, 4, 1, 4, 4]): print(code, walk(code))
main()
