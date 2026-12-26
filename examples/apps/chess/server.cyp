# The web service: the page, and two questions about a game.
#
#   GET  /            index.html
#   POST /api/state   {"start": FEN or "", "moves": ["e2e4", ...]}
#                     -> {"fen", "turn", "check", "legal": [uci...], "legal_san": [san...], "san": [san of "moves"...], "result", "reason"}
#   POST /api/think   the same and "ms" (thinking time), "level" (1 to 10) and "book" (false: no moves from the opening book)
#                     -> {"move", "san", "score", "mate", "depth", "nodes", "ms", "nps", "pv": [san...]}
#
# Every request carries the whole game, so the service keeps nothing between requests and each one can run on a thread of its own.
# Wrong input is answered with status 400 and {"error": reason}; a wrong path or method, too, gets its error as JSON.
import http
import json
import os
import sys
from engine import START, Position, move_san, move_uci, outcome, parse_fen, parse_uci, search

MAX_BODY = 64 * 1024
MAX_MOVES = 2000
MAX_FEN = 120
MAX_MS = 10_000

class BadRequest(ValueError): pass

# ---------------------------------------------------------------- reading a request

def parse_body(text: str) -> json.Value:
    if len(text) > MAX_BODY: raise BadRequest(f"the request is longer than {MAX_BODY} characters")
    try: q = json.loads(text)
    except json.JSONDecodeError as e: raise BadRequest(f"the request is not valid JSON: {e.message}")
    if q.kind() != "object": raise BadRequest("the request must be a JSON object")
    return q

def get_text(q: json.Value, name: str) -> str:
    match q.get(name):
        case None: return ""
        case Str(s): return s
        case _: raise BadRequest(f"'{name}' must be a text")

def get_texts(q: json.Value, name: str) -> list[str]:
    match q.get(name):
        case None: return []
        case List(items):
            if any(x.kind() != "string" for x in items): raise BadRequest(f"'{name}' must be a list of texts")
            return [x.as_str() for x in items]
        case _: raise BadRequest(f"'{name}' must be a list of texts")

def get_int(q: json.Value, name: str, default: int, low: int, high: int) -> int:
    match q.get(name):
        case None: return default
        case Int(n) if low <= n <= high: return n
        case _: raise BadRequest(f"'{name}' must be a whole number from {low} to {high}")

def get_bool(q: json.Value, name: str, default: bool) -> bool:
    match q.get(name):
        case None: return default
        case Bool(b): return b
        case _: raise BadRequest(f"'{name}' must be true or false")

# The position after the moves of the request, and how these moves are written.
def replay(q: json.Value) -> (Position, list[str]):
    start = get_text(q, "start")
    moves = get_texts(q, "moves")
    if len(start) > MAX_FEN: raise BadRequest(f"'start' is longer than {MAX_FEN} characters")
    if len(moves) > MAX_MOVES: raise BadRequest(f"more than {MAX_MOVES} moves")
    try: pos = parse_fen(start if start else START)
    except ValueError as e: raise BadRequest(f"invalid 'start': {e.message}")
    san: list[str] = []
    for i, text in enumerate(moves):
        try: m = parse_uci(pos, text)
        except ValueError: raise BadRequest(f"move {i + 1} is not legal: {text[:10]!r}")
        san.append(move_san(pos, m))
        pos.push(m)
    return (pos, san)

# ---------------------------------------------------------------- the answers

def state(q: json.Value) -> json.Value:
    pos, played = replay(q)
    legal = pos.legal_moves()
    result, reason = outcome(pos)
    return json.of({
        "fen": pos.fen(),
        "turn": "w" if pos.white else "b",
        "check": pos.in_check(),
        "legal": [move_uci(m) for m in legal],
        "legal_san": [move_san(pos, m) for m in legal],
        "san": played,
        "result": result,
        "reason": reason,
    })

