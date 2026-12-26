# A copy of examples/apps/chess/engine.cyp, frozen for the test chess_engine.cyp
#
# A chess engine: rules, notation, evaluation and search. No input or output.
#
# The same file is a Cypra program and a Python 3.12 program: copy it to engine.py and it gives the same moves, only slower.
#
#   pos = parse_fen(START)
#   pos.push(parse_uci(pos, "e2e4"))
#   r = search(pos, 1000)                          one second
#   if r.move is not None: print(move_san(pos, r.move), r.score, r.depth)
#
# THE BOARD is a list of 256 numbers seen as 16 x 16. The 8 x 8 squares lie in the middle and everything around them holds
# OFF, so a piece that walks off the board meets a wall and needs no other test. square = 64 + 16 * rank + file, a1 = 64.
# The difference of two squares names their relative position, whatever the squares are: tables such as `step` use it.
#
# A PIECE is kind + colour. A kind has bit 4 when it slides, with bit 1 for diagonals and bit 2 for straight lines, and the
# colour is a bit of its own. `piece & them` asks for an enemy, `piece & want == want` for an enemy that slides this way.
#
# A MOVE is one number: from | to << 8 | captured piece << 16 | kind after promotion << 21 | special << 24.
#
# A SCORE of the evaluation is one number, too: middlegame * 2**16 + endgame. Such pairs are added in one step.
#
# Numbers stay below 2**63 and no function changes a variable of the module, so several threads can play their own games.
import time

START = "rnbqkbnr/pppppppp/8/8/8/8/PPPPPPPP/RNBQKBNR w KQkq - 0 1"

PAWN = 1
KNIGHT = 2
KING = 3
BISHOP = 5
ROOK = 6
QUEEN = 7
WHITE = 8
BLACK = 16
OFF = 32
LETTERS = " PNK.BRQ"           # LETTERS[kind]

DOUBLE = 1                     # special moves: a pawn goes two squares,
EN_PASSANT = 2                 # takes en passant,
CASTLE = 3                     # the king castles

MATE = 30000                   # the score of being mated is ply - MATE
MATED = 29000                  # anything beyond this is a forced mate
MAX_PLY = 100
HALF = 1 << 39                 # Position.score holds the sum of the weights below bit 40, and HALF makes that part positive

# ---------------------------------------------------------------------------------------------------------------- weights
# All weights are in hundredths of a pawn. They were fitted to 418,000 positions from games of the engine against itself, so
# that the evaluation predicts the result of the game; that is why the tables look a little uneven.
#
# Value of a piece on each square, for the files a to d (the others mirror them), from the eighth rank down to the first.
# On the left the middlegame, on the right the endgame, without the value of the piece itself.

PAWN_SQUARES = """
   0   0   0   0      0   0   0   0
   1  50  62  65     73  45  23  55
  -4   8  32  28     21  22  -2  -1
 -24  -6 -12   7     -6  -3 -25 -25
 -28 -17 -14   4    -12 -13 -24 -26
 -26  -6 -21 -15    -15 -21 -18 -20
 -32  -4 -23 -29     -7  -8  -6  -7
   0   0   0   0      0   0   0   0
"""
KNIGHT_SQUARES = """
-126 -60 -58 -22    -75  -7  -1  16
 -16 -13  31  21    -20   0  -8  26
  22  28  14  34    -15  19  32  13
  19  18  46  35    -13   7  23  30
   8   0  20  25     24  18  14  24
 -13   8  14  13    -17  -3  -4  25
  -1   2   0  12    -23  -4  10  -4
 -77  -6  12  -3    -31 -29 -43  -3
"""
BISHOP_SQUARES = """
  -6 -32 -44 -21      4  -9  10   0
 -14 -27 -21  12     -5  16  26   3
 -19  24  17  13    -13   8   3   4
   5   0   8  23     -5  -2   6  21
   5 -11   8   7      1  19   1  13
   3  16   7   0    -11  -3   3   7
  14  19  12   1    -24 -17  -8   1
  17  -1  -9 -12    -25 -15  -8   0
"""
ROOK_SQUARES = """
  48  36  29  52     -4   5  14  -3
  -7 -12  23  34     19  17   9   1
   1   5  29  13     15   7   3   9
 -15   4   5  -5      4  -4  10   5
 -14 -31 -20  -8      6  10  14   3
 -39 -24 -25 -16     -5  -8   5  -4
 -36 -25  -3  -9    -17 -13 -17 -17
  -7  -4   8   9     -9 -19 -16 -16
"""
QUEEN_SQUARES = """
 -32  17  40  25     19   2  25  14
  -8  -4 -12   0      9  25  32  17
  -6  12  13   1     16   6  33  38
  -1  -6 -10   8     10  15  24  16
  -7 -21  -9  -9    -20  30  26  17
  -8  10  -3   3    -11 -37 -13 -14
 -16   0  10  13    -13 -45 -32 -32
   1 -10   1   7    -38 -30 -38 -46
"""
KING_SQUARES = """
 -18   2   6 -22    -96 -40  -2 -34
  13  23   4   9      2  18  19  32
  27  21  21 -12     12  37  22  27
 -30 -18 -33 -14     -4  24  20  29
 -24 -33 -25 -48      3  15  20  28
 -19 -12   2 -22     -6   6  13  13
  57  38   9 -19    -31 -12   0   7
  43  48  20  16    -43 -37 -25 -26
"""
#                       -     P     N    K  -    B     R     Q
MIDDLE_VALUES = (0, 91, 323, 0, 0, 340, 463, 983)
END_VALUES = (0, 118, 295, 0, 0, 318, 544, 997)

# By the number of squares that a piece can go to: 0, 1, 2 ... In the first row the middlegame, in the second the endgame
KNIGHT_MOBILITY = """
-18 -12  -8  -5  -1   2   7  13  15
-50 -24 -10   4  13  17  17  18  19
"""
BISHOP_MOBILITY = """
-26 -19 -15  -9  -5  -5   1   0   1   4   3  11  15  23
-34 -22 -17 -14  -8   3   6   9  13  15  21  20  16  14
"""
ROOK_MOBILITY = """
-23 -16 -12  -9  -7  -4  -8  -2   4   1   4   8  11   8  18
-60 -22 -21 -11  -5  -4   9   9   8  14  20  19  23  23  21
"""
QUEEN_MOBILITY = """
-20 -14 -14 -14 -13 -11 -10  -8  -6  -4   1  -2  -4  -2   3   6   7   4   4   8   8  12   8  20  17  23  24  26
-105 -94 -85 -86 -77 -59 -47 -32 -33 -20 -25   8  20  18  17  28  32  43  49  57  53  60  63  60  79  90 103 109
"""

# Pairs (middlegame, endgame). Eight in a row are by rank, seen from the side of the pawn.
BISHOP_PAIR = (21, 56)
TEMPO = (15, 4)
#           what a piece attacks: pawn, knight, king, bishop, rook, queen
KNIGHT_ATTACKS = ((-3, 7), (0, 0), (0, 0), (21, 20), (46, 12), (33, 14))
BISHOP_ATTACKS = ((-1, 8), (8, 22), (0, 0), (0, 0), (31, 29), (41, 11))
ROOK_ATTACKS = ((-4, 11), (0, 12), (0, 0), (6, 8), (0, 0), (49, 8))
QUEEN_ATTACKS = ((0, 6), (1, -8), (0, 0), (-3, 12), (-7, 23), (0, 0))
THREATENED = (-42, -39)                                # a piece that a pawn attacks
GUARDED = (7, 14)                                      # a knight or bishop that a pawn protects
ROOK_OPEN_FILE = (32, 0)
ROOK_HALF_OPEN_FILE = (18, 5)
ISOLATED = (-8, -7)
DOUBLED = (-2, -24)
BACKWARD = (-3, -7)
CONNECTED = ((0, 0), (3, -7), (5, 6), (8, 8), (15, 19), (51, 34), (110, 108), (0, 0))  # a pawn next to a pawn or protected by one
PASSED = ((0, 0), (3, -1), (2, 0), (24, 26), (25, 58), (31, 87), (88, 104), (0, 0))
PASSED_FREE = ((0, 0), (-9, 16), (-13, 14), (-18, 18), (6, 25), (19, 48), (69, 74), (0, 0))  # nothing stands in front of it
KING_NEAR_PASSED = (0, 0, 2, 5, 9, 12, 12, 0)          # endgame, for each step that our king is closer than theirs
SHELTER = (-32, 1, -5, -13, -20, -10, -18, -26)        # middlegame: rank of the pawn in front of the king, 0: there is none
STORM = (-16, 0, 6, -8, -15, -18, -17, 0)              # rank of the enemy pawn on that file
ATTACK = (0, 0, 8, 0, 0, 7, 10, 11)                    # danger for each square next to the king that a piece looks at

# ------------------------------------------------------------------------------------------------------------- the tables

def pair(p: tuple[int, int]) -> int: return p[0] * 65536 + p[1]
def middlegame(score: int) -> int: return (score + 32768) >> 16
def endgame(score: int) -> int: return ((score + 32768) & 65535) - 32768

def distance(a: int, b: int) -> int:
    """King moves from one square to another"""
    return max(abs((a >> 4) - (b >> 4)), abs((a & 15) - (b & 15)))

