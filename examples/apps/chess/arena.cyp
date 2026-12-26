# The same engine, twice: compiled by Cypra and interpreted by Python, playing against each other.
#
#   arena.cyp [PORT]             a page to watch the match (port 8090)
#   arena.cyp match GAMES MS     the same without a browser: prints every game and the totals
#
# Both sides run the text of engine.cyp, unchanged. For Python it is copied to a folder of its own as engine.py, and every move is asked
# from a new process, whose start does not count. Both get the same time for a move and no opening book.
import http
import json
import os
import subprocess
import sys
import tempfile
from engine import START, Position, move_san, move_uci, outcome, parse_fen, parse_uci, search

HERE = os.path.dirname(os.path.abspath(__file__))
PYTHON = "python" if sys.platform == "win32" else "python3"
MAX_PLIES = 240                 # a longer game is a draw

HELPER = """
import json, sys
import engine
q = json.load(sys.stdin)
pos = engine.parse_fen(q["start"] or engine.START)
for m in q["moves"]: pos.push(engine.parse_uci(pos, m))
r = engine.search(pos, q["ms"], book=False)
print(json.dumps({"move": engine.move_uci(r.move), "score": r.score, "mate": r.mate, "depth": r.depth, "nodes": r.nodes, "ms": r.ms}))
"""

# The first moves, so that the games differ; each opening is played twice with changed colours.
OPENINGS = [
    ("Spanish", "e2e4 e7e5 g1f3 b8c6 f1b5 a7a6"),
    ("Sicilian", "e2e4 c7c5 g1f3 d7d6 d2d4 c5d4 f3d4 g8f6"),
    ("French", "e2e4 e7e6 d2d4 d7d5 b1c3 g8f6"),
    ("Caro-Kann", "e2e4 c7c6 d2d4 d7d5 b1c3 d5e4 c3e4"),
    ("Queen's Gambit", "d2d4 d7d5 c2c4 e7e6 b1c3 g8f6"),
    ("King's Indian", "d2d4 g8f6 c2c4 g7g6 b1c3 f8g7"),
    ("Italian", "e2e4 e7e5 g1f3 b8c6 f1c4 f8c5"),
    ("English", "c2c4 e7e5 b1c3 g8f6"),
]

class Thought:
    move: str
    score: int
    mate: int
    depth: int
    nodes: int
    ms: int

def replay(moves: list[str]) -> Position:
    pos = parse_fen(START)
    for m in moves: pos.push(parse_uci(pos, m))
    return pos

def ask_cypra(moves: list[str], ms: int) -> Thought:
    r = search(replay(moves), ms, book=False)
    return Thought(move_uci(r.move!), r.score, r.mate, r.depth, r.nodes, r.ms)

def ask_python(folder: str, moves: list[str], ms: int) -> Thought:
    question = json.dumps({"start": "", "moves": moves, "ms": ms})
    p = subprocess.run([PYTHON, os.path.join(folder, "duel.py")], input=question, capture_output=True, text=True)
    if p.returncode != 0: raise RuntimeError("Python failed: " + p.stderr.strip()[-300:])
    v = json.loads(p.stdout)
    return Thought(v["move"].as_str(), int(v["score"]), int(v["mate"]), int(v["depth"]), int(v["nodes"]), int(v["ms"]))

def prepare(folder: str):
    with open(os.path.join(HERE, "engine.cyp")) as f: text = f.read()
    with open(os.path.join(folder, "engine.py"), "w") as f: f.write(text)
    with open(os.path.join(folder, "duel.py"), "w") as f: f.write(HELPER)

# ---------------------------------------------------------------- the page

def part(text: str, start: str, end: str) -> str:
    a = text.index(start)
    return text[a:text.index(end, a) + len(end)]

