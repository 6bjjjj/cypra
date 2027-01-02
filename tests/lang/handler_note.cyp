# Every connection has its own copy of what the handlers use from outside of them: a handler that changes it says so once
import http

def run(s: http.Server): s.serve_forever()

def main():
    words: list[str] = []
    def add(req: http.Request) -> str:
        words.append(req.query["w"])
        return f"{words}"
    for i in range(2):
        s = http.Server(port=0)
        s.get("/", add)
        t = spawn run(s)
        with http.Session() as one:
            print(one.get(s.url + "/?w=a").text, one.get(s.url + "/?w=b").text)       # one connection
        print(http.get(s.url + "/?w=c").text)                                         # another one
        s.close()
        t.join()
    print(words)
main()