def think(q: json.Value) -> json.Value:
    ms = get_int(q, "ms", 1000, 1, MAX_MS)
    level = get_int(q, "level", 10, 1, 10)
    book = get_bool(q, "book", True)
    pos, _ = replay(q)
    move = san = json.Value.Null
    if outcome(pos)[0] != "*":
        return json.of({"move": move, "san": san, "score": 0, "mate": 0, "depth": 0, "nodes": 0, "ms": 0, "nps": 0, "pv": json.Value.List([])})
    r = search(pos, ms, level=level, book=book)
    if r.move is not None: move, san = json.of(move_uci(r.move)), json.of(move_san(pos, r.move))
    line: list[str] = []
    for m in r.pv:
        line.append(move_san(pos, m))
        pos.push(m)
    return json.of({"move": move, "san": san, "score": r.score, "mate": r.mate, "depth": r.depth, "nodes": r.nodes, "ms": r.ms,
                    "nps": r.nodes * 1000 // max(1, r.ms), "pv": line})

def failure(reason: str, status: int) -> http.Response: return http.json(json.dumps({"error": reason}, ensure_ascii=False), status)

def answer(action: fn(json.Value) -> json.Value, req: http.Request) -> http.Response:
    # Other web sites that are open in the same browser have no business here.
    if req.headers.get("Sec-Fetch-Site") == "cross-site": return failure("requests from other web sites are not answered", 403)
    try: return http.json(json.dumps(action(parse_body(req.text)), ensure_ascii=False))
    except BadRequest as e: return failure(e.message, 400)
    except Exception as e:
        eprint(f"error in {req.path} for {req.text[:500]}: {type(e)}: {e}")
        return failure("internal error", 500)

def refuse(req: http.Request) -> http.Response:
    allowed = {"/": "GET, HEAD", "/api/state": "POST", "/api/think": "POST"}.get(req.path)
    if allowed is None: return failure("there is nothing at this address", 404)
    r = failure(f"this address answers only {allowed}", 405)
    r.headers["Allow"] = allowed
    return r

# ---------------------------------------------------------------- the service

def read_page() -> str:
    path = os.path.join(os.path.dirname(os.path.abspath(__file__)), "index.html")
    # A program that was built and taken elsewhere finds the page in its own folder.
    if not os.path.exists(path): path = os.path.join(os.path.dirname(sys.executable), "index.html")
    with open(path) as f: return f.read()

def make_server(port: int) -> http.Server:
    page = read_page()
    # The page contains everything it needs; the browser may not load anything else into it.
    headers = {
        "Content-Security-Policy": "default-src 'none'; script-src 'unsafe-inline'; style-src 'unsafe-inline'; img-src data:; "
        "connect-src 'self'; base-uri 'none'; form-action 'none'; frame-ancestors 'none'",
        "X-Content-Type-Options": "nosniff",
        "Cache-Control": "no-cache",
    }
    # Every search gets a processor of its own, or it could not think much in its time: more of them have to wait for a free place.
    # At least four, because nobody tells a search that its client has left, and the next one should not wait for it.
    searches = max(4, os.cpu_count() ?? 1)
    places = Channel[int](searches)
    for i in range(searches): places.send(i)

    # On a thread of its own, whose memory (about 40 MB) is free again after the search: that of a connection lives as long as the browser keeps it.
    def think_in_turn(req: http.Request) -> http.Response:
        place = places.recv()!
        try: return (spawn answer(think, req)).join()
        finally: places.send(place)

    app = http.Server(port=port, max_body=16 * MAX_BODY)
    app.get("/", lambda req: http.Response(200, page.encode(), "text/html; charset=utf-8", headers))
    app.post("/api/state", lambda req: answer(state, req))
    app.post("/api/think", think_in_turn)
    for method in ["GET", "POST", "PUT", "PATCH", "DELETE", "OPTIONS"]: app.route(method, "/{path...}", refuse)
    return app

def _run(app: http.Server): app.serve_forever()

# Runs in the background until the end of the 'with' block. Port 0 picks a free one, see `url`.
class Service:
    def __init__(self, port: int = 0):
        self.app = make_server(port)
        self.url = self.app.url
        self.task = spawn _run(self.app)
    def __enter__(self) -> Service: return self
    def __exit__(self):
        self.app.close()
        self.task.join()

def serve(port: int = 8080):
    app = make_server(port)
    print(f"Open {app.url} in a browser (stop with Ctrl+C)")
    sys.stdout.flush()              # another program may be waiting for this line
    app.serve_forever()