# The pieces and colours are those of the page for playing.
def page() -> str:
    with open(os.path.join(HERE, "index.html")) as f: play = f.read()
    with open(os.path.join(HERE, "arena.html")) as f: text = f.read()
    colours = part(play, ":root {", "* { box-sizing").removesuffix("* { box-sizing")
    return text.replace("/*COLOURS*/", colours).replace("<!--PIECES-->", part(play, '<svg width="0"', "</svg>"))

def question(req: http.Request) -> (list[str], str, int):
    q = json.loads(req.text)
    return ([str(m) for m in q["moves"]], str(q["side"]), max(10, min(5000, int(q["ms"]))))

def answer(folder: str, req: http.Request) -> http.Response:
    try:
        moves, side, ms = question(req)
        pos = replay(moves)
        t = ask_cypra(moves, ms) if side == "cypra" else ask_python(folder, moves, ms)
        m = parse_uci(pos, t.move)
        san = move_san(pos, m)
        pos.push(m)
        result, reason = outcome(pos)
        if result == "*" and len(moves) + 1 >= MAX_PLIES: result, reason = "1/2-1/2", "too long"
        return http.json(json.dumps({"move": t.move, "san": san, "fen": pos.fen(), "result": result, "reason": reason, "score": t.score, "mate": t.mate, "depth": t.depth, "nodes": t.nodes, "ms": t.ms}))
    except (ValueError, KeyError, TypeError) as e: return http.json(json.dumps({"error": e.message}), 400)
    except RuntimeError as e: return http.json(json.dumps({"error": e.message}), 500)

def serve(port: int, folder: str):
    text = page()
    openings = json.dumps([json.of({"name": n, "moves": m.split()}) for n, m in OPENINGS], ensure_ascii=False)
    version = subprocess.run([PYTHON, "--version"], capture_output=True, text=True).stdout.strip()
    app = http.Server(port=port)
    app.get("/", lambda req: http.html(text))
    app.get("/api/openings", lambda req: http.json(json.dumps({"rival": "Python", "version": version, "ready": True, "openings": json.loads(openings)}, ensure_ascii=False)))
    app.post("/api/move", lambda req: answer(folder, req))
    print(f"Open {app.url} in a browser (stop with Ctrl+C)", flush=True)
    app.serve_forever()

# ---------------------------------------------------------------- without a browser

def match(games: int, ms: int, folder: str):
    points = {"cypra": 0.0, "python": 0.0}
    nodes = {"cypra": 0, "python": 0}
    spent = {"cypra": 1, "python": 1}
    depth = {"cypra": 0, "python": 0}
    count = {"cypra": 0, "python": 0}
    for g in range(games):
        moves = OPENINGS[g // 2 % len(OPENINGS)][1].split()
        white = "cypra" if g % 2 == 0 else "python"
        result, reason = "*", ""
        while result == "*":
            side = white if len(moves) % 2 == 0 else ("python" if white == "cypra" else "cypra")
            t = ask_cypra(moves, ms) if side == "cypra" else ask_python(folder, moves, ms)
            nodes[side] += t.nodes
            spent[side] += t.ms
            depth[side] += t.depth
            count[side] += 1
            moves.append(t.move)
            result, reason = outcome(replay(moves))
            if result == "*" and len(moves) >= MAX_PLIES: result, reason = "1/2-1/2", "too long"
        if result == "1/2-1/2":
            points["cypra"] += 0.5
            points["python"] += 0.5
        else: points[white if result == "1-0" else ("python" if white == "cypra" else "cypra")] += 1
        print(f"game {g + 1}: white {white:6} {result:8} {reason}, {len(moves)} plies   Cypra {points['cypra']} : {points['python']} Python", flush=True)
    for s in ["cypra", "python"]:
        print(f"{s:7} {nodes[s] * 1000 // spent[s]:>10,} positions per second, average depth {depth[s] / max(1, count[s]):.1f}")

with tempfile.TemporaryDirectory() as folder:
    prepare(folder)
    args = sys.argv[1:]
    if args and args[0] == "match": match(int(args[1]), int(args[2]), folder)
    else: serve(int(args[0]) if args else 8090, folder)
