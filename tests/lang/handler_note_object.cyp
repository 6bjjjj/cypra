# The same for an object whose method is the handler
import http

class Store:
    hits: int = 0
    def hit(self, req: http.Request) -> str:
        self.hits += 1
        return str(self.hits)

def run(s: http.Server): s.serve_forever()

def main():
    s = http.Server(port=0)
    store = Store()
    s.get("/", store.hit)
    t = spawn run(s)
    print(http.get(s.url + "/").text, http.get(s.url + "/").text)
    s.close()
    t.join()
main()