class Tables:
    """Numbers that never change. Every position has them, because threads do not share memory."""
    def __init__(self) -> None:
        self.straight: list[int] = [1, -1, 16, -16]
        self.diagonal: list[int] = [17, 15, -15, -17]
        self.around: list[int] = self.straight + self.diagonal
        self.knight: list[int] = [33, 31, 18, 14, -14, -18, -31, -33]
        self.ways: list[list[int]] = [[], [], self.knight, self.around, [], self.diagonal, self.straight, self.around]     # by kind

        # The squares of the board; what a move from or to a square leaves of the castling rights (1 K, 2 Q, 4 k, 8 q)
        self.squares: list[int] = [64 + 16 * rank + file for rank in range(8) for file in range(8)]
        self.rights: list[int] = [15] * 256
        for corner, lost in [(64, 2), (71, 1), (176, 8), (183, 4), (68, 3), (180, 12)]: self.rights[corner] = 15 - lost

        # step[b - a + 128]: the direction that leads from a to b, when both are on one line or diagonal, else 0
        self.step: list[int] = [0] * 257
        for d in self.around:
            for n in range(1, 8): self.step[128 + n * d] = d
        # sight[b - a + 128]: what sees b from a on an empty board. 6 what goes straight, 5 what goes diagonally, KNIGHT, or 0
        self.sight: list[int] = [0] * 257
        for n in range(1, 8):
            for d in self.straight: self.sight[128 + n * d] = 6
            for d in self.diagonal: self.sight[128 + n * d] = 5
        for d in self.knight: self.sight[128 + d] = KNIGHT

        # Random numbers that identify a position: two 31-bit numbers of a multiplicative generator make one key.
        seed = 20260917
        self.keys: list[int] = [0] * (32 * 256)        # keys[piece << 8 | square]
        self.extra_keys: list[int] = [0] * 512         # by castling rights, 16 + square of en passant, 511: Black to move
        for i in range(len(self.keys) + len(self.extra_keys)):
            seed = seed * 48271 % 2147483647
            high = seed
            seed = seed * 48271 % 2147483647
            if i < 512: self.extra_keys[i] = high << 31 | seed
            else: self.keys[i - 512] = high << 31 | seed

        # Value of a piece on a square, from White's side, and in the bits from 40 up what is left of the middlegame
        self.values: list[int] = [0, MIDDLE_VALUES[1], MIDDLE_VALUES[2], 10000, 0, MIDDLE_VALUES[5], MIDDLE_VALUES[6], MIDDLE_VALUES[7]]
        self.phases: list[int] = [0, 0, 1, 0, 0, 1, 2, 4]
        self.worth: list[int] = [0] * (32 * 256)       # worth[piece << 8 | square]

        # zone[square - enemy king + 128]: 1 counts a square, 256 one next to the king
        self.zone: list[int] = [1] * 257
        for d in self.around: self.zone[128 + d] += 256
        self.zone[128] += 256

        self.mobility: list[int] = [0] * 256           # mobility[kind << 5 | squares]
        for kind, text in [(KNIGHT, KNIGHT_MOBILITY), (BISHOP, BISHOP_MOBILITY), (ROOK, ROOK_MOBILITY), (QUEEN, QUEEN_MOBILITY)]:
            numbers = [int(word) for word in text.split()]
            most = len(numbers) // 2
            for n in range(most): self.mobility[kind << 5 | n] = pair((numbers[n], numbers[most + n]))
        self.attacks: list[int] = [0] * 64             # attacks[kind << 3 | kind of the attacked piece]
        for i, victim in enumerate([PAWN, KNIGHT, KING, BISHOP, ROOK, QUEEN]):
            self.attacks[KNIGHT << 3 | victim] = [pair(p) for p in KNIGHT_ATTACKS][i]
            self.attacks[BISHOP << 3 | victim] = [pair(p) for p in BISHOP_ATTACKS][i]
            self.attacks[ROOK << 3 | victim] = [pair(p) for p in ROOK_ATTACKS][i]
            self.attacks[QUEEN << 3 | victim] = [pair(p) for p in QUEEN_ATTACKS][i]
        self.connected: list[int] = [pair(p) for p in CONNECTED]
        self.passed: list[int] = [pair(p) for p in PASSED]
        self.passed_free: list[int] = [pair(p) for p in PASSED_FREE]
        self.king_near_passed: list[int] = [n for n in KING_NEAR_PASSED]
        self.shelter: list[int] = [n * 65536 for n in SHELTER]
        self.storm: list[int] = [n * 65536 for n in STORM]
        self.attack: list[int] = [n for n in ATTACK]

        # At the end: from here on the compiler knows that all fields are set.
        self.put(PAWN, MIDDLE_VALUES[1], END_VALUES[1], PAWN_SQUARES)
        self.put(KNIGHT, MIDDLE_VALUES[2], END_VALUES[2], KNIGHT_SQUARES)
        self.put(BISHOP, MIDDLE_VALUES[5], END_VALUES[5], BISHOP_SQUARES)
        self.put(ROOK, MIDDLE_VALUES[6], END_VALUES[6], ROOK_SQUARES)
        self.put(QUEEN, MIDDLE_VALUES[7], END_VALUES[7], QUEEN_SQUARES)
        self.put(KING, 0, 0, KING_SQUARES)

    def put(self, kind: int, middle: int, end: int, text: str) -> None:
        numbers = [int(word) for word in text.split()]
        for square in self.squares:
            rank = (square >> 4) - 4
            file = min(square & 15, 7 - (square & 15))
            row = 8 * (7 - rank)
            value = pair((middle + numbers[row + file], end + numbers[row + 4 + file]))
            phase = self.phases[kind] << 40
            self.worth[(WHITE | kind) << 8 | square] = phase + value
            self.worth[(BLACK | kind) << 8 | square ^ 0xF0] = phase - value

# ------------------------------------------------------------------------------------------------------------ the position

