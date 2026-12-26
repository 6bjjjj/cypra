# Chess: a program to play against, in the browser or in any chess program that speaks UCI.
#
#   main.cyp serve [PORT]                    the web page, on http://127.0.0.1:8080
#   main.cyp uci                             the engine for a chess program
#   main.cyp perft DEPTH [FEN]               counts positions: a test of the rules, and of the speed
#   main.cyp bench [DEPTH]                   searches some positions and counts nodes per second
#   main.cyp selfplay [MS] [LEVEL LEVEL]     a game of the engine against itself
import sys
import time
from engine import *
import server

DAY = 86_400_000                                       # in milliseconds

BENCH = [
    START,
    "r3k2r/p1ppqpb1/bn2pnp1/3PN3/1p2P3/2N2Q1p/PPPBBPPP/R3K2R w KQkq - 0 1",
    "r1bq1rk1/pp2bppp/2n1pn2/2pp4/2PP4/2N1PN2/PP2BPPP/R1BQ1RK1 w - - 0 8",
    "r2q1rk1/1bp1bppp/p1np1n2/1p2p3/4P3/1BP2N1P/PP1P1PP1/RNBQR1K1 b - - 0 10",
    "2rq1rk1/pb1n1ppN/4p3/1pb5/3P1Pn1/P1N5/1PQ1B1PP/R1B2RK1 b - - 0 16",
    "8/2p5/3p4/KP5r/1R3p1k/8/4P1P1/8 w - - 0 1",
    "8/8/1p2k3/p1p2p2/P1P2P2/1P2K3/8/8 w - - 0 1",
    "4rrk1/pp1n3p/3q2pQ/2p1pb2/2PP4/2P3N1/P2B2PP/4RRK1 b - - 7 19",
]

def main():
    args = sys.argv[1:]
    try:
        match args:
            case ["serve"]: server.serve(8080)
            case ["serve", port]: server.serve(int(port))
            case ["uci"]: uci()
            case ["perft", depth, *fen]: count(int(depth), " ".join(fen) or START)
            case ["bench"]: bench(12)
            case ["bench", depth]: bench(int(depth))
            case ["selfplay"]: selfplay(200, 10, 10)
            case ["selfplay", ms]: selfplay(int(ms), 10, 10)
            case ["selfplay", ms, white, black]: selfplay(int(ms), int(white), int(black))
            case _: sys.exit("usage: main.cyp serve [PORT] | uci | perft DEPTH [FEN] | bench [DEPTH] | selfplay [MS] [LEVEL LEVEL]")
    except (ValueError, OSError) as e: sys.exit(f"error: {e}")

# How many positions follow each first move. The answers are published for many positions.
def count(depth: int, fen: str):
    pos = parse_fen(fen)
    start = time.perf_counter()
    total = 0
    for m in pos.legal_moves():
        pos.push(m)
        n = perft(pos, depth - 1)
        pos.pop()
        total += n
        print(f"{move_uci(m)}: {n}")
    seconds = time.perf_counter() - start
    print(f"\n{total} positions after {depth} moves")
    eprint(f"{seconds:.3f} s, {total / max(seconds, 1e-9) / 1e6:.1f} million per second")

def line(pos: Position, moves: list[int]) -> str:
    """The moves in the notation of books, with numbers"""
    text: list[str] = []
    for i, m in enumerate(moves):
        if pos.white: text.append(f"{pos.number}.")
        elif i == 0: text.append(f"{pos.number}...")
        text.append(move_san(pos, m))
        pos.push(m)
    for _ in moves: pos.pop()
    return " ".join(text)

def points(r: SearchResult) -> str:
    return f"mate {r.mate}" if r.mate else f"{r.score / 100:+.2f}"

def bench(depth: int):
    nodes = 0
    start = time.perf_counter()
    for fen in BENCH:
        pos = parse_fen(fen)
        r = search(pos, 0, depth)
        nodes += r.nodes
        print(f"depth {r.depth} {points(r):>8} {r.nodes:>10}  {line(pos, r.pv[:6])}")
    seconds = time.perf_counter() - start
    print(f"{nodes} nodes")
    eprint(f"{seconds:.3f} s, {nodes / seconds:,.0f} nodes per second")

def selfplay(ms: int, white: int, black: int):
    pos = parse_fen(START)
    result, reason = outcome(pos)
    while result == "*":
        r = search(pos, ms, 64, white if pos.white else black)
        m = r.move!
        print(f"{line(pos, [m]):<14} {points(r):>8}  depth {r.depth}")
        pos.push(m)
        result, reason = outcome(pos)
    print(f"{result} {reason}\n{pos.fen()}")

# ------------------------------------------------------------------------------------------------------------------------ UCI
# The protocol between chess programs and engines, https://www.chessprogramming.org/UCI. The main thread reads the commands and
# another one thinks, so that 'isready' and 'stop' are heard at any time.

