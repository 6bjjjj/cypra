# tags, 8-byte parts and letters in three lists
from rng import xs_next, xs_mod
N = 4000000                              # BENCH_N
PASSES = 4
TICK, MOVE, SAY, QUIT = 0, 1, 2, 3

# What an event has besides its tag and its letters. Move: dx, dy. Say: number of letters, 0. Quit: code, 0. Tick: only zeros
struct Part:
    id: i32
    a: i16
    b: i16

def main():
    tags: list[u8] = []
    parts: list[Part] = []
    letters: list[u8] = []               # of all Say events, one after the other
    tags.reserve(N)
    parts.reserve(N)
    r: u64 = 12345
    for _ in range(N):
        r = xs_next(r)
        k = xs_mod(r, 8)
        id = i32(xs_mod(r >> 3, 100000))
        if k < 4:
            tags.append(u8(MOVE))
            parts.append(Part(id, i16(xs_mod(r >> 20, 201) - 100), i16(xs_mod(r >> 40, 201) - 100)))
        elif k < 6:
            w = xs_next(r)               # the letters have their own chain: the one of the events goes on by one step for each of them
            n = 4 + xs_mod(w, 12)
            tags.append(u8(SAY))
            parts.append(Part(id, i16(n), 0))
            for _ in range(n):
                w = xs_next(w)
                letters.append(u8(97 + xs_mod(w, 26)))
        elif k < 7:
            tags.append(u8(QUIT))
            parts.append(Part(id, i16(xs_mod(r >> 20, 256)), 0))
        else:
            tags.append(u8(TICK))
            parts.append(Part(0, 0, 0))
    letters.append(0)                    # the last events may look at the letter behind the last word
    total = 0
    for _ in range(PASSES):
        at = 0                           # where the letters of the next Say event start
        for tag, p in zip(tags, parts):
            # The kinds follow each other at random, so a branch would often be predicted wrong: masks choose what counts
            say = -int(tag == SAY)       # all bits are set or none
            total += int(p.id) + p.a + p.b + int(tag == TICK) + (int(letters[at]) & say)
            at += int(p.a) & say
    print(len(tags))
    print(total)
main()