class Position:
    """The board and the moves that led to it. push and pop change it in place."""
    def __init__(self) -> None:
        self.tables = Tables()
        self.board: list[int] = [OFF] * 256
        for square in self.tables.squares: self.board[square] = 0
        # The squares of the men of a colour are men[2 * colour], the king, to men[2 * colour + count[colour] - 1].
        # place[square] is the index of a man in this list.
        self.men: list[int] = [0] * 48
        self.count: list[int] = [0] * 32
        self.place: list[int] = [0] * 256
        self.pinned: list[int] = [0] * 256             # only used by moves(), zero between the calls
        self.lifted: list[int] = []                    # only used by pays()
        self.us = WHITE                                # side to move
        self.castling = 0
        self.ep = 0                                    # the square behind a pawn that can be taken en passant, or 0
        self.quiet = 0                                 # moves of both sides since a capture or a pawn move
        self.number = 1
        self.key = 0                                   # identifies the position (board, side, castling, en passant)
        self.pawn_key = 0                              # the same for pawns and kings only
        self.score = 0                                 # sum of Tables.worth
        self.past: list[int] = []                      # what a move destroys, five numbers for every move
        self.past_keys: list[int] = []
        self.memory: Memory | None = None              # what the search remembers from move to move

    @property
    def white(self) -> bool: return self.us == WHITE

    def put(self, square: int, piece: int) -> None:
        colour = piece & 24
        index = 2 * colour + self.count[colour]
        if piece & 7 == KING:                          # the king comes first
            first = self.men[2 * colour]
            if self.count[colour] > 0:
                self.men[index] = first
                self.place[first] = index
            index = 2 * colour
        self.men[index] = square
        self.place[square] = index
        self.count[colour] += 1
        self.board[square] = piece
        self.key ^= self.tables.keys[piece << 8 | square]
        if piece & 7 == PAWN or piece & 7 == KING: self.pawn_key ^= self.tables.keys[piece << 8 | square]
        self.score += self.tables.worth[piece << 8 | square]

    def fen(self) -> str:
        rows: list[str] = []
        for rank in range(7, -1, -1):
            row = ""
            empty = 0
            for file in range(8):
                piece = self.board[64 + 16 * rank + file]
                if piece == 0: empty += 1
                else:
                    if empty > 0: row += str(empty)
                    empty = 0
                    letter = LETTERS[piece & 7]
                    row += letter if piece & WHITE else letter.lower()
            rows.append(row + str(empty) if empty > 0 else row)
        rights = ""
        for i in range(4):
            if self.castling >> i & 1: rights += "KQkq"[i]
        side = "w" if self.us == WHITE else "b"
        return f"{'/'.join(rows)} {side} {rights or '-'} {square_name(self.ep) if self.ep else '-'} {self.quiet} {self.number}"

    # ---------------------------------------------------------------- attacks

    def attacked(self, square: int, them: int) -> bool:
        """Does a piece of this colour look at the square?"""
        tables = self.tables
        board = self.board
        want = them | 6
        for d in tables.straight:
            s = square + d
            while board[s] == 0: s += d
            if board[s] & want == want: return True
        want = them | 5
        for d in tables.diagonal:
            s = square + d
            while board[s] == 0: s += d
            if board[s] & want == want: return True
        want = them | KNIGHT
        for d in tables.knight:
            if board[square + d] == want: return True
        back = -16 if them == WHITE else 16
        if board[square + back - 1] == them | PAWN or board[square + back + 1] == them | PAWN: return True
        return distance(square, self.men[2 * them]) == 1

    def in_check(self) -> bool:
        return self.attacked(self.men[2 * self.us], self.us ^ 24)

    def in_check_after(self, m: int) -> bool:
        """The same after the move m, when only this move can have caused it"""
        if m >> 24 >= EN_PASSANT: return self.in_check()
        tables = self.tables
        board = self.board
        them = self.us ^ 24
        king = self.men[2 * self.us]
        b = m >> 8 & 255
        sight = tables.sight[b - king + 128]
        if sight == KNIGHT:
            if board[b] == them | KNIGHT: return True
        elif sight:
            if board[b] == them | PAWN:
                if b - king == (15 if them == BLACK else -15) or b - king == (17 if them == BLACK else -17): return True
            elif board[b] & (them | sight) == them | sight:
                d = tables.step[b - king + 128]
                s = king + d
                while board[s] == 0: s += d
                if s == b: return True
        a = m & 255                                    # does a piece behind the one that moved see the king now?
        sight = tables.sight[a - king + 128]
        if sight > KNIGHT:
            d = tables.step[a - king + 128]
            s = king + d
            while board[s] == 0: s += d
            return board[s] & (them | sight) == them | sight
        return False

    def least(self, square: int, colour: int) -> int:
        """Where is the least valuable piece of this colour that can take on the square? 0 when there is none."""
        tables = self.tables
        board = self.board
        back = -16 if colour == WHITE else 16
        if board[square + back - 1] == colour | PAWN: return square + back - 1
        if board[square + back + 1] == colour | PAWN: return square + back + 1
        for d in tables.knight:
            if board[square + d] == colour | KNIGHT: return square + d
        queen = 0
        for d in tables.diagonal:
            s = square + d
            while board[s] == 0: s += d
            if board[s] == colour | BISHOP: return s
            if board[s] == colour | QUEEN: queen = s
        for d in tables.straight:
            s = square + d
            while board[s] == 0: s += d
            if board[s] == colour | ROOK: return s
            if board[s] == colour | QUEEN: queen = s
        if queen: return queen
        king = self.men[2 * colour]
        return king if distance(square, king) == 1 else 0

    def pays(self, m: int) -> bool:
        """Does a capture lose no material when both sides go on taking on that square, the cheapest piece first?"""
        board = self.board
        values = self.tables.values
        a = m & 255
        b = m >> 8 & 255
        gain = values[board[a] & 7] - values[m >> 16 & 7]
        if gain <= 0 or m >> 21 > 0: return True
        side = self.us
        pays = True
        lifted = self.lifted
        while True:
            lifted.append(board[a] << 8 | a)           # what stood behind this piece can take now
            board[a] = 0
            side ^= 24
            a = self.least(b, side)
            if a == 0: break
            pays = not pays
            gain = values[board[a] & 7] - gain
            if gain < (1 if pays else 0): break
        for x in lifted: board[x & 255] = x >> 8
        lifted.clear()
        return pays

    # ---------------------------------------------------------------- moves

    def moves(self, out: list[int], noisy: bool) -> None:
        """Puts the legal moves into `out`; with `noisy` only captures and promotions to a queen."""
        out.clear()
        tables = self.tables
        board = self.board
        men = self.men
        pinned = self.pinned
        us = self.us
        them = us ^ 24
        king = men[2 * us]

        # From the king outwards: which enemy pieces give check, which of our pieces are pinned to a line?
        checks = 0
        checker = 0
        pins = 0
        for d in tables.around:
            want = them | tables.sight[d + 128]
            s = king + d
            while board[s] == 0: s += d
            if board[s] & us:
                shield = s
                s += d
                while board[s] == 0: s += d
                if board[s] & want == want:
                    pinned[shield] = d
                    pins += 1
            elif board[s] & want == want:
                checks += 1
                checker = s
        for d in tables.knight:
            if board[king + d] == them | KNIGHT:
                checks += 1
                checker = king + d
        up = 16 if us == WHITE else -16
        for d in range(up - 1, up + 2, 2):
            if board[king + d] == them | PAWN:
                checks += 1
                checker = king + d

        if checks < 2:
            wall = us | OFF
            last = 176 if us == WHITE else 64          # first square of the rank where pawns promote
            home = 80 if us == WHITE else 160          # and of the rank where they start
            first = 2 * us
            for i in range(first + 1, first + self.count[us]):
                a = men[i]
                kind = board[a] & 7
                pin = pinned[a]
                if kind == PAWN:
                    b = a + up
                    if board[b] == 0 and (pin == 0 or pin == up or pin == -up):
                        if b & 240 == last:
                            out.append(QUEEN << 21 | b << 8 | a)
                            if not noisy:
                                for kind in range(BISHOP, QUEEN): out.append(kind << 21 | b << 8 | a)
                                out.append(KNIGHT << 21 | b << 8 | a)
                        elif not noisy:
                            out.append(b << 8 | a)
                            if a & 240 == home and board[b + up] == 0: out.append(DOUBLE << 24 | b + up << 8 | a)
                    for d in range(up - 1, up + 2, 2):
                        b = a + d
                        if board[b] & them and (pin == 0 or pin == d or pin == -d):
                            if b & 240 == last:
                                out.append(QUEEN << 21 | board[b] << 16 | b << 8 | a)
                                if not noisy:
                                    for kind in range(BISHOP, QUEEN): out.append(kind << 21 | board[b] << 16 | b << 8 | a)
                                    out.append(KNIGHT << 21 | board[b] << 16 | b << 8 | a)
                            else: out.append(board[b] << 16 | b << 8 | a)
                        elif b == self.ep and b > 0 and self.ep_legal(a):
                            out.append(EN_PASSANT << 24 | (them | PAWN) << 16 | b << 8 | a)
                elif kind == KNIGHT:
                    if pin == 0:
                        for d in tables.knight:
                            target = board[a + d]
                            if target & them: out.append(target << 16 | a + d << 8 | a)
                            elif target == 0 and not noisy: out.append(a + d << 8 | a)
                else:
                    for d in tables.ways[kind]:
                        if pin != 0 and pin != d and pin != -d: continue
                        b = a + d
                        while board[b] == 0:
                            if not noisy: out.append(b << 8 | a)
                            b += d
                        if board[b] & wall == 0: out.append(board[b] << 16 | b << 8 | a)

        if pins > 0:
            for d in tables.around:
                s = king + d
                while board[s] == 0: s += d
                pinned[s] = 0

        if checks == 1:
            # A capture of the piece that gives check, or a move between it and the king
            line = tables.step[checker - king + 128]
            far = abs(checker - king)
            kept = 0
            for m in out:
                b = m >> 8 & 255
                if b == checker or m >> 24 == EN_PASSANT or line != 0 and tables.step[b - king + 128] == line and abs(b - king) < far:
                    out[kept] = m
                    kept += 1
            del out[kept:]

        board[king] = 0                                # the king does not hide the squares behind it
        for d in tables.around:
            b = king + d
            target = board[b]
            if (target & them or target == 0 and not noisy) and not self.attacked(b, them): out.append(target << 16 | b << 8 | king)
        board[king] = us | KING
        if checks == 0 and not noisy and self.castling & (3 if us == WHITE else 12):
            right = self.castling if us == WHITE else self.castling >> 2
            if right & 1 and board[king + 1] == 0 and board[king + 2] == 0:
                if not self.attacked(king + 1, them) and not self.attacked(king + 2, them): out.append(CASTLE << 24 | king + 2 << 8 | king)
            if right & 2 and board[king - 1] == 0 and board[king - 2] == 0 and board[king - 3] == 0:
                if not self.attacked(king - 1, them) and not self.attacked(king - 2, them): out.append(CASTLE << 24 | king - 2 << 8 | king)

    def ep_legal(self, a: int) -> bool:
        """Can the pawn on square a take en passant? Two pawns leave their rank at once, so it is tried out."""
        board = self.board
        us = self.us
        victim = self.ep + (-16 if us == WHITE else 16)
        pawn = board[victim]
        board[a] = 0
        board[victim] = 0
        board[self.ep] = us | PAWN
        safe = not self.attacked(self.men[2 * us], us ^ 24)
        board[a] = us | PAWN
        board[victim] = pawn
        board[self.ep] = 0
        return safe

    def legal_moves(self) -> list[int]:
        out: list[int] = []
        self.moves(out, False)
        return out

    def push(self, m: int) -> None:
        """Plays a legal move"""
        tables = self.tables
        keys = tables.keys
        worth = tables.worth
        board = self.board
        men = self.men
        place = self.place
        us = self.us
        them = us ^ 24
        a = m & 255
        b = m >> 8 & 255
        taken = m >> 16 & 31
        special = m >> 24
        piece = board[a]
        past = self.past
        past.append(m)
        past.append(self.quiet << 12 | self.castling << 8 | self.ep)
        past.append(self.pawn_key)
        past.append(self.score)
        self.past_keys.append(self.key)
        key = self.key ^ tables.extra_keys[511] ^ tables.extra_keys[self.castling]
        if self.ep: key ^= tables.extra_keys[16 + self.ep]
        self.quiet += 1

        if taken:
            c = b if special != EN_PASSANT else b - 16 if us == WHITE else b + 16
            # The last man of the list takes the free place, and leaves the number of this place for pop.
            last = 2 * them + self.count[them] - 1
            i = place[c]
            moved = men[last]
            men[i] = moved
            place[moved] = i
            men[last] = i
            self.count[them] -= 1
            board[c] = 0
            key ^= keys[taken << 8 | c]
            if taken & 7 == PAWN: self.pawn_key ^= keys[taken << 8 | c]
            self.score -= worth[taken << 8 | c]
            self.quiet = 0

        i = place[a]
        men[i] = b
        place[b] = i
        board[a] = 0
        key ^= keys[piece << 8 | a]
        self.score -= worth[piece << 8 | a]
        kind = piece & 7
        if kind == PAWN or kind == KING: self.pawn_key ^= keys[piece << 8 | a]
        promoted = m >> 21 & 7
        if promoted: piece = us | promoted
        board[b] = piece
        key ^= keys[piece << 8 | b]
        self.score += worth[piece << 8 | b]
        self.ep = 0
        if kind == KING:
            self.pawn_key ^= keys[piece << 8 | b]
            if special == CASTLE: key ^= self.move_rook(b + 1 if b > a else b - 2, b - 1 if b > a else b + 1)
        elif kind == PAWN:
            self.quiet = 0
            if promoted == 0: self.pawn_key ^= keys[piece << 8 | b]
        self.castling &= tables.rights[a] & tables.rights[b]
        if us == BLACK: self.number += 1
        self.us = them
        if special == DOUBLE and (board[b - 1] == them | PAWN or board[b + 1] == them | PAWN):
            # En passant is part of the position only when the capture is legal.
            self.ep = (a + b) >> 1
            if (board[b - 1] == them | PAWN and self.ep_legal(b - 1)) or (board[b + 1] == them | PAWN and self.ep_legal(b + 1)):
                key ^= tables.extra_keys[16 + self.ep]
            else: self.ep = 0
        self.key = key ^ tables.extra_keys[self.castling]

    def move_rook(self, a: int, b: int) -> int:
        """Moves the rook when castling and returns the change of the key"""
        rook = self.board[a]
        i = self.place[a]
        self.men[i] = b
        self.place[b] = i
        self.board[a] = 0
        self.board[b] = rook
        self.score += self.tables.worth[rook << 8 | b] - self.tables.worth[rook << 8 | a]
        return self.tables.keys[rook << 8 | a] ^ self.tables.keys[rook << 8 | b]

    def pop(self) -> None:
        """Takes back the last move"""
        board = self.board
        men = self.men
        place = self.place
        them = self.us
        us = them ^ 24
        self.us = us
        self.key = self.past_keys.pop()
        self.score = self.past.pop()
        self.pawn_key = self.past.pop()
        state = self.past.pop()
        m = self.past.pop()
        self.ep = state & 255
        self.castling = state >> 8 & 15
        self.quiet = state >> 12
        if us == BLACK: self.number -= 1
        a = m & 255
        b = m >> 8 & 255
        taken = m >> 16 & 31
        special = m >> 24
        piece = board[b] if m >> 21 & 7 == 0 else us | PAWN
        i = place[b]
        men[i] = a
        place[a] = i
        board[b] = 0
        board[a] = piece
        if taken:
            c = b if special != EN_PASSANT else b - 16 if us == WHITE else b + 16
            last = 2 * them + self.count[them]
            i = men[last]
            moved = men[i]
            men[last] = moved
            place[moved] = last
            men[i] = c
            place[c] = i
            self.count[them] += 1
            board[c] = taken
        elif special == CASTLE:
            a = b - 1 if b > a else b + 1              # where the rook is
            b = b + 1 if b > a else b - 2              # where it was
            i = place[a]
            men[i] = b
            place[b] = i
            board[b] = board[a]
            board[a] = 0

    def push_null(self) -> None:
        """Lets the other side move twice"""
        self.past.append(self.quiet << 12 | self.castling << 8 | self.ep)
        self.past_keys.append(self.key)
        self.key ^= self.tables.extra_keys[511]
        if self.ep: self.key ^= self.tables.extra_keys[16 + self.ep]
        self.ep = 0
        self.quiet = 0                                 # no repetition reaches back over this move
        self.us ^= 24

    def pop_null(self) -> None:
        state = self.past.pop()
        self.key = self.past_keys.pop()
        self.ep = state & 255
        self.quiet = state >> 12
        self.us ^= 24

    def repeated(self, ply: int) -> bool:
        """Is this a draw by repetition, seen from a search that began `ply` moves ago? A position that has already been on the
        board since then counts at once, because the same moves can be played again; before that it must have been there twice."""
        n = len(self.past_keys)
        times = 0
        for i in range(n - 4, n - self.quiet - 1, -2):
            if i < 0: break
            if self.past_keys[i] == self.key:
                times += 1
                if times == 2 or i >= n - ply: return True
        return False

    def has_pieces(self) -> bool:
        """Has the side to move more than king and pawns?"""
        first = 2 * self.us
        for i in range(first + 1, first + self.count[self.us]):
            if self.board[self.men[i]] & 7 != PAWN: return True
        return False

    def bare(self) -> bool:
        """Is there too little left for a mate? King against king, one knight, or bishops on squares of one colour."""
        if self.count[WHITE] + self.count[BLACK] <= 3:
            for i in [2 * WHITE + 1, 2 * BLACK + 1]:
                if i & 15 < self.count[i >> 1]:
                    kind = self.board[self.men[i]] & 7
                    return kind == KNIGHT or kind == BISHOP
            return True
        shades = 0
        for colour in range(WHITE, BLACK + 1, 8):
            for i in range(2 * colour + 1, 2 * colour + self.count[colour]):
                s = self.men[i]
                if self.board[s] & 7 != BISHOP: return False
                shades |= 1 << ((s >> 4) + s & 1)
        return shades != 3

