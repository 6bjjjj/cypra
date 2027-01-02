# No handler here changes anything that is older than the request, so there is no note: variables of its own, also of a function inside of it, and channels
import http

class Row:
    n: int = 0
def count(words: list[str]) -> dict[str, int]:
    out: dict[str, int] = {}
    for w in words: out[w] = out.get(w, 0) + 1
    return out
def main():
    names = ["a", "b"]
    asks = Channel[str](4)
    def page(req: http.Request) -> str:
        total = 0
        def add(n: int):
            nonlocal total
            total += n
        for n in names: add(len(n))
        rows = sorted(names, key=lambda x: -len(x))
        r = Row()
        r.n += 1
        asks.send("x")
        asks.recv()
        return f"{total} {rows} {count(rows)} {r.n}"
    def parts(req: http.Request):
        for n in names: yield n
    s = http.Server(port=0)
    s.get("/", page)
    s.get("/parts", parts)
    s.on_error(lambda req, status, reason: f"{status}")
    def run(s: http.Server): s.serve_forever()
    t = spawn run(s)
    print(http.get(s.url + "/").text, http.get(s.url + "/parts").text, http.get(s.url + "/no").text)
    s.close()
    t.join()
main()
