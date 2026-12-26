# list of enum objects, text as str
from rng import xs_next, xs_mod
N = 4000000                              # BENCH_N
PASSES = 4

enum Event:
    Tick
    Move(id: i32, dx: i16, dy: i16)
    Say(id: i32, text: str)
    Quit(id: i32, code: u8)

    def contrib(self) -> int:
        match self:
            case Tick: return 1
            case Move(id, dx, dy): return id + dx + dy
            case Say(id, text): return id + len(text) + ord(text[0])
            case Quit(id, code): return id + code

# A word of 4..15 letters from its own chain, so that the caller's stream advances once per event whatever the variant is
def word(seed: u64) -> str:
    r = xs_next(seed)
    letters: list[u8] = []
    for _ in range(4 + xs_mod(r, 12)):
        r = xs_next(r)
        letters.append(u8(ord("a") + xs_mod(r, 26)))
    return letters.decode()

def event(r: u64) -> Event:
    id = i32(xs_mod(r >> 3, 100000))
    k = xs_mod(r, 8)
    if k < 4: return Event.Move(id, i16(xs_mod(r >> 20, 201) - 100), i16(xs_mod(r >> 40, 201) - 100))
    if k < 6: return Event.Say(id, word(r))
    if k < 7: return Event.Quit(id, u8(xs_mod(r >> 20, 256)))
    return Event.Tick

def main():
    log: list[Event] = []
    r: u64 = 12345
    for _ in range(N):
        r = xs_next(r)
        log.append(event(r))
    total = 0
    for _ in range(PASSES):
        for e in log: total += e.contrib()
    print(len(log))
    print(total)
main()
