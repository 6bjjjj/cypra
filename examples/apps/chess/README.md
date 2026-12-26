# Chess: an engine, a web page to play against it, and a match against Python

A complete chess program written from scratch. `engine.cyp` is the interesting file: about 1500 lines with all rules, the notation, an evaluation
and a modern search. **The same file, unchanged, is also a Python 3.12 program** (`cp engine.cyp engine.py`). Both languages
compute exactly the same moves, scores and node counts, which makes the difference in speed easy to measure.

```
cypra run main.cyp serve                    the page, on http://127.0.0.1:8080 (another port: serve 9000)
cypra run main.cyp uci                      the engine for chess programs such as Cute Chess, Arena or Banksia
cypra run main.cyp perft 5                  counts all games of 5 moves: a test of the rules, and of the speed
cypra run main.cyp bench                    searches eight positions and prints nodes per second
cypra run main.cyp selfplay 200             a game of the engine against itself, 200 ms per move
cypra run main.cyp selfplay 200 3 8         level 3 against level 8
cypra build main.cyp -o chess               a standalone program with the same commands
```

| File | Content |
|---|---|
| `engine.cyp` | rules, notation, evaluation, search, opening book. No input or output |
| `main.cyp` | the command line and UCI, the protocol of chess programs |
| `server.cyp`, `index.html` | the web service and the page |
| `arena.cyp`, `arena.html` | the engine compiled by Cypra against the same engine in Python, to watch in the browser |

## Cypra and Python, the same file

Measured on a laptop (Ryzen AI 9 HX 370) with other programs running, one thread, CPython 3.12.10. Five positions, two seconds each, best runs:

| | Cypra | CPython | |
|---|---|---|---|
| nodes per second in the search | 1,350,000 to 1,450,000 | 25,000 to 30,000 | about 50 times |
| depth reached in 2 s | 20, 19, 21, 24, 31 | 11, 8, 11, 11, 16 | |
| `perft` 5 from the initial position, 4,865,609 games | 0.06 s | 4.5 s | about 80 times |

`--native` made no clear difference (1,260,000 to 1,560,000 nodes per second): the time goes into branches and small table lookups, not into arithmetic on vectors.

A match with 100 ms per move, 8 openings with both colours, the same file on both sides and no opening book, played twice: **Cypra 32, Python 0**, all by
checkmate. In the same 0.1 seconds the compiled program looks at 110,000 to 135,000 positions (depth 14 to 15) and the interpreted one at 3,000 to 3,800
(depth 6), when nothing else needs the processor.

## How it works

**The board** is a list of 256 numbers, 16 x 16 with the real board in the middle and a wall around it. Moves are made and taken back in place, no
object is created for a move: a move is one `int`, and so is a pair of weights for middlegame and endgame. Castling, en passant (also when the
capture would open the rank of the king), promotions, repetition, fifty moves and insufficient material are all there. `perft` agrees with the published numbers
for the initial position (depth 6) and four test positions full of special cases (depth 5 or 6), 442 million positions in about five seconds.

**The search** looks deeper and deeper until the time is over: principal variation search with a table of known positions, quiescence with static exchange
evaluation, null move, late move reductions and pruning, killers, history and check extensions. These shortcuts can overlook a short mate, so
from time to time, and whenever a mate is found, the engine also tries all moves without them, one move more each time. "Mate in 3" is therefore
nearly always the shortest mate, and it comes with the whole line.

**The evaluation** counts material, squares, mobility, attacks, pawn structure, passed pawns and the safety of the kings, separately for middlegame and
endgame. Its weights were fitted to 418,000 positions from games that the engine played against itself, so they are its own.

**The levels** 1 to 9 look less deep, misjudge positions a little and overlook the answer to some moves, as people do, and the first ones know
only the beginning of the openings. Level 10 is the full strength.

**In Cypra** the file needs hardly any annotations inside the functions, all indexes and additions are checked, and a search allocates hardly any memory.
A `Position` brings its own tables, because threads do not share memory: the web service runs every request on a thread of its own.

## The interface

```python
import engine
pos = engine.parse_fen(engine.START)               # ValueError with a reason if the position is impossible
pos.push(engine.parse_uci(pos, "e2e4"))
r = engine.search(pos, 1000)                       # milliseconds; search(pos, 0, 8) looks 8 moves deep and is deterministic
if r.move is not None:
    print(engine.move_san(pos, r.move), r.score, r.mate, r.depth, r.nodes, [engine.move_uci(m) for m in r.pv])
print(engine.outcome(pos), engine.perft(pos, 3), pos.fen())
```

More arguments of `search`: the level, whether the opening book may be used, and a function `stop` that is asked every 16 nodes whether to end.

Tests: `python tests/run.py chess_engine` in the folder of Cypra compares rules, notation and search with known results. It uses a copy of the
engine, `tests/lang/chess/engine.cyp`.

## What is missing

The strength has not been measured against other engines, only against earlier versions of itself. The search uses one thread. There are no
endgame tables, and the opening book is small (37 lines). With very little time a long mate that was announced can get lost again on the next move.