struct Limits:
    """What a 'go' allows; 0 where there is no limit"""
    ms: int
    depth: int
    nodes: int
    endless: bool                                      # only a 'stop' ends the search

enum Order:
    Go(number: int, fen: str, moves: list[str], limits: Limits, level: int, book: bool)
    NewGame

def uci():
    orders = Channel[Order]()
    stops = Channel[int]()
    worker = spawn think(orders, stops)
    fen = START
    moves: list[str] = []
    level = 10
    book = True
    number = 0                                         # of the last search: a late 'stop' must not end the next one
    stopped = 0                                        # and of the last one that was stopped
    while True:
        try: words = input().split()
        except EOFError: break
        match words:
            case []: pass
            case ["uci"]: say("id name Cypra Chess\nid author Cypra\noption name Skill Level type spin default 10 min 1 max 10\n"
                              "option name OwnBook type check default true\nuciok")
            case ["isready"]: say("readyok")
            case ["ucinewgame"]: orders.send(Order.NewGame)
            case ["setoption", "name", "Skill", "Level", "value", value]: level = int(value) if value.isdigit() else level
            case ["setoption", "name", "OwnBook", "value", value]: book = value == "true"
            case ["position", kind, *rest]:
                split = rest.index("moves") if "moves" in rest else len(rest)
                fen = START if kind == "startpos" else " ".join(rest[:split])
                moves = rest[split + 1:]
            case ["go", *rest]:
                try:
                    pos = parse_fen(fen)
                    for m in moves: pos.push(parse_uci(pos, m))
                    number += 1
                    orders.send(Order.Go(number, fen, moves, limits(rest, pos.white), level, book))
                except ValueError as e: say(f"info string {e}\nbestmove 0000")
            case ["stop"] | ["ponderhit"]:
                if stopped < number: stops.send(number)
                stopped = number
            case ["quit"]: break
            case _: say(f"info string unknown command {' '.join(words)}")
    if stopped < number: stops.send(number)
    orders.close()
    worker.join()

def say(text: str):
    print(text)
    sys.stdout.flush()

def limits(words: list[str], white: bool) -> Limits:
    given = {words[i]: int(words[i + 1]) for i in range(len(words) - 1) if words[i + 1].removeprefix("-").isdigit()}
    clock = "wtime" if white else "btime"
    ms = 0
    if "movetime" in given: ms = max(given["movetime"] - 10, 1)
    elif clock in given:
        left = given[clock]
        more = given.get("winc" if white else "binc", 0)
        moves = min(max(given.get("movestogo", 30), 1) + 1, 30)
        ms = max(min(left // moves + more * 3 // 4, left // 2 - 50), 10)
    depth = given.get("depth", 0)
    if "mate" in given: depth = 4 * given["mate"] + 4
    nodes = given.get("nodes", 0)
    return Limits(ms, depth, nodes, "infinite" in words or "ponder" in words or ms == 0 and depth <= 0 and nodes <= 0)

def think(orders: Channel[Order], stops: Channel[int]):
    memory = Memory(20)
    stop = spawn heard(stops)
    ended = 0                                          # all searches up to this number have been stopped
    for order in orders:
        match order:
            case NewGame: memory = Memory(20)
            case Go(number, fen, moves, limits, level, book):
                pos = parse_fen(fen)
                for m in moves: pos.push(parse_uci(pos, m))
                pos.memory = memory
                asked = 0
                def told() -> bool:
                    """Shall this search end? The engine asks every 16 nodes."""
                    nonlocal asked, ended, stop
                    asked += 1
                    if stop.done():
                        ended = stop.join()
                        stop = spawn heard(stops)
                    return ended >= number or limits.nodes > 0 and asked * 16 >= limits.nodes
                # An endless search is a row of longer and longer ones that remember what was found, to report it from time to time.
                ms = 250 if limits.endless else limits.ms or DAY
                depth = limits.depth if limits.depth > 0 else 64
                r = search(pos, ms, depth, level, book and not limits.endless, told)
                report(pos, r)
                while limits.endless and not told():
                    if r.move is None or r.mate or r.depth >= depth: time.sleep(0.005)          # there is nothing to add
                    else:
                        ms = min(ms * 2, 8000)
                        r = search(pos, ms, depth, level, False, told)
                        report(pos, r)
                say(f"bestmove {move_uci(r.move) if r.move is not None else '0000'}")

def heard(stops: Channel[int]) -> int:
    """Waits for the next 'stop' and returns the number of the search that it ends"""
    return stops.recv() ?? 0

def report(pos: Position, r: SearchResult):
    score = f"mate {r.mate}" if r.mate else f"cp {r.score}"
    say(f"info depth {r.depth} score {score} nodes {r.nodes} nps {r.nodes * 1000 // max(r.ms, 1)} time {r.ms} pv {' '.join(move_uci(m) for m in r.pv)}")
main()
