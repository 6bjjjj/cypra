# The web service of examples/apps/chess, asked over the network: positions, moves of the engine, wrong input, wrong addresses,
# clients that leave, damaged positions, many clients at once. The page itself is tested by tests/tools/chess_page_test.mjs.
import http
import json
import net
import random
import time
from examples.apps.chess.server import Service

def ask(url: str, path: str, body: str) -> json.Value:
    r = http.post(url + path, json=body, timeout=30)
    print(r.status, r.headers["Content-Type"], end=" ")
    return json.loads(r.text)

def state(url: str, body: str):
    a = ask(url, "/api/state", body)
    print(a["fen"].as_str(), a["turn"], a["check"], len(a["legal"]), len(a["legal_san"]), a["san"], a["result"], a["reason"], sep=" | ")

def think(url: str, body: str):
    a = ask(url, "/api/think", body)
    fast = a["ms"].as_int() <= 1000 and a["nps"].as_int() >= 0
    print(a["move"], a["san"], a["mate"], a["pv"], fast, sep=" | ")

def wrong(url: str, path: str, body: str):
    print(ask(url, path, body)["error"].as_str().split(":")[0])

# A wrong path or method: the answer is JSON, too
def refused(url: str, method: str, path: str):
    r = http.request(method, url + path, json="{}")
    print(method, path, r.status, r.headers["Content-Type"], r.headers.get("Allow"), json.loads(r.text)["error"].as_str(), sep=" | ")

# Asks for a long search and leaves; or leaves in the middle of the request
def leave(url: str, whole: bool):
    body = '{"moves": ["e2e4", "e7e5"], "ms": 700, "book": false}'
    with net.connect("127.0.0.1", int(url.split(":")[-1])) as c:
        c.send_text(f"POST /api/think HTTP/1.1\r\nHost: x\r\nContent-Length: {len(body)}\r\n\r\n{body if whole else body[:9]}")
        time.sleep(0.02)

# Positions with random damage: each one is refused with a reason, or it is one that the service writes the same way again.
def damage(url: str, rounds: int) -> str:
    rng = random.Random(7)
    good = ["rnbqkbnr/pppppppp/8/8/8/8/PPPPPPPP/RNBQKBNR w KQkq - 0 1", "r3k2r/p1ppqpb1/bn2pnp1/3PN3/1p2P3/2N2Q1p/PPPBBPPP/R3K2R w KQkq - 0 1", "rnbqkbnr/ppp1p1pp/8/3pPp2/8/8/PPPP1PPP/RNBQKBNR w KQkq f6 0 3"]
    accepted = refusals = 0
    with http.Session() as web:
        for _ in range(rounds):
            fen = list(rng.choice(good))
            for _ in range(rng.randint(1, 3)): fen[rng.randrange(len(fen))] = rng.choice(list("KQRBNPkqrbnp1238/ -wbe6٣\\\"<\0"))
            r = web.post(url + "/api/state", json=json.dumps({"start": "".join(fen)}))
            a = json.loads(r.text)
            if r.status == 400 and a["error"].as_str().startswith("invalid 'start': "): refusals += 1
            elif r.status == 200 and web.post(url + "/api/state", json=json.dumps({"start": a["fen"]})).text == r.text: accepted += 1
            else: return f"{''.join(fen)!r}: {r.status} {r.text}"
    return f"{accepted > 0} {refusals > 0}"

def client(url: str, level: int) -> bool:
    start = time.perf_counter()
    r = http.post(url + "/api/think", json=json.dumps({"start": "", "moves": ["e2e4"], "ms": 300, "level": level, "book": False}), timeout=30)
    a = json.loads(r.text)
    legal = json.loads(http.post(url + "/api/state", json='{"moves": ["e2e4"]}').text)["legal"]
    return a["move"] in legal and time.perf_counter() - start < 5

def main():
    with Service() as s:
        u = s.url
        page = http.get(u + "/")
        print(page.status, page.headers["Content-Type"], "default-src 'none'" in page.headers["Content-Security-Policy"], page.text.startswith("<!doctype html>"))
        state(u, '{"start": "", "moves": []}')
        state(u, '{}')
        state(u, '{"start": "", "moves": ["e2e4", "e7e5", "g1f3", "b8c6", "f1c4", "g8f6", "e1g1"]}')
        state(u, '{"start": "", "moves": ["f2f3", "e7e5", "g2g4", "d8h4"]}')
        state(u, '{"start": "8/P6k/8/8/8/8/8/K7 w - - 0 1", "moves": ["a7a8n"]}')
        state(u, '{"start": "", "moves": ["g1f3", "g8f6", "f3g1", "f6g8", "g1f3", "g8f6", "f3g1", "f6g8"]}')
        state(u, '{"start": "7k/5Q2/8/8/8/8/8/K7 b - - 0 1"}')
        think(u, '{"start": "6k1/5ppp/8/8/8/8/5PPP/R5K1 w - - 0 1", "ms": 200}')
        think(u, '{"start": "", "moves": ["f2f3", "e7e5", "g2g4"], "ms": 200, "level": 10, "book": false}')
        think(u, '{"start": "", "moves": ["f2f3", "e7e5", "g2g4", "d8h4"], "ms": 200}')
        for body in ["", "nothing", "[]", "null", '{"moves": ', '{"start": 5}', '{"moves": "e2e4"}', '{"moves": [1]}', '{"moves": ["e2e5"]}', '{"moves": ["e2e4", "' + "x" * 50 + '"]}',
                     '{"start": "' + "8" * 200 + '"}', '{"start": "8/8/8/8/8/8/8/8 w - - 0 1"}', '{"start": "日本"}', "[" * 60000, '{"start": "' + "k" * 70000 + '"}',
                     json.dumps({"moves": ["e2e4"] * 2001}), "[" * 30000 + "]" * 30000, '{"moves":' + "[" * 30000 + "]" * 30000 + "}", '{"moves": null}', '{"moves": ["\\ud800\\u0000"]}',
                     '{"start": "rnbqkbnr/pppppppp/8/8/8/8/PPPPPPPP/RNBQKBNR w KQkq - 0 1 <b>"}']:
            wrong(u, "/api/state", body)
        for body in ['{"ms": 0}', '{"ms": 10001}', '{"ms": "1000"}', '{"ms": 1.5}', '{"level": 0}', '{"level": 11}', '{"level": null}', '{"book": 1}']: wrong(u, "/api/think", body)
        print(http.get(u + "/api/state").status, http.get(u + "/engine.cyp").status, http.get(u + "/../server.cyp").status, http.post(u + "/", data="x").status)
        for method, path in [("GET", "/api/state"), ("DELETE", "/api/think"), ("OPTIONS", "/api/state"), ("POST", "/"), ("POST", "/api/nothing"), ("GET", "/api"), ("GET", "/%2e%2e/server.cyp")]: refused(u, method, path)
        print(http.head(u + "/").status, http.post(u + "/api/state", json="{}", headers={"Sec-Fetch-Site": "cross-site"}).status, http.post(u + "/api/state", json="{}", headers={"Sec-Fetch-Site": "same-origin"}).status)
        print(damage(u, 300))
        for n in range(20): leave(u, n % 2 == 0)
        clients = [spawn client(u, n % 10 + 1) for n in range(20)]
        print(all(c.join() for c in clients))
        time.sleep(0.7)                     # the searches whose clients have left are over
        think(u, '{"start": "6k1/5ppp/8/8/8/8/5PPP/R5K1 w - - 0 1", "ms": 200}')
