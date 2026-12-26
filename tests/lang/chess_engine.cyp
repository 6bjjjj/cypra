# The rules and the search of a chess engine. chess/engine.cyp is a copy of examples/apps/chess/engine.cyp; both files are valid
# Python as well and must print the same there.
from chess.engine import *

PERFT = [
    (START, 4, 197281),
    ("r3k2r/p1ppqpb1/bn2pnp1/3PN3/1p2P3/2N2Q1p/PPPBBPPP/R3K2R w KQkq - 0 1", 3, 97862),
    ("8/2p5/3p4/KP5r/1R3p1k/8/4P1P1/8 w - - 0 1", 5, 674624),
    ("r3k2r/Pppp1ppp/1b3nbN/nP6/BBP1P3/q4N2/Pp1P2PP/R2Q1RK1 w kq - 0 1", 4, 422333),
    ("rnbq1k1r/pp1Pbppp/2p5/8/2B5/8/PPP1NnPP/RNBQK2R w KQ - 1 8", 3, 62379),
]

def play(pos: Position, text: str) -> str:
    """Plays moves and returns them in algebraic notation"""
    san = ""
    for word in text.split():
        m = parse_uci(pos, word)
        san += move_san(pos, m) + " "
        pos.push(m)
    return san + pos.fen()

def names(pos: Position) -> str: return " ".join(sorted([move_san(pos, m) for m in pos.legal_moves()]))

def same(pos: Position) -> bool:
    """Is everything that push and pop keep up to date what a fresh look at the position gives?"""
    other = parse_fen(pos.fen())
    a = sorted(pos.legal_moves())
    return (pos.key, pos.pawn_key, pos.score) == (other.key, other.pawn_key, other.score) and a == sorted(other.legal_moves())

def walk(pos: Position, depth: int) -> int:
    """Number of positions in the tree where something is wrong"""
    bad = 0 if same(pos) else 1
    if depth > 0:
        before = pos.fen()
        for m in pos.legal_moves():
            pos.push(m)
            bad += walk(pos, depth - 1)
            pos.pop()
            if pos.fen() != before: bad += 1
    return bad

def turned(fen: str) -> str:
    """The same position with the colours exchanged"""
    parts = fen.split()
    rows = [row.swapcase() for row in parts[0].split("/")]
    rows.reverse()
    return f"{'/'.join(rows)} {'b' if parts[1] == 'w' else 'w'} - - 0 1"

def refused(fen: str) -> str:
    try: parse_fen(fen)
    except ValueError as e: return str(e)
    return "accepted"