def perft(pos: Position, depth: int) -> int:
    """Number of ways to play `depth` moves: a test of the rules with known results"""
    if depth <= 0: return 1
    moves = pos.legal_moves()
    if depth == 1: return len(moves)
    total = 0
    for m in moves:
        pos.push(m)
        total += perft(pos, depth - 1)
        pos.pop()
    return total

def outcome(pos: Position) -> tuple[str, str]:
    """The result of the game and its reason, or ("*", "")"""
    if len(pos.legal_moves()) == 0:
        if not pos.in_check(): return ("1/2-1/2", "stalemate")
        return ("0-1" if pos.white else "1-0", "checkmate")
    if pos.bare(): return ("1/2-1/2", "insufficient material")
    if pos.quiet >= 100: return ("1/2-1/2", "fifty moves")
    if pos.repeated(0): return ("1/2-1/2", "repetition")
    return ("*", "")

# --------------------------------------------------------------------------------------------------------------- notation

def square_name(square: int) -> str: return "abcdefgh"[square & 15] + str((square >> 4) - 3)

def parse_square(text: str) -> int:
    """The square with this name, or 0"""
    if len(text) != 2: return 0
    file = "abcdefgh".find(text[0])
    rank = "12345678".find(text[1])
    return 0 if file < 0 or rank < 0 else 64 + 16 * rank + file

def parse_number(text: str, name: str) -> int:
    if not text.isdigit() or len(text) > 6 or not text.isascii(): raise ValueError(f"the {name} is not a number: {text}")
    return int(text)

def parse_fen(fen: str) -> Position:
    """Reads a position in Forsyth-Edwards notation; the two numbers at the end may be missing. ValueError if it cannot be."""
    parts = fen.split()
    if len(parts) != 4 and len(parts) != 6: raise ValueError(f"a FEN has 4 or 6 fields, this one has {len(parts)}")
    rows = parts[0].split("/")
    if len(rows) != 8: raise ValueError(f"the board has {len(rows)} rows instead of 8")
    pos = Position()
    kings = [0] * 32
    pawns = [0] * 32
    for i, row in enumerate(rows):
        square = 64 + 16 * (7 - i)
        file = 0
        for c in row:
            digit = "12345678".find(c)
            if digit >= 0:
                file += digit + 1
                continue
            kind = LETTERS.find(c.upper())
            if kind < 1 or c == ".": raise ValueError(f"unknown piece {c}")
            if file > 7: raise ValueError(f"row {8 - i} has more than 8 squares")
            colour = WHITE if c == LETTERS[kind] else BLACK
            if kind == KING: kings[colour] += 1
            if kind == PAWN:
                pawns[colour] += 1
                if i == 0 or i == 7: raise ValueError(f"a pawn cannot stand on row {8 - i}")
            if pos.count[colour] == 16: raise ValueError("a side has more than 16 pieces")
            pos.put(square + file, colour | kind)
            file += 1
        if file != 8: raise ValueError(f"row {8 - i} has {file} squares instead of 8")
    for colour in range(WHITE, BLACK + 1, 8):
        name = "White" if colour == WHITE else "Black"
        if kings[colour] != 1: raise ValueError(f"{name} has {kings[colour]} kings")
        if pawns[colour] > 8: raise ValueError(f"{name} has {pawns[colour]} pawns")

    if parts[1] != "w" and parts[1] != "b": raise ValueError(f"the side to move is w or b, not {parts[1]}")
    if parts[1] == "b":
        pos.us = BLACK
        pos.key ^= pos.tables.extra_keys[511]
    if pos.attacked(pos.men[2 * (pos.us ^ 24)], pos.us): raise ValueError("the side that has just moved is in check")

    if parts[2] != "-":
        for c in parts[2]:
            i = "KQkq".find(c)
            if i < 0 or pos.castling >> i & 1: raise ValueError(f"wrong castling rights {parts[2]}")
            pos.castling |= 1 << i
            row = 64 if i < 2 else 176
            colour = WHITE if i < 2 else BLACK
            if pos.board[row + 4] != colour | KING or pos.board[row + (0 if i & 1 else 7)] != colour | ROOK:
                raise ValueError(f"{c} is not possible, king or rook have moved")
    pos.key ^= pos.tables.extra_keys[pos.castling]

    if parts[3] != "-":
        square = parse_square(parts[3])
        up = 16 if pos.us == WHITE else -16
        if square == 0 or square & 240 != (144 if pos.us == WHITE else 96): raise ValueError(f"wrong square {parts[3]} for en passant")
        if pos.board[square] != 0 or pos.board[square + up] != 0 or pos.board[square - up] != pos.us ^ 24 | PAWN:
            raise ValueError(f"no pawn has just passed {parts[3]}")
        pos.ep = square
        if any(pos.board[a] == pos.us | PAWN and pos.ep_legal(a) for a in [square - up - 1, square - up + 1]):
            pos.key ^= pos.tables.extra_keys[16 + square]
        else: pos.ep = 0
    if len(parts) == 6:
        pos.quiet = parse_number(parts[4], "half-move clock")
        pos.number = max(1, parse_number(parts[5], "number of the move"))
    return pos

