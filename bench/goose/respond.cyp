# struct DTO with str and list, f-strings
from rng import xs_next, xs_mod
N = 400000                               # BENCH_N

struct Item:
    sku: str
    qty: int
    price: int
struct Resp:
    id: int
    user: str
    items: list[Item]

# A user name of 3..10 letters; one in eight carries a quote or a backslash, so that the renderer has something to escape
def name_of(seed: u64) -> str:
    r = xs_next(seed)
    n = 3 + xs_mod(r, 8)
    odd = xs_mod(r >> 8, 8) == 0
    s: list[u8] = []
    for i in range(n):
        r = xs_next(r)
        if odd and i == 1: s.append(u8(ord("\"") if xs_mod(r, 2) == 0 else ord("\\")))
        else: s.append(u8(ord("a") + xs_mod(r, 26)))
    return s.decode()

# A stock keeping unit: two letters and four digits
def sku_of(seed: u64) -> str:
    r = xs_next(seed)
    s = [u8(ord("A") + xs_mod(r, 26)), u8(ord("A") + xs_mod(r >> 8, 26))]
    for _ in range(4):
        r = xs_next(r)
        s.append(u8(ord("0") + xs_mod(r, 10)))
    return s.decode()

def make_items(seed: u64, n: int) -> list[Item]:
    items: list[Item] = []
    r = seed
    for _ in range(n):
        r = xs_next(r)
        items.append(Item(sku_of(r), 1 + xs_mod(r >> 8, 5), 100 + xs_mod(r >> 16, 99900)))
    return items

def quote(s: str) -> str: return '"' + s.replace("\\", "\\\\").replace('"', '\\"') + '"'

def render(resp: Resp) -> str:
    items = ",".join([f'{{"sku":{quote(it.sku)},"qty":{it.qty},"price":{it.price}}}' for it in resp.items])
    total = sum(it.qty * it.price for it in resp.items)
    return f'{{"id":{resp.id},"user":{quote(resp.user)},"items":[{items}],"total":{total}}}'

def fnv(data: bytes) -> u64:
    h: u64 = 0xcbf29ce484222325
    for b in data: h = (h ^ b) *% 0x100000001b3
    return h

# One request: the response object and its rendering are both temporaries
def handle(seed: u64) -> (u64, int):
    r = xs_next(seed)
    n = 1 + xs_mod(r, 8)
    resp = Resp(xs_mod(r >> 4, 1000000), name_of(r >> 8), make_items(r >> 16, n))
    out = render(resp).encode()
    return fnv(out), len(out)

def main():
    seed: u64 = 12345
    h: u64 = 0
    size = 0
    for i in range(N):
        seed = xs_next(seed)
        hh, n = handle(seed)
        h ^= hh *% 31 +% u64(i)
        size += n
    print(N)
    print(size)
    print(h)
main()