def main() -> None:
    for fen, depth, want in PERFT:
        pos = parse_fen(fen)
        print(depth, perft(pos, depth) == want, walk(pos, 2), pos.fen() == fen)

    pos = parse_fen(START)
    print(play(pos, "e2e4 c7c5 g1f3 d7d6 f1b5 b8d7 e1g1 g8f6 f1e1 a7a6 b5d7 c8d7 e4e5 d6e5 f3e5 e7e6 e5d7 d8d7"))
    # en passant is legal, impossible because of a pin on the rank, and forgotten after one move
    print(names(parse_fen("8/8/8/8/k2Pp2Q/8/8/3K4 b - d3 0 1")), "|", parse_fen("8/8/8/8/k2Pp2Q/8/8/3K4 b - d3 0 1").fen())
    pos = parse_fen("4k3/8/8/8/4p3/8/3P4/4K3 w - - 0 1")
    print(play(pos, "d2d4"), "|", play(pos, "e4d3"))
    pos.pop()
    print(play(pos, "e8e7 e1e2"))
    # castling: through check, and with a rook that has moved
    print(names(parse_fen("r3k2r/8/8/8/8/5r2/8/R3K2R w KQkq - 0 1")))
    print(play(parse_fen("r3k2r/8/8/8/8/8/8/R3K2R w KQkq - 0 1"), "h1h8 e8d7"))
    print(play(parse_fen("r3k2r/8/8/8/8/8/8/R3K2R w KQkq - 0 1"), "e1c1 e8g8"))
    # three knights that can go to the same square, promotion, mate
    print(names(parse_fen("7k/8/8/1N6/8/1N3N2/8/K7 w - - 0 1")))
    print(names(parse_fen("3r3k/4P3/8/8/8/8/8/K7 w - - 0 1")))
    print(move_san(parse_fen("6k1/5ppp/8/8/8/8/8/K2R4 w - - 0 1"), parse_uci(parse_fen("6k1/5ppp/8/8/8/8/8/K2R4 w - - 0 1"), "d1d8")))

    for fen in ["rnb1kbnr/pppp1ppp/8/4p3/6Pq/5P2/PPPPP2P/RNBQKBNR w KQkq - 1 3", "7k/5Q2/6K1/8/8/8/8/8 b - - 0 1",
                "8/8/4k3/8/8/3NK3/8/8 w - - 0 1", "8/8/4k3/3b4/8/3BK3/8/8 w - - 0 1", "8/8/4k3/4b3/8/3BK3/8/8 w - - 0 1",
                "8/8/4k3/8/8/3RK3/8/8 w - - 100 80", "8/8/4k3/8/8/3RK3/8/8 w - - 99 80"]: print(outcome(parse_fen(fen)))
    pos = parse_fen(START)
    for _ in range(2):
        print(outcome(pos))
        play(pos, "g1f3 g8f6 f3g1 f6g8")
    print(outcome(pos))

    for fen in ["", "8/8/8/8/8/8/8/8 w - - 0 1", "rnbqkbnr/pppppppp/8/8/8/8/PPPPPPPP/RNBQKBN w KQkq - 0 1", "k7/8/8/8/8/8/8/K6P w - - 0 1",
                "4k3/8/8/8/8/8/4R3/4K3 w - - 0 1", "4k3/8/8/8/8/8/8/4K3 w K - 0 1", "4k3/8/8/8/8/8/8/4K3 w - e6 0 1", "4k3/8/8/8/8/8/8/4K3 x - - 0 1",
                "4k3/9/8/8/8/8/8/4K3 w - - 0 1", "4k3/7x/8/8/8/8/8/4K3 w - - 0 1", "4k3/8/8/8/8/8/8/4K3 w - - a 1"]: print(refused(fen))
    try: parse_uci(parse_fen(START), "e2e5")
    except ValueError as e: print(e)

    # the search: deterministic without a clock
    for fen, depth in [("r1bq1rk1/pp2bppp/2n1pn2/2pp4/2PP4/2N1PN2/PP2BPPP/R1BQ1RK1 w - - 0 8", 5), ("6k1/5ppp/8/8/8/8/r4PPP/1R4K1 w - - 0 1", 4),
                       ("kbK5/pp6/1P6/8/8/8/8/R7 w - - 0 1", 5), ("8/8/8/8/8/6k1/4q3/7K b - - 0 1", 3), ("4k3/8/8/3q4/4P3/8/8/4K3 w - - 0 1", 4)]:
        pos = parse_fen(fen)
        r = search(pos, 0, depth)
        assert r.move is not None
        print(move_san(pos, r.move), r.score, r.mate, r.depth, r.nodes, " ".join([move_uci(m) for m in r.pv]), pos.fen() == fen)
    # the shortest mate, with its whole line, also where the search alone would be content with a longer one
    for fen, depth in [("2Bk4/8/7R/8/2R2R2/2nN4/8/5K2 w - - 0 60", 6), ("3k4/8/7P/8/8/KnQ2R1P/5P2/5Q2 w - - 0 60", 4), ("8/8/3Q4/7P/kB6/4P3/2K5/8 w - - 0 60", 8),
                       ("8/8/8/8/8/1k6/7r/K7 w - - 0 1", 3), ("8/8/8/8/8/3k4/7r/1K6 w - - 0 1", 9)]:
        pos = parse_fen(fen)
        r = search(pos, 0, depth)
        for m in r.pv: pos.push(m)
        print(r.score, r.mate, len(r.pv), outcome(pos))
    # near the end of the fifty moves: mate in time, too late, and a pawn move that begins a new count
    for fen in ["7k/8/6K1/8/8/8/8/R7 w - - 99 80", "7k/8/5K2/8/8/8/8/R7 w - - 97 80", "7k/8/5K2/8/8/8/8/R7 w - - 98 80", "7k/8/8/6K1/8/8/P7/R7 w - - 99 80"]:
        r = search(parse_fen(fen), 0, 6)
        print(r.score, r.mate, " ".join([move_uci(m) for m in r.pv[:1]]))
    # perpetual check; a position that was there once is no draw yet, the third time it is
    print(search(parse_fen("6k1/6p1/8/4Q3/8/8/q5PK/r7 w - - 0 1"), 0, 8).score)
    pos = parse_fen("7k/8/5K2/8/8/8/8/R7 w - - 0 1")
    for times in range(2):
        r = search(pos, 0, 4)
        print(r.mate, [pos.repeated(ply) for ply in [0, 1, 4]])
        play(pos, "a1b1 h8g8 b1a1 g8h8")
    print(outcome(pos))
    # the evaluation does not know the colours, and knows which endings are drawn
    for fen in ["r1bq1rk1/pp2bppp/2n1pn2/2pp4/2PP4/2N1PN2/PP2BPPP/R1BQ1RK1 w - - 0 8", "4k3/p6p/8/8/7P/8/1PP5/4K3 w - - 0 1", "2kr4/7P/p4P2/P1p5/8/6p1/1P6/4KR2 b - - 0 1",
                "k7/8/P7/8/8/8/8/K4B2 w - - 0 1", "k7/8/P7/8/8/8/7B/K7 w - - 0 1", "8/8/3k4/8/8/2NNK3/8/8 w - - 0 1"]:
        value = evaluate(parse_fen(fen), Memory(4))
        print(value == evaluate(parse_fen(turned(fen)), Memory(4)), abs(value) < 30)
    asked = [0]
    def enough() -> bool:
        asked[0] += 1
        return asked[0] == 50
    r = search(parse_fen(START), 0, 20, 10, False, enough)
    print(r.nodes, asked[0], r.move is not None)
    for level in range(1, 10, 2):
        r = search(parse_fen(START), 0, 4, level)
        print(level, r.depth, r.nodes, " ".join([move_uci(m) for m in r.pv]))
    r = search(parse_fen("7k/5Q2/6K1/8/8/8/8/8 b - - 0 1"), 0, 3)
    print(r.move is None, r.score, r.mate, r.pv)
    r = search(parse_fen(START), 60)
    print(r.move is not None, r.depth, r.ms < 1000)
    r = search(parse_fen("r1bq1rk1/pp2bppp/2n1pn2/2pp4/2PP4/2N1PN2/PP2BPPP/R1BQ1RK1 w - - 0 18"), 60)
    print(r.move is not None, r.depth > 0, r.ms < 1000, len(r.pv) > 0)

if __name__ == "__main__": main()