def move_uci(m: int) -> str:
    text = square_name(m & 255) + square_name(m >> 8 & 255)
    return text + LETTERS[m >> 21 & 7].lower() if m >> 21 & 7 else text

def parse_uci(pos: Position, text: str) -> int:
    for m in pos.legal_moves():
        if move_uci(m) == text: return m
    raise ValueError(f"{text} is not a legal move")

def move_san(pos: Position, m: int) -> str:
    """The move in standard algebraic notation; the position is the one before the move."""
    a = m & 255
    b = m >> 8 & 255
    kind = pos.board[a] & 7
    if m >> 24 == CASTLE: text = "O-O" if b > a else "O-O-O"
    elif kind == PAWN:
        text = square_name(b)
        if m >> 16 & 31: text = f"{square_name(a)[0]}x{text}"
        if m >> 21 & 7: text += "=" + LETTERS[m >> 21 & 7]
    else:
        # Other pieces of the kind that can go there: name the file if that is enough, else the rank, else both.
        others = [o & 255 for o in pos.legal_moves() if o >> 8 & 255 == b and o & 255 != a and pos.board[o & 255] & 7 == kind]
        name = square_name(a)
        if len(others) == 0: name = ""
        elif all(o & 15 != a & 15 for o in others): name = name[0]
        elif all(o >> 4 != a >> 4 for o in others): name = name[1]
        text = LETTERS[kind] + name + ("x" if m >> 16 & 31 else "") + square_name(b)
    pos.push(m)
    if pos.in_check(): text += "+" if len(pos.legal_moves()) > 0 else "#"
    pos.pop()
    return text

# ------------------------------------------------------------------------------------------------------------- evaluation

class Memory:
    """What the search keeps from one move to the next"""
    def __init__(self, bits: int) -> None:
        self.mask = (1 << bits) - 1
        self.table: list[int] = [0] * (2 << bits)      # pairs: key, what is known about the position (see Search.store)
        self.pawns: list[int] = [0] * (4 << 12)        # key, score, passed pawns, files with pawns
        self.scores: list[int] = [0] * (2 << 14)       # pairs: key, score of evaluate()
        self.history: list[int] = [0] * (32 * 256)     # success of quiet moves: history[piece << 8 | to]
        self.age = 0

def weigh_pawns(pos: Position, memory: Memory, entry: int) -> None:
    """Pawn structure and the shelter of the kings. It rarely changes, so the result is kept in memory.pawns[entry:entry + 4]."""
    tables = pos.tables
    board = pos.board
    # For each colour and file (1 to 8) the pawn that is furthest back and the one that is furthest ahead, seen from its side.
    # 2 * colour + file leaves an empty place at both edges, so that every file has neighbours.
    rear = [9] * 48
    front = [0] * 48
    files = 0
    for colour in range(WHITE, BLACK + 1, 8):
        turn = 0 if colour == WHITE else 0xF0
        for i in range(2 * colour + 1, 2 * colour + pos.count[colour]):
            s = pos.men[i]
            if board[s] & 7 == PAWN:
                rank = ((s ^ turn) >> 4) - 4
                file = 2 * colour + (s & 15) + 1
                rear[file] = min(rear[file], rank)
                front[file] = max(front[file], rank)
                files |= 1 << colour + (s & 15)        # bits 8 to 15 White, 16 to 23 Black
    total = 0
    passed = 0
    for colour in range(WHITE, BLACK + 1, 8):
        turn = 0 if colour == WHITE else 0xF0
        up = 16 if colour == WHITE else -16
        pawn = colour | PAWN
        enemy = colour ^ 24
        score = 0
        for i in range(2 * colour + 1, 2 * colour + pos.count[colour]):
            s = pos.men[i]
            if board[s] != pawn: continue
            rank = ((s ^ turn) >> 4) - 4
            file = (s & 15) + 1
            ours = 2 * colour + file
            theirs = 2 * enemy + file
            if board[s - 1] == pawn or board[s + 1] == pawn or board[s - up - 1] == pawn or board[s - up + 1] == pawn:
                score += tables.connected[rank]
            elif rear[ours - 1] == 9 and rear[ours + 1] == 9: score += pair(ISOLATED)
            elif rear[ours - 1] > rank and rear[ours + 1] > rank: score += pair(BACKWARD)
            if front[ours] > rank: score += pair(DOUBLED)
            elif rear[theirs - 1] >= 7 - rank and rear[theirs] >= 7 - rank and rear[theirs + 1] >= 7 - rank:
                score += tables.passed[rank]
                if passed < 1 << 56: passed = passed << 7 | s - 64     # there is room for nine
        king = pos.men[2 * colour]
        middle = min(max((king & 15) + 1, 2), 7)
        for file in range(middle - 1, middle + 2):
            ahead = front[2 * enemy + file]
            score += tables.shelter[rear[2 * colour + file] % 9] + tables.storm[7 - ahead if ahead else 0]
        total += score if colour == WHITE else -score
    memory.pawns[entry] = pos.pawn_key
    memory.pawns[entry + 1] = total
    memory.pawns[entry + 2] = passed
    memory.pawns[entry + 3] = files

def against_king(pos: Position, strong: int, pawns: int, score: int) -> int:
    """The endgame score of the strong side against a king alone; `pawns` has a bit for every file with a pawn."""
    board = pos.board
    men = pos.men
    king = men[2 * (strong ^ 24)]
    rank = (king >> 4) - 4
    file = king & 15
    others = [men[i] for i in range(2 * strong + 1, 2 * strong + pos.count[strong]) if board[men[i]] & 7 != PAWN]
    if pawns == 0:                                     # drive it to the edge, with the help of our own king
        score += 12 * max(abs(rank * 2 - 7), abs(file * 2 - 7)) - 8 * distance(king, men[2 * strong])
        if len(others) == 2:
            kinds = [board[s] & 7 for s in others]
            if KNIGHT in kinds and BISHOP in kinds:    # only a corner of the bishop's colour will do
                bishop = others[kinds.index(BISHOP)]
                score += 25 * abs(7 - file - rank if (bishop >> 4) + bishop & 1 == 0 else file - rank)
            elif kinds == [KNIGHT, KNIGHT]: score = 0  # they cannot force a mate
    elif pawns == 1 or pawns == 128:
        # Pawns on the edge do not win when the king is in their corner, unless a piece can drive it out.
        corner = (176 if strong == WHITE else 64) + (0 if pawns == 1 else 7)
        if distance(king, corner) <= 1 and all(board[s] & 7 == BISHOP and (s >> 4) + s + (corner >> 4) + corner & 1 == 1 for s in others): score = 0
    return score

def evaluate(pos: Position, memory: Memory, alpha: int = -MATE, beta: int = MATE) -> int:
    """How good is the position for the side to move, in hundredths of a pawn, without looking ahead? When the material alone
    puts the score far below alpha or above beta, the details do not matter and are left out."""
    slot = (pos.key & 16383) << 1
    if memory.scores[slot] == pos.key: return memory.scores[slot + 1]
    tables = pos.tables
    board = pos.board
    men = pos.men
    zone = tables.zone
    entry = (pos.pawn_key & 4095) << 2
    if memory.pawns[entry] != pos.pawn_key: weigh_pawns(pos, memory, entry)
    files = memory.pawns[entry + 3]
    packed = pos.score + HALF
    phase = min(packed >> 40, 24)                      # 24 with all pieces on the board, 0 with none
    score = memory.pawns[entry + 1] + packed % (2 * HALF) - HALF
    rough = (middlegame(score) * phase + endgame(score) * (24 - phase)) // 24
    if pos.us == BLACK: rough = -rough
    if (rough > beta + 300 or rough < alpha - 300) and pos.count[WHITE] > 1 and pos.count[BLACK] > 1: return rough

    for colour in range(WHITE, BLACK + 1, 8):
        enemy = colour ^ 24
        offset = 128 - men[2 * enemy]
        up = 16 if colour == WHITE else -16
        guard = enemy | PAWN
        side = 0
        danger = 0
        attackers = 0
        bishops = 0
        for i in range(2 * colour + 1, 2 * colour + pos.count[colour]):
            s = men[i]
            kind = board[s] & 7
            if kind == PAWN: continue
            seen = 0
            if kind == KNIGHT:
                for d in tables.knight:
                    t = s + d
                    if board[t] & (colour | OFF) == 0:
                        if board[t]: side += tables.attacks[KNIGHT << 3 | board[t] & 7]
                        if board[t + up - 1] != guard and board[t + up + 1] != guard: seen += zone[t + offset]
            else:
                for d in tables.ways[kind]:
                    t = s + d
                    while board[t] == 0:
                        seen += zone[t + offset]
                        t += d
                    if board[t] & enemy:
                        seen += zone[t + offset]
                        side += tables.attacks[kind << 3 | board[t] & 7]
                if kind == ROOK:
                    if not files >> (colour + (s & 15)) & 1:
                        side += pair(ROOK_HALF_OPEN_FILE) if files >> (enemy + (s & 15)) & 1 else pair(ROOK_OPEN_FILE)
                elif kind == BISHOP: bishops += 1
            if board[s + up - 1] == guard or board[s + up + 1] == guard: side += pair(THREATENED)
            if kind < ROOK and (board[s - up - 1] == colour | PAWN or board[s - up + 1] == colour | PAWN): side += pair(GUARDED)
            side += tables.mobility[kind << 5 | seen & 31]
            if seen > 255:
                attackers += 1
                danger += (seen >> 8) * tables.attack[kind]
        if bishops > 1: side += pair(BISHOP_PAIR)
        if attackers > 1: side += min(danger * danger // 40, 400) << 16
        score += side if colour == WHITE else -side

    passed = memory.pawns[entry + 2]
    while passed:
        s = (passed & 127) + 64
        passed >>= 7
        colour = board[s] & 24
        up = 16 if colour == WHITE else -16
        rank = (s >> 4) - 4 if colour == WHITE else 11 - (s >> 4)
        closer = distance(men[2 * (colour ^ 24)], s + up) - distance(men[2 * colour], s + up)
        bonus = closer * tables.king_near_passed[rank] * 2
        if board[s + up] == 0: bonus += tables.passed_free[rank]
        score += bonus if colour == WHITE else -bonus

    if pos.us == BLACK: score = -score
    score += pair(TEMPO)
    middle = middlegame(score)
    end = endgame(score)
    strong = pos.us if end > 0 else pos.us ^ 24
    pawns = files >> strong & 255
    if pos.count[strong ^ 24] == 1:
        end = against_king(pos, strong, pawns, abs(end))
        if strong != pos.us: end = -end
    elif pawns == 0 and abs(end) < 400:                # without pawns, less than a rook rarely wins
        end = end // 4 if end > 0 else -(-end // 4)
        middle = middle // 4 if middle > 0 else -(-middle // 4)
    memory.scores[slot] = pos.key
    memory.scores[slot + 1] = (middle * phase + end * (24 - phase)) // 24
    return memory.scores[slot + 1]

# ----------------------------------------------------------------------------------------------------------------- search

MOVE = 0x7FFFFFF               # the bits of a move
UPPER = 1                      # what the table knows about a score: it is at most, at least or exactly this
LOWER = 2
EXACT = 3
UNKNOWN = 1 << 20

# The order in which moves are tried: what the table says, captures, killers, other moves (by their history, at most 2**14 up
# or down), and at last the captures that lose material
FIRST = 1 << 28
CAPTURE = 1 << 26
KILLER = 1 << 25
QUIET = 1 << 24
LOSING = 1 << 20

class SearchResult:
    def __init__(self) -> None:
        self.move: int | None = None                   # None when there is no legal move
        self.score = 0                                 # hundredths of a pawn, for the side to move
        self.mate = 0                                  # moves until mate, negative when the side to move is mated, 0: none seen
        self.depth = 0                                 # 0 for a move from the opening book
        self.nodes = 0
        self.ms = 0
        self.pv: list[int] = []                        # the expected moves, the first one is `move`

class Search:
    """Principal variation search with a table of known positions, iterated with growing depth"""
    def __init__(self, pos: Position, memory: Memory, deadline: float, stop: "Callable[[], bool] | None") -> None:
        self.pos = pos
        self.memory = memory
        self.deadline = deadline                       # of time.perf_counter(), 0 when there is none
        self.stop = stop                               # asked whether to end the search, or None
        self.over = False                              # the time is up
        self.stopped = False                           # on the way out of negamax
        self.limit = 1 << 62                           # number of nodes where the search stops
        self.proving = False                           # prove() is at work: no shortcuts
        self.nodes = 0
        self.move = 0                                  # best move at the root so far, its score and the expected line
        self.score = 0
        self.line: list[int] = []
        self.killers: list[int] = [0] * (2 * MAX_PLY + 4)      # two quiet moves for each ply that refuted the move before
        self.statics: list[int] = [0] * (MAX_PLY + 4)          # evaluation of the positions on the way
        self.lists: list[list[int]] = [[] for _ in range(MAX_PLY + 2)]
        self.tried: list[list[int]] = [[] for _ in range(MAX_PLY + 2)]
        self.lines: list[list[int]] = [[] for _ in range(MAX_PLY + 2)]         # expected moves from each ply on
        # How much less deep to look at the later moves: about log(depth) * log(number of the move) / 2
        self.reductions: list[int] = [0] * (64 * 64)
        a = 0.0
        for depth in range(1, 64):
            a += 1 / depth
            b = 0.0
            for n in range(1, 64):
                b += 1 / n
                self.reductions[depth << 6 | n] = int(0.4 + (a - 0.58) * (b - 0.58) / 2.2)

    def tick(self) -> None:
        self.nodes += 1
        if self.nodes & 15 == 0:
            if self.deadline > 0 and time.perf_counter() >= self.deadline: self.over = True
            stop = self.stop
            if stop is not None and stop(): self.over = True
            if self.over or self.nodes >= self.limit: self.stopped = True

    def slot(self) -> int:
        """The key of the position in the table. Near the end of the fifty moves the score depends on their number, too, and what is
        found out without shortcuts is kept apart."""
        pos = self.pos
        key = pos.key ^ pos.tables.keys[255] if self.proving else pos.key
        return key if pos.quiet < 70 else key ^ pos.tables.keys[min(pos.quiet, 254)]      # no piece has these numbers

    def order(self, moves: list[int], known: int, ply: int) -> None:
        """Adds to each move, in the bits from 28 up, how promising it is. The loops that try the moves find out which captures
        lose material, only when it is their turn."""
        pos = self.pos
        board = pos.board
        values = pos.tables.values
        history = self.memory.history
        first = self.killers[2 * ply]
        second = self.killers[2 * ply + 1]
        for i in range(len(moves)):
            m = moves[i]
            if m == known: rank = FIRST
            elif m >> 16 & 255:                        # captures and promotions: the most valuable victim first
                rank = CAPTURE + values[m >> 16 & 7] * 8 - (board[m & 255] & 7) + values[m >> 21 & 7] * 8
            elif m == first: rank = KILLER + 1
            elif m == second: rank = KILLER
            else: rank = QUIET + history[board[m & 255] << 8 | m >> 8 & 255]
            moves[i] = rank << 28 | m

    def quiesce(self, alpha: int, beta: int, ply: int, checked: bool) -> int:
        """Follows captures until the position is quiet, so that no score is taken in the middle of an exchange"""
        self.tick()
        if self.stopped: return 0
        pos = self.pos
        self.lines[ply].clear()
        if ply >= MAX_PLY: return evaluate(pos, self.memory)
        if pos.quiet >= 100 and (not checked or len(pos.legal_moves()) > 0): return 0
        memory = self.memory
        key = self.slot()
        entry = (key & memory.mask) << 1
        known = 0
        if memory.table[entry] == key:
            score = self.settled(memory.table[entry + 1], alpha, beta, ply)
            if score != UNKNOWN: return score
            known = memory.table[entry + 1] & MOVE
        best = ply - MATE
        bound = UPPER
        if not checked:
            best = evaluate(pos, memory, alpha, beta)
            if best >= beta: return best
            if best > alpha:
                alpha = best
                bound = EXACT
        margin = best + 180
        moves = self.lists[ply]
        pos.moves(moves, not checked)
        self.order(moves, known, ply)
        values = pos.tables.values
        while moves:
            top = max(moves)
            moves.remove(top)
            m = top & MOVE
            if not checked:
                if margin + values[m >> 16 & 7] + values[m >> 21 & 7] <= alpha or not pos.pays(m): continue
            pos.push(m)
            score = -self.quiesce(-beta, -alpha, ply + 1, pos.in_check_after(m))
            pos.pop()
            if self.stopped: return 0
            if score > best:
                best = score
                if score > alpha:
                    alpha = score
                    bound = EXACT
                    known = m
                    if score >= beta:
                        bound = LOWER
                        break
        self.store(key, best, bound, 0, known, ply)
        return best

    def negamax(self, depth: int, alpha: int, beta: int, ply: int, checked: bool, null: bool) -> int:
        """The score of the position for the side to move, looking `depth` moves ahead. Right when it lies between alpha and beta,
        otherwise only a bound."""
        pos = self.pos
        line = self.lines[ply]
        line.clear()
        if ply > 0:
            if pos.quiet >= 100 and (not checked or len(pos.legal_moves()) > 0) or pos.repeated(ply) or pos.bare(): return 0
        if checked: depth += 1
        alpha = max(alpha, ply - MATE)                 # a shorter mate is known already
        beta = min(beta, MATE - ply - 1)
        if alpha >= beta: return alpha
        if depth <= 0: return self.quiesce(alpha, beta, ply, checked)
        self.tick()
        if self.stopped: return 0
        memory = self.memory
        if ply >= MAX_PLY: return evaluate(pos, memory)
        wide = beta - alpha > 1

        known = 0
        table = memory.table
        if ply == 0: known = self.move
        key = self.slot()
        entry = (key & memory.mask) << 1
        if table[entry] == key:
            data = table[entry + 1]
            if ply > 0: known = data & MOVE
            if not wide and data >> 43 & 127 >= depth:
                score = self.settled(data, alpha, beta, ply)
                if score != UNKNOWN:
                    if self.proving and known: line.append(known)              # the last move of a mate
                    return score

        static = -MATE if checked else evaluate(pos, memory)
        self.statics[ply + 2] = static
        better = 1 if static > self.statics[ply] and not checked else 0        # than at our last move: the plan works
        if not wide and not checked and abs(beta) < MATED:
            if depth <= 7 and static - 75 * depth + 50 * better >= beta: return static      # so good that a quiet move will do
            if null and depth >= 3 and static >= beta and pos.has_pieces():
                # If we are still better after passing, a real move will be better as well.
                pos.push_null()
                score = -self.negamax(depth - 4 - depth // 3 - min((static - beta) // 200, 2), -beta, 1 - beta, ply + 1, False, False)
                pos.pop_null()
                if self.stopped: return 0
                if score >= beta: return min(score, MATED)
        if known == 0 and depth >= 4 and not self.proving: depth -= 1          # nothing known: a cheaper look first

        moves = self.lists[ply]
        moves.clear()
        more = True                                    # are there moves that are not in the list yet?
        if known: moves.append(FIRST << 28 | known)    # it is often good enough, then the others are not needed
        tried = self.tried[ply]
        tried.clear()
        best = -MATE
        choice = 0
        bound = UPPER
        count = 0
        while True:
            if len(moves) == 0:
                if not more: break
                more = False
                pos.moves(moves, False)
                if len(moves) == 0: return ply - MATE if checked else 0
                if known: moves.remove(known)
                self.order(moves, 0, ply)
                continue
            top = max(moves)
            moves.remove(top)
            m = top & MOVE
            rank = top >> 28
            if CAPTURE <= rank < FIRST and not pos.pays(m):
                moves.append(top - (CAPTURE - LOSING << 28))                   # the last ones to try
                continue
            count += 1
            quiet = m >> 16 & 255 == 0
            if best > -MATED and not checked and not wide and not self.proving:
                if quiet:
                    if depth <= 6 and count > (4 + 2 * depth * depth) * (1 + better): continue
                    if depth <= 6 and static + 90 + 80 * depth <= alpha: continue
                elif depth <= 4 and rank < KILLER: continue                    # loses material
            pos.push(m)
            gives = pos.in_check_after(m)
            if alpha >= MATE - ply - 3 and not gives:  # only a mate with this move would be better
                pos.pop()
                self.tick()
                best = max(best, MATE - ply - 3)
                continue
            if count == 1: score = -self.negamax(depth - 1, -beta, -alpha, ply + 1, gives, True)
            else:
                less = 0
                if depth >= 3 and count > 3 and rank < CAPTURE and not checked and not self.proving:
                    less = self.reductions[min(depth, 63) << 6 | min(count, 63)]
                    if wide or gives: less -= 1
                    if not better: less += 1
                    if rank >= KILLER: less -= 1
                    elif quiet: less -= (rank - QUIET) // 6000
                    less = min(max(less, 0), depth - 2)
                score = -self.negamax(depth - 1 - less, -alpha - 1, -alpha, ply + 1, gives, True)
                if score > alpha and less > 0: score = -self.negamax(depth - 1, -alpha - 1, -alpha, ply + 1, gives, True)
                if score > alpha and score < beta: score = -self.negamax(depth - 1, -beta, -alpha, ply + 1, gives, True)
            pos.pop()
            if self.stopped: return 0
            if score > best:
                best = score
                if score > alpha:
                    alpha = score
                    choice = m
                    bound = EXACT
                    line.clear()
                    line.append(m)
                    line.extend(self.lines[ply + 1])
                    if ply == 0:
                        self.move = m
                        self.score = score
                        self.line = line.copy()
                    if score >= beta:
                        bound = LOWER
                        if quiet and not self.proving: self.reward(m, tried, depth, ply)
                        break
            if quiet: tried.append(m)

        self.store(key, best, bound, depth, choice or known, ply)
        return best

    def settled(self, data: int, alpha: int, beta: int, ply: int) -> int:
        """The score in an entry of the table when it answers the question of the search, else UNKNOWN"""
        score = (data >> 27 & 65535) - 32768
        if score > MATED: score -= ply                 # the table counts the moves to mate from the position, the search from the root
        elif score < -MATED: score += ply
        bound = data >> 50 & 3
        return score if bound == EXACT or bound == LOWER and score >= beta or bound == UPPER and score <= alpha else UNKNOWN

    def store(self, key: int, score: int, bound: int, depth: int, m: int, ply: int) -> None:
        """Remembers what was found out: age << 52 | bound << 50 | depth << 43 | score << 27 | best move"""
        memory = self.memory
        table = memory.table
        entry = (key & memory.mask) << 1
        old = table[entry + 1]
        if table[entry] == key or old >> 52 != memory.age or depth + 3 >= old >> 43 & 127:
            if score > MATED: score += ply
            elif score < -MATED: score -= ply
            table[entry] = key
            table[entry + 1] = memory.age << 52 | bound << 50 | depth << 43 | score + 32768 << 27 | m

    def reward(self, m: int, tried: list[int], depth: int, ply: int) -> None:
        """A quiet move refuted the last one: try it earlier next time, and those that came before it later."""
        if self.killers[2 * ply] != m:
            self.killers[2 * ply + 1] = self.killers[2 * ply]
            self.killers[2 * ply] = m
        board = self.pos.board
        history = self.memory.history
        bonus = min(depth * depth * 16, 1600)
        i = board[m & 255] << 8 | m >> 8 & 255
        history[i] += bonus - history[i] * bonus // 16384
        for t in tried:
            i = board[t & 255] << 8 | t >> 8 & 255
            history[i] -= bonus + history[i] * bonus // 16384

    def run(self, max_depth: int) -> int:
        """Looks deeper and deeper until the time is over. Returns the depth that was completed."""
        pos = self.pos
        checked = pos.in_check()
        done = 0
        excluded = 1                                   # there is no mate in so many plies
        due = 8000                                     # when to look for one again, in nodes
        for depth in range(1, max_depth + 1):
            # The score will be close to the last one. If it is outside of the window, look again with a wider one.
            width = 25
            low = -MATE if depth < 5 else self.score - width
            high = MATE if depth < 5 else self.score + width
            while True:
                score = self.negamax(depth, low, high, 0, checked, False)
                if self.stopped: break
                width *= 4
                if score <= low: low = max(score - width, -MATE)
                elif score >= high: high = min(score + width, MATE)
                else: break
            if self.stopped: break
            done = depth
            if abs(score) > MATED:                     # is there a shorter mate?
                last = depth == max_depth or depth > MATE - abs(score)         # then this is worth more time
                most = max(self.nodes, 300 if not last else 50000 if self.deadline == 0 else 1000000)
                for plies in range(1 if score > 0 else 2, MATE - abs(score) + 1, 2):
                    answer = self.prove(plies, checked, most)
                    if answer == 1: return done
                    if answer < 0: break
                if self.stopped or last: break
            elif excluded < 7 and (self.nodes >= due or depth == max_depth):   # or one that the search has overlooked?
                answer = self.prove(excluded + 2, checked, self.nodes // 20 + (400 if depth < max_depth else 2000))
                if answer == 1: return done
                if answer == 0: excluded += 2
                due = self.nodes * (3 if answer == 0 else 4)
        return done

    def prove(self, plies: int, checked: bool, most: int) -> int:
        """Is the game over after so many moves of both sides, because the side to move mates (odd) or is mated (even)? This tries all
        moves, while the search takes shortcuts. 1: yes, and move, score and line are set; 0: no; -1: not known after `most` nodes"""
        move = self.move
        score = self.score
        line = self.line
        won = plies & 1 == 1
        edge = MATE - plies if won else plies - MATE
        low = edge - 1 if won else edge
        self.proving = True
        self.limit = self.nodes + most
        found = self.negamax(plies, low, low + 1, 0, checked, False)
        answer = 1 if (found > low) == won else 0
        if answer == 1 and not self.stopped: self.negamax(plies, edge - 1, edge + 1, 0, checked, False)        # again, for the whole line
        if self.stopped: answer = -1
        if answer < 1:
            self.move = move
            self.score = score
            self.line = line
        self.proving = False
        self.limit = 1 << 62
        self.stopped = self.over
        return answer

    def guess(self, legal: list[int], max_depth: int, blind: int, error: int, seed: int) -> int:
        """Chooses a move like a weaker player: judges every move with an error, and does not see the answer to some of them.
        Returns the depth that was completed."""
        pos = self.pos
        errors: list[int] = []
        blinded: list[bool] = []
        for m in legal:
            seed = (seed ^ m) * 48271 % 2147483647
            errors.append((seed >> 8) % (2 * error + 1) - error)
            seed = seed * 48271 % 2147483647
            blinded.append((seed >> 8) % 100 < blind)
        first = 0
        for depth in range(1, max_depth + 1):
            best = -2 * MATE                           # the highest score with its error
            choice = 0
            score = 0
            line: list[int] = []
            for n in range(len(legal)):
                i = first if n == 0 else 0 if n == first else n                # the best move of the last round comes first
                m = legal[i]
                self.lines[1].clear()
                pos.push(m)
                if blinded[i]: found = -evaluate(pos, self.memory)
                else:
                    checked = pos.in_check()
                    low = best - errors[i]             # what the move must reach to be better
                    found = low + 1
                    if n > 0: found = -self.negamax(depth - 1, -low - 1, -low, 1, checked, True)
                    if found > low: found = -self.negamax(depth - 1, -MATE, MATE, 1, checked, True)
                pos.pop()
                if self.stopped: return depth - 1
                if found + errors[i] > best:
                    best = found + errors[i]
                    choice = i
                    score = found
                    line = [m] + self.lines[1]
                    if depth == 1:                     # better than nothing if the time is over soon
                        self.move = m
                        self.score = score
                        self.line = line
            first = choice
            self.move = legal[first]
            self.score = score
            self.line = line
            if abs(score) > MATED: return depth
        return max_depth

# How the weaker levels play: how deep they look, how often in a hundred moves they overlook the answer to a move, and how
# wrong (in hundredths of a pawn) their judgement can be.
LEVELS = ((1, 35, 140), (1, 22, 100), (2, 14, 75), (2, 8, 55), (3, 5, 40), (4, 2, 30), (5, 1, 20), (6, 0, 14), (8, 0, 8))

def search(pos: Position, max_ms: int, max_depth: int = 64, level: int = 10, book: bool = True, stop: "Callable[[], bool] | None" = None) -> SearchResult:
    """Finds a good move in at most max_ms milliseconds; 0 means without a clock, only limited by max_depth, and then the result
    depends on nothing else. Level 1 is a beginner, 10 plays as well as it can. `stop` is asked every 16 nodes whether the search shall
    end."""
    start = time.perf_counter()
    result = SearchResult()
    legal = pos.legal_moves()
    if len(legal) == 0:
        if pos.in_check(): result.score = -MATE
        return result
    seed = pos.key & 0x3FFFFFFF if max_ms <= 0 else time.perf_counter_ns() & 0x3FFFFFFF
    if book and max_ms > 0 and pos.number <= min(level, 10):                   # a beginner knows only the first moves
        m = book_move(pos, seed)
        if m:
            result.move = m
            result.pv = [m]
            return result

    memory = pos.memory
    bits = 20 if max_ms >= 1000 or max_ms <= 0 and max_depth > 7 else 17
    if memory is None or max_ms <= 0 or memory.mask >> bits - 1 == 0:          # without a clock, start from nothing to get equal results
        memory = Memory(bits)
        pos.memory = memory
    memory.age = (memory.age + 1) % 64
    for i in range(len(memory.history)): memory.history[i] //= 8
    s = Search(pos, memory, start + max_ms / 1000 if max_ms > 0 else 0.0, stop)
    s.move = legal[0]
    s.line = [legal[0]]
    max_depth = min(max(max_depth, 1), MAX_PLY - 10)
    if level >= 10:
        if len(legal) == 1 and max_ms > 0: max_depth = min(max_depth, 6)       # nothing to think about
        result.depth = s.run(max_depth)
    else:
        depth, blind, error = [x for x in LEVELS][max(level, 1) - 1]
        result.depth = s.guess(legal, min(depth, max_depth), blind, error, seed)
    result.move = s.move
    result.score = s.score
    if s.score > MATED: result.mate = (MATE - s.score + 1) // 2
    elif s.score < -MATED: result.mate = -((MATE + s.score) // 2)
    result.nodes = s.nodes
    result.pv = s.line
    result.ms = int((time.perf_counter() - start) * 1000)
    return result

# ------------------------------------------------------------------------------------------------------------------- book

BOOK = """
e2e4 e7e5 g1f3 b8c6 f1b5 a7a6 b5a4 g8f6 e1g1 f8e7 f1e1 b7b5 a4b3 d7d6 c2c3 e8g8
e2e4 e7e5 g1f3 b8c6 f1b5 g8f6 e1g1 f6e4 d2d4 e4d6 b5c6 d7c6 d4e5 d6f5
e2e4 e7e5 g1f3 b8c6 f1c4 f8c5 c2c3 g8f6 d2d3 d7d6 e1g1 e8g8
e2e4 e7e5 g1f3 b8c6 f1c4 g8f6 d2d3 f8e7 e1g1 e8g8 f1e1 d7d6
e2e4 e7e5 g1f3 b8c6 d2d4 e5d4 f3d4 g8f6 d4c6 b7c6 e4e5 d8e7 d1e2 f6d5
e2e4 e7e5 g1f3 g8f6 f3e5 d7d6 e5f3 f6e4 d2d4 d6d5 f1d3 f8d6 e1g1 e8g8
e2e4 e7e5 b1c3 g8f6 g2g3 d7d5 e4d5 f6d5 f1g2 d5c3 b2c3
e2e4 c7c5 g1f3 d7d6 d2d4 c5d4 f3d4 g8f6 b1c3 a7a6 f1e2 e7e5 d4b3 f8e7 e1g1 e8g8
e2e4 c7c5 g1f3 d7d6 d2d4 c5d4 f3d4 g8f6 b1c3 g7g6 c1e3 f8g7 f2f3 e8g8 d1d2 b8c6
e2e4 c7c5 g1f3 b8c6 d2d4 c5d4 f3d4 g8f6 b1c3 e7e5 d4b5 d7d6 c1g5 a7a6 b5a3
e2e4 c7c5 g1f3 e7e6 d2d4 c5d4 f3d4 a7a6 f1d3 g8f6 e1g1 d7d6
e2e4 c7c5 c2c3 g8f6 e4e5 f6d5 d2d4 c5d4 g1f3 b8c6
e2e4 e7e6 d2d4 d7d5 b1c3 g8f6 c1g5 f8e7 e4e5 f6d7 g5e7 d8e7
e2e4 e7e6 d2d4 d7d5 b1d2 g8f6 e4e5 f6d7 f1d3 c7c5 c2c3 b8c6 g1e2
e2e4 e7e6 d2d4 d7d5 e4e5 c7c5 c2c3 b8c6 g1f3 d8b6
e2e4 c7c6 d2d4 d7d5 b1c3 d5e4 c3e4 c8f5 e4g3 f5g6 h2h4 h7h6 g1f3 b8d7
e2e4 c7c6 d2d4 d7d5 e4e5 c8f5 g1f3 e7e6 f1e2 c6c5 e1g1
e2e4 d7d5 e4d5 d8d5 b1c3 d5a5 d2d4 g8f6 g1f3 c7c6
e2e4 d7d6 d2d4 g8f6 b1c3 g7g6 g1f3 f8g7 f1e2 e8g8 e1g1 c7c6
d2d4 d7d5 c2c4 e7e6 b1c3 g8f6 c1g5 f8e7 e2e3 e8g8 g1f3 h7h6 g5h4 b7b6
d2d4 d7d5 c2c4 e7e6 b1c3 g8f6 c4d5 e6d5 c1g5 c7c6 e2e3 f8e7 f1d3 b8d7
d2d4 d7d5 c2c4 c7c6 g1f3 g8f6 b1c3 d5c4 a2a4 c8f5 e2e3 e7e6 f1c4 f8b4
d2d4 d7d5 c2c4 c7c6 g1f3 g8f6 e2e3 e7e6 b1c3 b8d7 f1d3 d5c4 d3c4 b7b5
d2d4 d7d5 c2c4 d5c4 g1f3 g8f6 e2e3 e7e6 f1c4 c7c5 e1g1 a7a6
d2d4 d7d5 g1f3 g8f6 c1f4 e7e6 e2e3 f8d6 f4g3 e8g8 f1d3 c7c5
d2d4 g8f6 c2c4 e7e6 b1c3 f8b4 e2e3 e8g8 f1d3 d7d5 g1f3 c7c5 e1g1
d2d4 g8f6 c2c4 e7e6 b1c3 f8b4 d1c2 e8g8 a2a3 b4c3 c2c3 b7b6
d2d4 g8f6 c2c4 e7e6 g1f3 b7b6 g2g3 c8b7 f1g2 f8e7 e1g1 e8g8 b1c3
d2d4 g8f6 c2c4 e7e6 g2g3 d7d5 f1g2 f8e7 g1f3 e8g8 e1g1 d5c4 d1c2 a7a6
d2d4 g8f6 c2c4 g7g6 b1c3 f8g7 e2e4 d7d6 g1f3 e8g8 f1e2 e7e5 e1g1 b8c6 d4d5 c6e7
d2d4 g8f6 c2c4 g7g6 b1c3 d7d5 c4d5 f6d5 e2e4 d5c3 b2c3 f8g7 f1c4 c7c5 g1e2
d2d4 g8f6 c2c4 c7c5 d4d5 e7e6 b1c3 e6d5 c4d5 d7d6 e2e4 g7g6 g1f3 f8g7
d2d4 f7f5 g2g3 g8f6 f1g2 e7e6 g1f3 f8e7 e1g1 e8g8 c2c4 d7d6
c2c4 e7e5 b1c3 g8f6 g1f3 b8c6 g2g3 d7d5 c4d5 f6d5 f1g2 d5b6 e1g1 f8e7
c2c4 c7c5 g1f3 g8f6 b1c3 b8c6 g2g3 g7g6 f1g2 f8g7 e1g1 e8g8
g1f3 d7d5 g2g3 g8f6 f1g2 e7e6 e1g1 f8e7 d2d3 e8g8 b1d2 c7c5
g1f3 g8f6 c2c4 g7g6 g2g3 f8g7 f1g2 e8g8 e1g1 d7d6 d2d4 b8d7
"""

def book_move(pos: Position, seed: int) -> int:
    """A move that the lines above play in this position, by whatever order of moves it was reached, or 0"""
    legal = pos.legal_moves()
    found: list[int] = []
    p = parse_fen(START)
    for line in BOOK.strip().split("\n"):
        plies = 0
        for word in line.split():
            if p.key == pos.key:
                wanted = parse_square(word[:2]) | parse_square(word[2:]) << 8
                for m in legal:
                    if m & 65535 == wanted and m not in found: found.append(m)
                break
            p.push(plain_move(p, parse_square(word[:2]), parse_square(word[2:])))
            plies += 1
        for _ in range(plies): p.pop()
    return found[seed % len(found)] if len(found) > 0 else 0

def plain_move(pos: Position, a: int, b: int) -> int:
    """The move from a to b, which is legal and neither en passant nor a promotion"""
    kind = pos.board[a] & 7
    special = CASTLE if kind == KING and abs(a - b) == 2 else DOUBLE if kind == PAWN and abs(a - b) == 32 else 0
    return special << 24 | pos.board[b] << 16 | b << 8 | a
