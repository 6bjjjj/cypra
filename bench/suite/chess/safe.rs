//! The chess benchmark of main.cyp in safe Rust: the same engine (rules, evaluation, search) translated function by function, as
//! a Rust programmer writes it: structs and impl blocks, Vec and arrays, Option and Result, iterators where they fit. Standard
//! library only, no `unsafe`. Like the Cypra program, every position owns its tables and every search allocates its memory.
//!
//! THE BOARD is 16 x 16 with the 8 x 8 squares in the middle and OFF around them. square = 64 + 16 * rank + file, a1 = 64.
//! A PIECE is kind + colour; a kind has bit 4 when it slides, with bit 1 for diagonals and bit 2 for straight lines.
//! A MOVE is from | to << 8 | captured piece << 16 | kind after promotion << 21 | special << 24.
//! A SCORE of the evaluation is middlegame * 2**16 + endgame.
use std::time::{Duration, Instant};

const START: &str = "rnbqkbnr/pppppppp/8/8/8/8/PPPPPPPP/RNBQKBNR w KQkq - 0 1";

const PAWN: i32 = 1;
const KNIGHT: i32 = 2;
const KING: i32 = 3;
const BISHOP: i32 = 5;
const ROOK: i32 = 6;
const QUEEN: i32 = 7;
const WHITE: i32 = 8;
const BLACK: i32 = 16;
const OFF: i32 = 32;
const LETTERS: &[u8] = b" PNK.BRQ"; // LETTERS[kind]

const DOUBLE: i32 = 1; // special moves: a pawn goes two squares,
const EN_PASSANT: i32 = 2; // takes en passant,
const CASTLE: i32 = 3; // the king castles

const MATE: i32 = 30000; // the score of being mated is ply - MATE
const MATED: i32 = 29000; // anything beyond this is a forced mate
const MAX_PLY: usize = 100;
const HALF: i64 = 1 << 39; // Position::score holds the sum of the weights below bit 40, and HALF makes that part positive

// ------------------------------------------------------------------------------------------------------------------- weights
// Value of a piece on each square, for the files a to d (the others mirror them), from the eighth rank down to the first.
// On the left the middlegame, on the right the endgame, without the value of the piece itself.

#[rustfmt::skip]
const PAWN_SQUARES: [i32; 64] = [
      0,   0,   0,   0,      0,   0,   0,   0,
      1,  50,  62,  65,     73,  45,  23,  55,
     -4,   8,  32,  28,     21,  22,  -2,  -1,
    -24,  -6, -12,   7,     -6,  -3, -25, -25,
    -28, -17, -14,   4,    -12, -13, -24, -26,
    -26,  -6, -21, -15,    -15, -21, -18, -20,
    -32,  -4, -23, -29,     -7,  -8,  -6,  -7,
      0,   0,   0,   0,      0,   0,   0,   0];
#[rustfmt::skip]
const KNIGHT_SQUARES: [i32; 64] = [
   -126, -60, -58, -22,    -75,  -7,  -1,  16,
    -16, -13,  31,  21,    -20,   0,  -8,  26,
     22,  28,  14,  34,    -15,  19,  32,  13,
     19,  18,  46,  35,    -13,   7,  23,  30,
      8,   0,  20,  25,     24,  18,  14,  24,
    -13,   8,  14,  13,    -17,  -3,  -4,  25,
     -1,   2,   0,  12,    -23,  -4,  10,  -4,
    -77,  -6,  12,  -3,    -31, -29, -43,  -3];
#[rustfmt::skip]
const BISHOP_SQUARES: [i32; 64] = [
     -6, -32, -44, -21,      4,  -9,  10,   0,
    -14, -27, -21,  12,     -5,  16,  26,   3,
    -19,  24,  17,  13,    -13,   8,   3,   4,
      5,   0,   8,  23,     -5,  -2,   6,  21,
      5, -11,   8,   7,      1,  19,   1,  13,
      3,  16,   7,   0,    -11,  -3,   3,   7,
     14,  19,  12,   1,    -24, -17,  -8,   1,
     17,  -1,  -9, -12,    -25, -15,  -8,   0];
#[rustfmt::skip]
const ROOK_SQUARES: [i32; 64] = [
     48,  36,  29,  52,     -4,   5,  14,  -3,
     -7, -12,  23,  34,     19,  17,   9,   1,
      1,   5,  29,  13,     15,   7,   3,   9,
    -15,   4,   5,  -5,      4,  -4,  10,   5,
    -14, -31, -20,  -8,      6,  10,  14,   3,
    -39, -24, -25, -16,     -5,  -8,   5,  -4,
    -36, -25,  -3,  -9,    -17, -13, -17, -17,
     -7,  -4,   8,   9,     -9, -19, -16, -16];
#[rustfmt::skip]
const QUEEN_SQUARES: [i32; 64] = [
    -32,  17,  40,  25,     19,   2,  25,  14,
     -8,  -4, -12,   0,      9,  25,  32,  17,
     -6,  12,  13,   1,     16,   6,  33,  38,
     -1,  -6, -10,   8,     10,  15,  24,  16,
     -7, -21,  -9,  -9,    -20,  30,  26,  17,
     -8,  10,  -3,   3,    -11, -37, -13, -14,
    -16,   0,  10,  13,    -13, -45, -32, -32,
      1, -10,   1,   7,    -38, -30, -38, -46];
#[rustfmt::skip]
const KING_SQUARES: [i32; 64] = [
    -18,   2,   6, -22,    -96, -40,  -2, -34,
     13,  23,   4,   9,      2,  18,  19,  32,
     27,  21,  21, -12,     12,  37,  22,  27,
    -30, -18, -33, -14,     -4,  24,  20,  29,
    -24, -33, -25, -48,      3,  15,  20,  28,
    -19, -12,   2, -22,     -6,   6,  13,  13,
     57,  38,   9, -19,    -31, -12,   0,   7,
     43,  48,  20,  16,    -43, -37, -25, -26];
//                                 -   P    N  K  -   B    R    Q
const MIDDLE_VALUES: [i32; 8] = [0, 91, 323, 0, 0, 340, 463, 983];
const END_VALUES: [i32; 8] = [0, 118, 295, 0, 0, 318, 544, 997];

// By the number of squares that a piece can go to: 0, 1, 2 ... In the first row the middlegame, in the second the endgame
const KNIGHT_MOBILITY: [[i32; 9]; 2] = [[-18, -12, -8, -5, -1, 2, 7, 13, 15], [-50, -24, -10, 4, 13, 17, 17, 18, 19]];
const BISHOP_MOBILITY: [[i32; 14]; 2] = [
    [-26, -19, -15, -9, -5, -5, 1, 0, 1, 4, 3, 11, 15, 23],
    [-34, -22, -17, -14, -8, 3, 6, 9, 13, 15, 21, 20, 16, 14],
];
const ROOK_MOBILITY: [[i32; 15]; 2] = [
    [-23, -16, -12, -9, -7, -4, -8, -2, 4, 1, 4, 8, 11, 8, 18],
    [-60, -22, -21, -11, -5, -4, 9, 9, 8, 14, 20, 19, 23, 23, 21],
];
const QUEEN_MOBILITY: [[i32; 28]; 2] = [
    [-20, -14, -14, -14, -13, -11, -10, -8, -6, -4, 1, -2, -4, -2, 3, 6, 7, 4, 4, 8, 8, 12, 8, 20, 17, 23, 24, 26],
    [-105, -94, -85, -86, -77, -59, -47, -32, -33, -20, -25, 8, 20, 18, 17, 28, 32, 43, 49, 57, 53, 60, 63, 60, 79, 90, 103, 109],
];

// Pairs (middlegame, endgame)
type Pair = (i32, i32);
const BISHOP_PAIR: Pair = (21, 56);
const TEMPO: Pair = (15, 4);
//                     what a piece attacks: pawn, knight, king, bishop, rook, queen
const KNIGHT_ATTACKS: [Pair; 6] = [(-3, 7), (0, 0), (0, 0), (21, 20), (46, 12), (33, 14)];
const BISHOP_ATTACKS: [Pair; 6] = [(-1, 8), (8, 22), (0, 0), (0, 0), (31, 29), (41, 11)];
const ROOK_ATTACKS: [Pair; 6] = [(-4, 11), (0, 12), (0, 0), (6, 8), (0, 0), (49, 8)];
const QUEEN_ATTACKS: [Pair; 6] = [(0, 6), (1, -8), (0, 0), (-3, 12), (-7, 23), (0, 0)];
const THREATENED: Pair = (-42, -39); // a piece that a pawn attacks
const GUARDED: Pair = (7, 14); // a knight or bishop that a pawn protects
const ROOK_OPEN_FILE: Pair = (32, 0);
const ROOK_HALF_OPEN_FILE: Pair = (18, 5);
const ISOLATED: Pair = (-8, -7);
const DOUBLED: Pair = (-2, -24);
const BACKWARD: Pair = (-3, -7);
const CONNECTED: [Pair; 8] = [(0, 0), (3, -7), (5, 6), (8, 8), (15, 19), (51, 34), (110, 108), (0, 0)]; // by rank
const PASSED: [Pair; 8] = [(0, 0), (3, -1), (2, 0), (24, 26), (25, 58), (31, 87), (88, 104), (0, 0)];
const PASSED_FREE: [Pair; 8] = [(0, 0), (-9, 16), (-13, 14), (-18, 18), (6, 25), (19, 48), (69, 74), (0, 0)]; // nothing in front of it
const KING_NEAR_PASSED: [i32; 8] = [0, 0, 2, 5, 9, 12, 12, 0]; // endgame, for each step that our king is closer than theirs
const SHELTER: [i32; 8] = [-32, 1, -5, -13, -20, -10, -18, -26]; // middlegame: rank of the pawn in front of the king, 0: none
const STORM: [i32; 8] = [-16, 0, 6, -8, -15, -18, -17, 0]; // rank of the enemy pawn on that file
const ATTACK: [i32; 8] = [0, 0, 8, 0, 0, 7, 10, 11]; // danger for each square next to the king that a piece looks at

// -------------------------------------------------------------------------------------------------------------- the tables

fn pair(p: Pair) -> i32 {
    p.0 * 65536 + p.1
}
fn middlegame(score: i64) -> i64 {
    (score + 32768) >> 16
}
fn endgame(score: i64) -> i64 {
    ((score + 32768) & 65535) - 32768
}

/// King moves from one square to another
fn distance(a: i32, b: i32) -> i32 {
    ((a >> 4) - (b >> 4)).abs().max(((a & 15) - (b & 15)).abs())
}

/// Numbers that never change. Every position has them, as in the Cypra program.
struct Tables {
    straight: Vec<i32>,
    diagonal: Vec<i32>,
    around: Vec<i32>,
    knight: Vec<i32>,
    ways: Vec<Vec<i32>>,        // by kind
    squares: Vec<i32>,
    rights: Vec<i32>,           // what a move from or to a square leaves of the castling rights (1 K, 2 Q, 4 k, 8 q)
    step: Vec<i32>,             // step[b - a + 128]: the direction that leads from a to b, when both are on one line, else 0
    sight: Vec<i32>,            // sight[b - a + 128]: what sees b from a on an empty board: 6, 5, KNIGHT or 0
    keys: Vec<u64>,             // keys[piece << 8 | square]
    extra_keys: Vec<u64>,       // by castling rights, 16 + square of en passant, 511: Black to move
    values: Vec<i32>,
    phases: Vec<i32>,
    worth: Vec<i64>,            // worth[piece << 8 | square], and in the bits from 40 up what is left of the middlegame
    zone: Vec<i32>,             // zone[square - enemy king + 128]: 1 counts a square, 256 one next to the king
    mobility: Vec<i32>,         // mobility[kind << 5 | squares]
    attacks: Vec<i32>,          // attacks[kind << 3 | kind of the attacked piece]
    connected: Vec<i32>,
    passed: Vec<i32>,
    passed_free: Vec<i32>,
    king_near_passed: Vec<i32>,
    shelter: Vec<i32>,
    storm: Vec<i32>,
    attack: Vec<i32>,
}

impl Tables {
    fn new() -> Tables {
        let straight = vec![1, -1, 16, -16];
        let diagonal = vec![17, 15, -15, -17];
        let around: Vec<i32> = straight.iter().chain(&diagonal).copied().collect();
        let knight = vec![33, 31, 18, 14, -14, -18, -31, -33];
        let ways = vec![vec![], vec![], knight.clone(), around.clone(), vec![], diagonal.clone(), straight.clone(), around.clone()];
        let squares: Vec<i32> = (0..8).flat_map(|rank| (0..8).map(move |file| 64 + 16 * rank + file)).collect();
        let mut rights = vec![15; 256];
        for (corner, lost) in [(64, 2), (71, 1), (176, 8), (183, 4), (68, 3), (180, 12)] {
            rights[corner] = 15 - lost;
        }
        let mut step = vec![0; 257];
        for &d in &around {
            for n in 1..8 {
                step[(128 + n * d) as usize] = d;
            }
        }
        let mut sight = vec![0; 257];
        for n in 1..8 {
            for &d in &straight {
                sight[(128 + n * d) as usize] = 6;
            }
            for &d in &diagonal {
                sight[(128 + n * d) as usize] = 5;
            }
        }
        for &d in &knight {
            sight[(128 + d) as usize] = KNIGHT;
        }

        // Random numbers that identify a position: two 31-bit numbers of a multiplicative generator make one key.
        let mut seed: u64 = 20260917;
        let mut keys = vec![0u64; 32 * 256];
        let mut extra_keys = vec![0u64; 512];
        for i in 0..keys.len() + extra_keys.len() {
            seed = seed * 48271 % 2147483647;
            let high = seed;
            seed = seed * 48271 % 2147483647;
            if i < 512 {
                extra_keys[i] = high << 31 | seed;
            } else {
                keys[i - 512] = high << 31 | seed;
            }
        }

        let mut zone = vec![1; 257];
        for &d in &around {
            zone[(128 + d) as usize] += 256;
        }
        zone[128] += 256;

        let mut mobility = vec![0; 256];
        let rows: [(i32, &[i32], &[i32]); 4] = [
            (KNIGHT, &KNIGHT_MOBILITY[0], &KNIGHT_MOBILITY[1]),
            (BISHOP, &BISHOP_MOBILITY[0], &BISHOP_MOBILITY[1]),
            (ROOK, &ROOK_MOBILITY[0], &ROOK_MOBILITY[1]),
            (QUEEN, &QUEEN_MOBILITY[0], &QUEEN_MOBILITY[1]),
        ];
        for (kind, middle, end) in rows {
            for (n, (&m, &e)) in middle.iter().zip(end).enumerate() {
                mobility[(kind << 5) as usize | n] = pair((m, e));
            }
        }
        let mut attacks = vec![0; 64];
        for (i, victim) in [PAWN, KNIGHT, KING, BISHOP, ROOK, QUEEN].into_iter().enumerate() {
            attacks[(KNIGHT << 3 | victim) as usize] = pair(KNIGHT_ATTACKS[i]);
            attacks[(BISHOP << 3 | victim) as usize] = pair(BISHOP_ATTACKS[i]);
            attacks[(ROOK << 3 | victim) as usize] = pair(ROOK_ATTACKS[i]);
            attacks[(QUEEN << 3 | victim) as usize] = pair(QUEEN_ATTACKS[i]);
        }

        let mut tables = Tables {
            straight,
            diagonal,
            around,
            knight,
            ways,
            squares,
            rights,
            step,
            sight,
            keys,
            extra_keys,
            values: vec![0, MIDDLE_VALUES[1], MIDDLE_VALUES[2], 10000, 0, MIDDLE_VALUES[5], MIDDLE_VALUES[6], MIDDLE_VALUES[7]],
            phases: vec![0, 0, 1, 0, 0, 1, 2, 4],
            worth: vec![0; 32 * 256],
            zone,
            mobility,
            attacks,
            connected: CONNECTED.iter().map(|&p| pair(p)).collect(),
            passed: PASSED.iter().map(|&p| pair(p)).collect(),
            passed_free: PASSED_FREE.iter().map(|&p| pair(p)).collect(),
            king_near_passed: KING_NEAR_PASSED.to_vec(),
            shelter: SHELTER.iter().map(|n| n * 65536).collect(),
            storm: STORM.iter().map(|n| n * 65536).collect(),
            attack: ATTACK.to_vec(),
        };
        tables.put(PAWN, MIDDLE_VALUES[1], END_VALUES[1], &PAWN_SQUARES);
        tables.put(KNIGHT, MIDDLE_VALUES[2], END_VALUES[2], &KNIGHT_SQUARES);
        tables.put(BISHOP, MIDDLE_VALUES[5], END_VALUES[5], &BISHOP_SQUARES);
        tables.put(ROOK, MIDDLE_VALUES[6], END_VALUES[6], &ROOK_SQUARES);
        tables.put(QUEEN, MIDDLE_VALUES[7], END_VALUES[7], &QUEEN_SQUARES);
        tables.put(KING, 0, 0, &KING_SQUARES);
        tables
    }

    fn put(&mut self, kind: i32, middle: i32, end: i32, numbers: &[i32; 64]) {
        for &square in &self.squares {
            let rank = (square >> 4) - 4;
            let file = (square & 15).min(7 - (square & 15));
            let row = 8 * (7 - rank);
            let value = pair((middle + numbers[(row + file) as usize], end + numbers[(row + 4 + file) as usize])) as i64;
            let phase = (self.phases[kind as usize] as i64) << 40;
            self.worth[((WHITE | kind) << 8 | square) as usize] = phase + value;
            self.worth[((BLACK | kind) << 8 | square ^ 0xF0) as usize] = phase - value;
        }
    }
}

// -------------------------------------------------------------------------------------------------------------- the memory

/// What is known about a position (see Search::store)
#[derive(Clone, Copy, Default)]
struct Entry {
    key: u64,
    data: i64,
}

/// Pawn structure: score, passed pawns, files with pawns
#[derive(Clone, Copy, Default)]
struct PawnEntry {
    key: u64,
    score: i64,
    passed: u64,
    files: i64,
}

/// Score of evaluate()
#[derive(Clone, Copy, Default)]
struct ScoreEntry {
    key: u64,
    score: i64,
}

/// What the search keeps from one move to the next
struct Memory {
    mask: u64,
    table: Vec<Entry>,
    pawns: Vec<PawnEntry>,
    scores: Vec<ScoreEntry>,
    history: Vec<i32>, // success of quiet moves: history[piece << 8 | to]
    age: i64,
}

impl Memory {
    fn new(bits: u32) -> Memory {
        Memory {
            mask: (1 << bits) - 1,
            table: vec![Entry::default(); 1 << bits],
            pawns: vec![PawnEntry::default(); 1 << 12],
            scores: vec![ScoreEntry::default(); 1 << 14],
            history: vec![0; 32 * 256],
            age: 0,
        }
    }
}

// ------------------------------------------------------------------------------------------------------------ the position

/// What a move destroys, so that pop() can bring it back
struct Undo {
    m: i32,
    state: i32, // quiet << 12 | castling << 8 | ep
    pawn_key: u64,
    score: i64,
}

/// The board and the moves that led to it. push and pop change it in place.
struct Position {
    tables: Tables,
    board: [i32; 256],
    // The squares of the men of a colour are men[2 * colour], the king, to men[2 * colour + count[colour] - 1].
    // place[square] is the index of a man in this list.
    men: [i32; 48],
    count: [i32; 32],
    place: [i32; 256],
    pinned: [i32; 256], // only used by moves(), zero between the calls
    lifted: Vec<i32>,   // only used by pays()
    us: i32,            // side to move
    castling: i32,
    ep: i32,    // the square behind a pawn that can be taken en passant, or 0
    quiet: i32, // moves of both sides since a capture or a pawn move
    number: i32,
    key: u64,      // identifies the position (board, side, castling, en passant)
    pawn_key: u64, // the same for pawns and kings only
    score: i64,    // sum of Tables::worth
    past: Vec<Undo>,
    past_keys: Vec<u64>,
    memory: Option<Box<Memory>>, // what the search remembers from move to move
}

impl Position {
    fn new() -> Position {
        let tables = Tables::new();
        let mut board = [OFF; 256];
        for &square in &tables.squares {
            board[square as usize] = 0;
        }
        Position {
            tables,
            board,
            men: [0; 48],
            count: [0; 32],
            place: [0; 256],
            pinned: [0; 256],
            lifted: Vec::new(),
            us: WHITE,
            castling: 0,
            ep: 0,
            quiet: 0,
            number: 1,
            key: 0,
            pawn_key: 0,
            score: 0,
            past: Vec::new(),
            past_keys: Vec::new(),
            memory: None,
        }
    }

    fn put(&mut self, square: i32, piece: i32) {
        let colour = piece & 24;
        let mut index = 2 * colour + self.count[colour as usize];
        if piece & 7 == KING {
            // the king comes first
            let first = self.men[(2 * colour) as usize];
            if self.count[colour as usize] > 0 {
                self.men[index as usize] = first;
                self.place[first as usize] = index;
            }
            index = 2 * colour;
        }
        self.men[index as usize] = square;
        self.place[square as usize] = index;
        self.count[colour as usize] += 1;
        self.board[square as usize] = piece;
        let i = (piece << 8 | square) as usize;
        self.key ^= self.tables.keys[i];
        if piece & 7 == PAWN || piece & 7 == KING {
            self.pawn_key ^= self.tables.keys[i];
        }
        self.score += self.tables.worth[i];
    }

    // ---------------------------------------------------------------- attacks

    /// Does a piece of this colour look at the square?
    fn attacked(&self, square: i32, them: i32) -> bool {
        let board = &self.board;
        let want = them | 6;
        for &d in &self.tables.straight {
            let mut s = square + d;
            while board[s as usize] == 0 {
                s += d;
            }
            if board[s as usize] & want == want {
                return true;
            }
        }
        let want = them | 5;
        for &d in &self.tables.diagonal {
            let mut s = square + d;
            while board[s as usize] == 0 {
                s += d;
            }
            if board[s as usize] & want == want {
                return true;
            }
        }
        let want = them | KNIGHT;
        if self.tables.knight.iter().any(|&d| board[(square + d) as usize] == want) {
            return true;
        }
        let back = if them == WHITE { -16 } else { 16 };
        if board[(square + back - 1) as usize] == them | PAWN || board[(square + back + 1) as usize] == them | PAWN {
            return true;
        }
        distance(square, self.men[(2 * them) as usize]) == 1
    }

    fn in_check(&self) -> bool {
        self.attacked(self.men[(2 * self.us) as usize], self.us ^ 24)
    }

    /// The same after the move m, when only this move can have caused it
    fn in_check_after(&self, m: i32) -> bool {
        if m >> 24 >= EN_PASSANT {
            return self.in_check();
        }
        let board = &self.board;
        let tables = &self.tables;
        let them = self.us ^ 24;
        let king = self.men[(2 * self.us) as usize];
        let b = m >> 8 & 255;
        let sight = tables.sight[(b - king + 128) as usize];
        if sight == KNIGHT {
            if board[b as usize] == them | KNIGHT {
                return true;
            }
        } else if sight != 0 {
            if board[b as usize] == them | PAWN {
                if b - king == (if them == BLACK { 15 } else { -15 }) || b - king == (if them == BLACK { 17 } else { -17 }) {
                    return true;
                }
            } else if board[b as usize] & (them | sight) == them | sight {
                let d = tables.step[(b - king + 128) as usize];
                let mut s = king + d;
                while board[s as usize] == 0 {
                    s += d;
                }
                if s == b {
                    return true;
                }
            }
        }
        let a = m & 255; // does a piece behind the one that moved see the king now?
        let sight = tables.sight[(a - king + 128) as usize];
        if sight > KNIGHT {
            let d = tables.step[(a - king + 128) as usize];
            let mut s = king + d;
            while board[s as usize] == 0 {
                s += d;
            }
            return board[s as usize] & (them | sight) == them | sight;
        }
        false
    }

    /// Where is the least valuable piece of this colour that can take on the square? 0 when there is none.
    fn least(&self, square: i32, colour: i32) -> i32 {
        let board = &self.board;
        let back = if colour == WHITE { -16 } else { 16 };
        if board[(square + back - 1) as usize] == colour | PAWN {
            return square + back - 1;
        }
        if board[(square + back + 1) as usize] == colour | PAWN {
            return square + back + 1;
        }
        if let Some(&d) = self.tables.knight.iter().find(|&&d| board[(square + d) as usize] == colour | KNIGHT) {
            return square + d;
        }
        let mut queen = 0;
        for &d in &self.tables.diagonal {
            let mut s = square + d;
            while board[s as usize] == 0 {
                s += d;
            }
            if board[s as usize] == colour | BISHOP {
                return s;
            }
            if board[s as usize] == colour | QUEEN {
                queen = s;
            }
        }
        for &d in &self.tables.straight {
            let mut s = square + d;
            while board[s as usize] == 0 {
                s += d;
            }
            if board[s as usize] == colour | ROOK {
                return s;
            }
            if board[s as usize] == colour | QUEEN {
                queen = s;
            }
        }
        if queen != 0 {
            return queen;
        }
        let king = self.men[(2 * colour) as usize];
        if distance(square, king) == 1 {
            king
        } else {
            0
        }
    }

    /// Does a capture lose no material when both sides go on taking on that square, the cheapest piece first?
    fn pays(&mut self, m: i32) -> bool {
        let mut a = m & 255;
        let b = m >> 8 & 255;
        let mut gain = self.tables.values[(self.board[a as usize] & 7) as usize] - self.tables.values[(m >> 16 & 7) as usize];
        if gain <= 0 || m >> 21 > 0 {
            return true;
        }
        let mut side = self.us;
        let mut pays = true;
        loop {
            self.lifted.push(self.board[a as usize] << 8 | a); // what stood behind this piece can take now
            self.board[a as usize] = 0;
            side ^= 24;
            a = self.least(b, side);
            if a == 0 {
                break;
            }
            pays = !pays;
            gain = self.tables.values[(self.board[a as usize] & 7) as usize] - gain;
            if gain < i32::from(pays) {
                break;
            }
        }
        for &x in &self.lifted {
            self.board[(x & 255) as usize] = x >> 8;
        }
        self.lifted.clear();
        pays
    }

    // ---------------------------------------------------------------- moves

    /// Puts the legal moves into `out`; with `noisy` only captures and promotions to a queen.
    fn moves(&mut self, out: &mut Vec<i64>, noisy: bool) {
        out.clear();
        let us = self.us;
        let them = us ^ 24;
        let king = self.men[(2 * us) as usize];

        // From the king outwards: which enemy pieces give check, which of our pieces are pinned to a line?
        let mut checks = 0;
        let mut checker = 0;
        let mut pins = 0;
        for &d in &self.tables.around {
            let want = them | self.tables.sight[(d + 128) as usize];
            let mut s = king + d;
            while self.board[s as usize] == 0 {
                s += d;
            }
            if self.board[s as usize] & us != 0 {
                let shield = s;
                s += d;
                while self.board[s as usize] == 0 {
                    s += d;
                }
                if self.board[s as usize] & want == want {
                    self.pinned[shield as usize] = d;
                    pins += 1;
                }
            } else if self.board[s as usize] & want == want {
                checks += 1;
                checker = s;
            }
        }
        for &d in &self.tables.knight {
            if self.board[(king + d) as usize] == them | KNIGHT {
                checks += 1;
                checker = king + d;
            }
        }
        let up = if us == WHITE { 16 } else { -16 };
        for d in [up - 1, up + 1] {
            if self.board[(king + d) as usize] == them | PAWN {
                checks += 1;
                checker = king + d;
            }
        }

        if checks < 2 {
            let wall = us | OFF;
            let last = if us == WHITE { 176 } else { 64 }; // first square of the rank where pawns promote
            let home = if us == WHITE { 80 } else { 160 }; // and of the rank where they start
            let first = 2 * us;
            for i in first + 1..first + self.count[us as usize] {
                let a = self.men[i as usize];
                let kind = self.board[a as usize] & 7;
                let pin = self.pinned[a as usize];
                if kind == PAWN {
                    let b = a + up;
                    if self.board[b as usize] == 0 && (pin == 0 || pin == up || pin == -up) {
                        if b & 240 == last {
                            out.push((QUEEN << 21 | b << 8 | a) as i64);
                            if !noisy {
                                for into in [BISHOP, ROOK, KNIGHT] {
                                    out.push((into << 21 | b << 8 | a) as i64);
                                }
                            }
                        } else if !noisy {
                            out.push((b << 8 | a) as i64);
                            if a & 240 == home && self.board[(b + up) as usize] == 0 {
                                out.push((DOUBLE << 24 | (b + up) << 8 | a) as i64);
                            }
                        }
                    }
                    for d in [up - 1, up + 1] {
                        let b = a + d;
                        let target = self.board[b as usize];
                        if target & them != 0 && (pin == 0 || pin == d || pin == -d) {
                            if b & 240 == last {
                                out.push((QUEEN << 21 | target << 16 | b << 8 | a) as i64);
                                if !noisy {
                                    for into in [BISHOP, ROOK, KNIGHT] {
                                        out.push((into << 21 | target << 16 | b << 8 | a) as i64);
                                    }
                                }
                            } else {
                                out.push((target << 16 | b << 8 | a) as i64);
                            }
                        } else if b == self.ep && b > 0 && self.ep_legal(a) {
                            out.push((EN_PASSANT << 24 | (them | PAWN) << 16 | b << 8 | a) as i64);
                        }
                    }
                } else if kind == KNIGHT {
                    if pin == 0 {
                        for &d in &self.tables.knight {
                            let target = self.board[(a + d) as usize];
                            if target & them != 0 {
                                out.push((target << 16 | (a + d) << 8 | a) as i64);
                            } else if target == 0 && !noisy {
                                out.push(((a + d) << 8 | a) as i64);
                            }
                        }
                    }
                } else {
                    for &d in &self.tables.ways[kind as usize] {
                        if pin != 0 && pin != d && pin != -d {
                            continue;
                        }
                        let mut b = a + d;
                        while self.board[b as usize] == 0 {
                            if !noisy {
                                out.push((b << 8 | a) as i64);
                            }
                            b += d;
                        }
                        if self.board[b as usize] & wall == 0 {
                            out.push((self.board[b as usize] << 16 | b << 8 | a) as i64);
                        }
                    }
                }
            }
        }

        if pins > 0 {
            for &d in &self.tables.around {
                let mut s = king + d;
                while self.board[s as usize] == 0 {
                    s += d;
                }
                self.pinned[s as usize] = 0;
            }
        }

        if checks == 1 {
            // A capture of the piece that gives check, or a move between it and the king
            let step = &self.tables.step;
            let line = step[(checker - king + 128) as usize];
            let far = (checker - king).abs();
            out.retain(|&m| {
                let b = (m >> 8 & 255) as i32;
                b == checker
                    || m >> 24 == EN_PASSANT as i64
                    || line != 0 && step[(b - king + 128) as usize] == line && (b - king).abs() < far
            });
        }

        self.board[king as usize] = 0; // the king does not hide the squares behind it
        for &d in &self.tables.around {
            let b = king + d;
            let target = self.board[b as usize];
            if (target & them != 0 || target == 0 && !noisy) && !self.attacked(b, them) {
                out.push((target << 16 | b << 8 | king) as i64);
            }
        }
        self.board[king as usize] = us | KING;
        if checks == 0 && !noisy && self.castling & (if us == WHITE { 3 } else { 12 }) != 0 {
            let right = if us == WHITE { self.castling } else { self.castling >> 2 };
            if right & 1 != 0 && self.board[(king + 1) as usize] == 0 && self.board[(king + 2) as usize] == 0 {
                if !self.attacked(king + 1, them) && !self.attacked(king + 2, them) {
                    out.push((CASTLE << 24 | (king + 2) << 8 | king) as i64);
                }
            }
            if right & 2 != 0
                && self.board[(king - 1) as usize] == 0
                && self.board[(king - 2) as usize] == 0
                && self.board[(king - 3) as usize] == 0
            {
                if !self.attacked(king - 1, them) && !self.attacked(king - 2, them) {
                    out.push((CASTLE << 24 | (king - 2) << 8 | king) as i64);
                }
            }
        }
    }

    /// Can the pawn on square a take en passant? Two pawns leave their rank at once, so it is tried out.
    fn ep_legal(&mut self, a: i32) -> bool {
        let us = self.us;
        let victim = self.ep + if us == WHITE { -16 } else { 16 };
        let pawn = self.board[victim as usize];
        self.board[a as usize] = 0;
        self.board[victim as usize] = 0;
        self.board[self.ep as usize] = us | PAWN;
        let safe = !self.attacked(self.men[(2 * us) as usize], us ^ 24);
        self.board[a as usize] = us | PAWN;
        self.board[victim as usize] = pawn;
        self.board[self.ep as usize] = 0;
        safe
    }

    fn legal_moves(&mut self) -> Vec<i64> {
        let mut out = Vec::new();
        self.moves(&mut out, false);
        out
    }

    /// Plays a legal move
    fn push(&mut self, m: i32) {
        let us = self.us;
        let them = us ^ 24;
        let a = m & 255;
        let b = m >> 8 & 255;
        let taken = m >> 16 & 31;
        let special = m >> 24;
        let mut piece = self.board[a as usize];
        self.past.push(Undo { m, state: self.quiet << 12 | self.castling << 8 | self.ep, pawn_key: self.pawn_key, score: self.score });
        self.past_keys.push(self.key);
        let mut key = self.key ^ self.tables.extra_keys[511] ^ self.tables.extra_keys[self.castling as usize];
        if self.ep != 0 {
            key ^= self.tables.extra_keys[(16 + self.ep) as usize];
        }
        self.quiet += 1;

        if taken != 0 {
            let c = if special != EN_PASSANT {
                b
            } else if us == WHITE {
                b - 16
            } else {
                b + 16
            };
            // The last man of the list takes the free place, and leaves the number of this place for pop.
            let last = 2 * them + self.count[them as usize] - 1;
            let i = self.place[c as usize];
            let moved = self.men[last as usize];
            self.men[i as usize] = moved;
            self.place[moved as usize] = i;
            self.men[last as usize] = i;
            self.count[them as usize] -= 1;
            self.board[c as usize] = 0;
            let index = (taken << 8 | c) as usize;
            key ^= self.tables.keys[index];
            if taken & 7 == PAWN {
                self.pawn_key ^= self.tables.keys[index];
            }
            self.score -= self.tables.worth[index];
            self.quiet = 0;
        }

        let i = self.place[a as usize];
        self.men[i as usize] = b;
        self.place[b as usize] = i;
        self.board[a as usize] = 0;
        key ^= self.tables.keys[(piece << 8 | a) as usize];
        self.score -= self.tables.worth[(piece << 8 | a) as usize];
        let kind = piece & 7;
        if kind == PAWN || kind == KING {
            self.pawn_key ^= self.tables.keys[(piece << 8 | a) as usize];
        }
        let promoted = m >> 21 & 7;
        if promoted != 0 {
            piece = us | promoted;
        }
        self.board[b as usize] = piece;
        key ^= self.tables.keys[(piece << 8 | b) as usize];
        self.score += self.tables.worth[(piece << 8 | b) as usize];
        self.ep = 0;
        if kind == KING {
            self.pawn_key ^= self.tables.keys[(piece << 8 | b) as usize];
            if special == CASTLE {
                key ^= if b > a { self.move_rook(b + 1, b - 1) } else { self.move_rook(b - 2, b + 1) };
            }
        } else if kind == PAWN {
            self.quiet = 0;
            if promoted == 0 {
                self.pawn_key ^= self.tables.keys[(piece << 8 | b) as usize];
            }
        }
        self.castling &= self.tables.rights[a as usize] & self.tables.rights[b as usize];
        if us == BLACK {
            self.number += 1;
        }
        self.us = them;
        let pawn = them | PAWN;
        if special == DOUBLE && (self.board[(b - 1) as usize] == pawn || self.board[(b + 1) as usize] == pawn) {
            // En passant is part of the position only when the capture is legal.
            self.ep = (a + b) >> 1;
            if (self.board[(b - 1) as usize] == pawn && self.ep_legal(b - 1)) || (self.board[(b + 1) as usize] == pawn && self.ep_legal(b + 1)) {
                key ^= self.tables.extra_keys[(16 + self.ep) as usize];
            } else {
                self.ep = 0;
            }
        }
        self.key = key ^ self.tables.extra_keys[self.castling as usize];
    }

    /// Moves the rook when castling and returns the change of the key
    fn move_rook(&mut self, a: i32, b: i32) -> u64 {
        let rook = self.board[a as usize];
        let i = self.place[a as usize];
        self.men[i as usize] = b;
        self.place[b as usize] = i;
        self.board[a as usize] = 0;
        self.board[b as usize] = rook;
        self.score += self.tables.worth[(rook << 8 | b) as usize] - self.tables.worth[(rook << 8 | a) as usize];
        self.tables.keys[(rook << 8 | a) as usize] ^ self.tables.keys[(rook << 8 | b) as usize]
    }

    /// Takes back the last move
    fn pop(&mut self) {
        let them = self.us;
        let us = them ^ 24;
        self.us = us;
        self.key = self.past_keys.pop().expect("a move to take back");
        let undo = self.past.pop().expect("a move to take back");
        self.score = undo.score;
        self.pawn_key = undo.pawn_key;
        let m = undo.m;
        self.ep = undo.state & 255;
        self.castling = undo.state >> 8 & 15;
        self.quiet = undo.state >> 12;
        if us == BLACK {
            self.number -= 1;
        }
        let a = m & 255;
        let b = m >> 8 & 255;
        let taken = m >> 16 & 31;
        let special = m >> 24;
        let piece = if m >> 21 & 7 == 0 { self.board[b as usize] } else { us | PAWN };
        let i = self.place[b as usize];
        self.men[i as usize] = a;
        self.place[a as usize] = i;
        self.board[b as usize] = 0;
        self.board[a as usize] = piece;
        if taken != 0 {
            let c = if special != EN_PASSANT {
                b
            } else if us == WHITE {
                b - 16
            } else {
                b + 16
            };
            let last = 2 * them + self.count[them as usize];
            let i = self.men[last as usize];
            let moved = self.men[i as usize];
            self.men[last as usize] = moved;
            self.place[moved as usize] = last;
            self.men[i as usize] = c;
            self.place[c as usize] = i;
            self.count[them as usize] += 1;
            self.board[c as usize] = taken;
        } else if special == CASTLE {
            let (from, to) = if b > a { (b - 1, b + 1) } else { (b + 1, b - 2) }; // where the rook is, where it was
            let i = self.place[from as usize];
            self.men[i as usize] = to;
            self.place[to as usize] = i;
            self.board[to as usize] = self.board[from as usize];
            self.board[from as usize] = 0;
        }
    }

    /// Lets the other side move twice
    fn push_null(&mut self) {
        self.past.push(Undo { m: 0, state: self.quiet << 12 | self.castling << 8 | self.ep, pawn_key: 0, score: 0 });
        self.past_keys.push(self.key);
        self.key ^= self.tables.extra_keys[511];
        if self.ep != 0 {
            self.key ^= self.tables.extra_keys[(16 + self.ep) as usize];
        }
        self.ep = 0;
        self.quiet = 0; // no repetition reaches back over this move
        self.us ^= 24;
    }

    fn pop_null(&mut self) {
        let state = self.past.pop().expect("a null move to take back").state;
        self.key = self.past_keys.pop().expect("a null move to take back");
        self.ep = state & 255;
        self.quiet = state >> 12;
        self.us ^= 24;
    }

    /// Has the position been on the board at least so many times before?
    fn repeated(&self, mut times: i32) -> bool {
        let n = self.past_keys.len() as i32;
        let mut i = n - 4;
        while i > n - self.quiet - 1 {
            if i < 0 {
                break;
            }
            if self.past_keys[i as usize] == self.key {
                times -= 1;
                if times == 0 {
                    return true;
                }
            }
            i -= 2;
        }
        false
    }

    /// Has the side to move more than king and pawns?
    fn has_pieces(&self) -> bool {
        let first = 2 * self.us;
        (first + 1..first + self.count[self.us as usize]).any(|i| self.board[self.men[i as usize] as usize] & 7 != PAWN)
    }

    /// Is there too little left for a mate? King against king, one knight, or bishops on squares of one colour.
    fn bare(&self) -> bool {
        if self.count[WHITE as usize] + self.count[BLACK as usize] <= 3 {
            for i in [2 * WHITE + 1, 2 * BLACK + 1] {
                if i & 15 < self.count[(i >> 1) as usize] {
                    let kind = self.board[self.men[i as usize] as usize] & 7;
                    return kind == KNIGHT || kind == BISHOP;
                }
            }
            return true;
        }
        let mut shades = 0;
        for colour in [WHITE, BLACK] {
            for i in 2 * colour + 1..2 * colour + self.count[colour as usize] {
                let s = self.men[i as usize];
                if self.board[s as usize] & 7 != BISHOP {
                    return false;
                }
                shades |= 1 << ((s >> 4) + s & 1);
            }
        }
        shades != 3
    }
}

/// Number of ways to play `depth` moves: a test of the rules with known results
fn perft(pos: &mut Position, depth: i32) -> i64 {
    if depth <= 0 {
        return 1;
    }
    let moves = pos.legal_moves();
    if depth == 1 {
        return moves.len() as i64;
    }
    let mut total = 0;
    for m in moves {
        pos.push(m as i32);
        total += perft(pos, depth - 1);
        pos.pop();
    }
    total
}

// --------------------------------------------------------------------------------------------------------------- notation

fn square_name(square: i32) -> String {
    format!("{}{}", b"abcdefgh"[(square & 15) as usize] as char, (square >> 4) - 3)
}

/// The square with this name, or 0
fn parse_square(text: &str) -> i32 {
    let bytes = text.as_bytes();
    if bytes.len() != 2 {
        return 0;
    }
    match (b"abcdefgh".iter().position(|&c| c == bytes[0]), b"12345678".iter().position(|&c| c == bytes[1])) {
        (Some(file), Some(rank)) => 64 + 16 * rank as i32 + file as i32,
        _ => 0,
    }
}

fn parse_number(text: &str, name: &str) -> Result<i32, String> {
    if text.is_empty() || text.len() > 6 || !text.bytes().all(|c| c.is_ascii_digit()) {
        return Err(format!("the {name} is not a number: {text}"));
    }
    text.parse().map_err(|_| format!("the {name} is not a number: {text}"))
}

/// Reads a position in Forsyth-Edwards notation; the two numbers at the end may be missing.
fn parse_fen(fen: &str) -> Result<Position, String> {
    let parts: Vec<&str> = fen.split_whitespace().collect();
    if parts.len() != 4 && parts.len() != 6 {
        return Err(format!("a FEN has 4 or 6 fields, this one has {}", parts.len()));
    }
    let rows: Vec<&str> = parts[0].split('/').collect();
    if rows.len() != 8 {
        return Err(format!("the board has {} rows instead of 8", rows.len()));
    }
    let mut pos = Position::new();
    let mut kings = [0; 32];
    let mut pawns = [0; 32];
    for (i, row) in rows.iter().enumerate() {
        let square = 64 + 16 * (7 - i as i32);
        let mut file = 0;
        for c in row.chars() {
            if let Some(digit) = "12345678".find(c) {
                file += digit as i32 + 1;
                continue;
            }
            let kind = match LETTERS.iter().position(|&l| l as char == c.to_ascii_uppercase()) {
                Some(k) if k >= 1 && c != '.' => k as i32,
                _ => return Err(format!("unknown piece {c}")),
            };
            if file > 7 {
                return Err(format!("row {} has more than 8 squares", 8 - i));
            }
            let colour = if c as u32 == LETTERS[kind as usize] as u32 { WHITE } else { BLACK };
            if kind == KING {
                kings[colour as usize] += 1;
            }
            if kind == PAWN {
                pawns[colour as usize] += 1;
                if i == 0 || i == 7 {
                    return Err(format!("a pawn cannot stand on row {}", 8 - i));
                }
            }
            if pos.count[colour as usize] == 16 {
                return Err("a side has more than 16 pieces".to_string());
            }
            pos.put(square + file, colour | kind);
            file += 1;
        }
        if file != 8 {
            return Err(format!("row {} has {} squares instead of 8", 8 - i, file));
        }
    }
    for colour in [WHITE, BLACK] {
        let name = if colour == WHITE { "White" } else { "Black" };
        if kings[colour as usize] != 1 {
            return Err(format!("{name} has {} kings", kings[colour as usize]));
        }
        if pawns[colour as usize] > 8 {
            return Err(format!("{name} has {} pawns", pawns[colour as usize]));
        }
    }

    match parts[1] {
        "w" => {}
        "b" => {
            pos.us = BLACK;
            pos.key ^= pos.tables.extra_keys[511];
        }
        other => return Err(format!("the side to move is w or b, not {other}")),
    }
    if pos.attacked(pos.men[(2 * (pos.us ^ 24)) as usize], pos.us) {
        return Err("the side that has just moved is in check".to_string());
    }

    if parts[2] != "-" {
        for c in parts[2].chars() {
            let i = match "KQkq".find(c) {
                Some(i) if pos.castling >> i & 1 == 0 => i as i32,
                _ => return Err(format!("wrong castling rights {}", parts[2])),
            };
            pos.castling |= 1 << i;
            let row = if i < 2 { 64 } else { 176 };
            let colour = if i < 2 { WHITE } else { BLACK };
            if pos.board[(row + 4) as usize] != colour | KING || pos.board[(row + if i & 1 != 0 { 0 } else { 7 }) as usize] != colour | ROOK {
                return Err(format!("{c} is not possible, king or rook have moved"));
            }
        }
    }
    pos.key ^= pos.tables.extra_keys[pos.castling as usize];

    if parts[3] != "-" {
        let square = parse_square(parts[3]);
        let up = if pos.us == WHITE { 16 } else { -16 };
        if square == 0 || square & 240 != (if pos.us == WHITE { 144 } else { 96 }) {
            return Err(format!("wrong square {} for en passant", parts[3]));
        }
        if pos.board[square as usize] != 0 || pos.board[(square + up) as usize] != 0 || pos.board[(square - up) as usize] != (pos.us ^ 24) | PAWN {
            return Err(format!("no pawn has just passed {}", parts[3]));
        }
        pos.ep = square;
        let mut legal = false;
        for a in [square - up - 1, square - up + 1] {
            if pos.board[a as usize] == pos.us | PAWN && pos.ep_legal(a) {
                legal = true;
            }
        }
        if legal {
            pos.key ^= pos.tables.extra_keys[(16 + square) as usize];
        } else {
            pos.ep = 0;
        }
    }
    if parts.len() == 6 {
        pos.quiet = parse_number(parts[4], "half-move clock")?;
        pos.number = parse_number(parts[5], "number of the move")?.max(1);
    }
    Ok(pos)
}

fn move_uci(m: i32) -> String {
    let text = square_name(m & 255) + &square_name(m >> 8 & 255);
    match m >> 21 & 7 {
        0 => text,
        kind => text + &(LETTERS[kind as usize] as char).to_ascii_lowercase().to_string(),
    }
}

// ------------------------------------------------------------------------------------------------------------- evaluation

/// Pawn structure and the shelter of the kings. It rarely changes, so the result is kept in memory.pawns.
fn weigh_pawns(pos: &Position) -> PawnEntry {
    let tables = &pos.tables;
    let board = &pos.board;
    // For each colour and file (1 to 8) the pawn that is furthest back and the one that is furthest ahead, seen from its side
    let mut rear = [9; 40];
    let mut front = [0; 40];
    let mut files: i64 = 0;
    for colour in [WHITE, BLACK] {
        let turn = if colour == WHITE { 0 } else { 0xF0 };
        for i in 2 * colour + 1..2 * colour + pos.count[colour as usize] {
            let s = pos.men[i as usize];
            if board[s as usize] & 7 == PAWN {
                let rank = ((s ^ turn) >> 4) - 4;
                let file = (colour + (s & 15) + 1) as usize;
                rear[file] = rear[file].min(rank);
                front[file] = front[file].max(rank);
                files |= 1 << (file - 1); // bits 8 to 15 White, 16 to 23 Black
            }
        }
    }
    let mut total: i64 = 0;
    let mut passed: u64 = 0;
    for colour in [WHITE, BLACK] {
        let turn = if colour == WHITE { 0 } else { 0xF0 };
        let up = if colour == WHITE { 16 } else { -16 };
        let pawn = colour | PAWN;
        let enemy = colour ^ 24;
        let mut score: i64 = 0;
        for i in 2 * colour + 1..2 * colour + pos.count[colour as usize] {
            let s = pos.men[i as usize];
            if board[s as usize] != pawn {
                continue;
            }
            let rank = ((s ^ turn) >> 4) - 4;
            let file = (s & 15) + 1;
            let ours = (colour + file) as usize;
            let theirs = (enemy + file) as usize;
            if board[(s - 1) as usize] == pawn
                || board[(s + 1) as usize] == pawn
                || board[(s - up - 1) as usize] == pawn
                || board[(s - up + 1) as usize] == pawn
            {
                score += tables.connected[rank as usize] as i64;
            } else if rear[ours - 1] == 9 && rear[ours + 1] == 9 {
                score += pair(ISOLATED) as i64;
            } else if rear[ours - 1] > rank && rear[ours + 1] > rank {
                score += pair(BACKWARD) as i64;
            }
            if front[ours] > rank {
                score += pair(DOUBLED) as i64;
            } else if rear[theirs - 1] >= 7 - rank && rear[theirs] >= 7 - rank && rear[theirs + 1] >= 7 - rank {
                score += tables.passed[rank as usize] as i64;
                if passed < 1 << 48 {
                    passed = passed << 8 | s as u64;
                }
            }
        }
        let king = pos.men[(2 * colour) as usize];
        let middle = ((king & 15) + 1).clamp(2, 7);
        for file in middle - 1..middle + 2 {
            let ahead = front[(enemy + file) as usize];
            score += (tables.shelter[(rear[(colour + file) as usize] % 9) as usize] + tables.storm[if ahead != 0 { (7 - ahead) as usize } else { 0 }]) as i64;
        }
        total += if colour == WHITE { score } else { -score };
    }
    PawnEntry { key: pos.pawn_key, score: total, passed, files }
}

/// How good is the position for the side to move, in hundredths of a pawn, without looking ahead? When the material alone puts
/// the score far below alpha or above beta, the details do not matter and are left out.
fn evaluate(pos: &Position, memory: &mut Memory, alpha: i32, beta: i32) -> i32 {
    let slot = (pos.key & 16383) as usize;
    if memory.scores[slot].key == pos.key {
        return memory.scores[slot].score as i32;
    }
    let tables = &pos.tables;
    let board = &pos.board;
    let men = &pos.men;
    let index = (pos.pawn_key & 4095) as usize;
    if memory.pawns[index].key != pos.pawn_key {
        memory.pawns[index] = weigh_pawns(pos);
    }
    let entry = memory.pawns[index];
    let files = entry.files;
    let packed = pos.score + HALF;
    let phase = (packed >> 40).min(24); // 24 with all pieces on the board, 0 with none
    let mut score = entry.score + packed % (2 * HALF) - HALF;
    let mut rough = (middlegame(score) * phase + endgame(score) * (24 - phase)).div_euclid(24);
    if pos.us == BLACK {
        rough = -rough;
    }
    if rough > (beta + 300) as i64 || rough < (alpha - 300) as i64 {
        return rough as i32;
    }

    for colour in [WHITE, BLACK] {
        let enemy = colour ^ 24;
        let offset = 128 - men[(2 * enemy) as usize];
        let up = if colour == WHITE { 16 } else { -16 };
        let guard = enemy | PAWN;
        let mut side: i64 = 0;
        let mut danger = 0;
        let mut attackers = 0;
        let mut bishops = 0;
        for i in 2 * colour + 1..2 * colour + pos.count[colour as usize] {
            let s = men[i as usize];
            let kind = board[s as usize] & 7;
            if kind == PAWN {
                continue;
            }
            let mut seen = 0;
            if kind == KNIGHT {
                for &d in &tables.knight {
                    let t = s + d;
                    if board[t as usize] & (colour | OFF) == 0 {
                        if board[t as usize] != 0 {
                            side += tables.attacks[(KNIGHT << 3 | board[t as usize] & 7) as usize] as i64;
                        }
                        if board[(t + up - 1) as usize] != guard && board[(t + up + 1) as usize] != guard {
                            seen += tables.zone[(t + offset) as usize];
                        }
                    }
                }
            } else {
                for &d in &tables.ways[kind as usize] {
                    let mut t = s + d;
                    while board[t as usize] == 0 {
                        seen += tables.zone[(t + offset) as usize];
                        t += d;
                    }
                    if board[t as usize] & enemy != 0 {
                        seen += tables.zone[(t + offset) as usize];
                        side += tables.attacks[(kind << 3 | board[t as usize] & 7) as usize] as i64;
                    }
                }
                if kind == ROOK {
                    if files >> (colour + (s & 15)) & 1 == 0 {
                        side += if files >> (enemy + (s & 15)) & 1 != 0 { pair(ROOK_HALF_OPEN_FILE) } else { pair(ROOK_OPEN_FILE) } as i64;
                    }
                } else if kind == BISHOP {
                    bishops += 1;
                }
            }
            if board[(s + up - 1) as usize] == guard || board[(s + up + 1) as usize] == guard {
                side += pair(THREATENED) as i64;
            }
            if kind < ROOK && (board[(s - up - 1) as usize] == colour | PAWN || board[(s - up + 1) as usize] == colour | PAWN) {
                side += pair(GUARDED) as i64;
            }
            side += tables.mobility[(kind << 5 | seen & 31) as usize] as i64;
            if seen > 255 {
                attackers += 1;
                danger += (seen >> 8) * tables.attack[kind as usize];
            }
        }
        if bishops > 1 {
            side += pair(BISHOP_PAIR) as i64;
        }
        if attackers > 1 {
            side += ((danger * danger / 40).min(400) as i64) << 16;
        }
        score += if colour == WHITE { side } else { -side };
    }

    let mut passed = entry.passed;
    while passed != 0 {
        let s = (passed & 255) as i32;
        passed >>= 8;
        let colour = board[s as usize] & 24;
        let up = if colour == WHITE { 16 } else { -16 };
        let rank = if colour == WHITE { (s >> 4) - 4 } else { 11 - (s >> 4) };
        let closer = distance(men[(2 * (colour ^ 24)) as usize], s + up) - distance(men[(2 * colour) as usize], s + up);
        let mut bonus = (closer * tables.king_near_passed[rank as usize] * 2) as i64;
        if board[(s + up) as usize] == 0 {
            bonus += tables.passed_free[rank as usize] as i64;
        }
        score += if colour == WHITE { bonus } else { -bonus };
    }

    if pos.us == BLACK {
        score = -score;
    }
    score += pair(TEMPO) as i64;
    let mut middle = middlegame(score);
    let mut end = endgame(score);
    let strong = if end > 0 { pos.us } else { pos.us ^ 24 };
    if files >> strong & 255 == 0 {
        if pos.count[(strong ^ 24) as usize] == 1 {
            // drive a lone king to the edge, with the help of our own
            let loser = men[(2 * (strong ^ 24)) as usize];
            let help = 12 * ((loser >> 4) * 2 - 15).abs().max(((loser & 15) * 2 - 7).abs()) - 8 * distance(loser, men[(2 * strong) as usize]);
            end += if end > 0 { help as i64 } else { -help as i64 };
        } else if end.abs() < 400 {
            // without pawns, less than a rook rarely wins
            end /= 4;
            middle /= 4;
        }
    }
    let result = (middle * phase + end * (24 - phase)).div_euclid(24);
    memory.scores[slot] = ScoreEntry { key: pos.key, score: result };
    result as i32
}

// ----------------------------------------------------------------------------------------------------------------- search

const MOVE: i64 = 0x7FFFFFF; // the bits of a move
const UPPER: i64 = 1; // what the table knows about a score: it is at most, at least or exactly this
const LOWER: i64 = 2;
const EXACT: i64 = 3;
const UNKNOWN: i32 = 1 << 20;

// The order in which moves are tried: what the table says, captures, killers, other moves (by their history, at most 2**14 up
// or down), and at last the captures that lose material
const FIRST: i64 = 1 << 28;
const CAPTURE: i64 = 1 << 26;
const KILLER: i64 = 1 << 25;
const QUIET: i64 = 1 << 24;
const LOSING: i64 = 1 << 20;

#[derive(Default)]
struct SearchResult {
    best_move: Option<i32>, // None when there is no legal move
    score: i32,             // hundredths of a pawn, for the side to move
    mate: i32,              // moves until mate, negative when the side to move is mated, 0: none seen
    depth: i32,             // completed depth
    nodes: i64,
    ms: i64,
    pv: Vec<i32>, // the expected moves, the first one is `best_move`
}

/// Takes the largest number out of the list; the last one moves to its place
fn take_best(moves: &mut Vec<i64>) -> i64 {
    let mut at = 0;
    for i in 1..moves.len() {
        if moves[i] > moves[at] {
            at = i;
        }
    }
    moves.swap_remove(at)
}

/// Principal variation search with a table of known positions, iterated with growing depth
struct Search<'a> {
    pos: &'a mut Position,
    memory: &'a mut Memory,
    deadline: Option<Instant>,
    stopped: bool,
    nodes: i64,
    best_move: i32, // best move at the root so far, and its score
    score: i32,
    killers: Vec<i32>,       // two quiet moves for each ply that refuted the move before
    statics: Vec<i32>,       // evaluation of the positions on the way
    lists: Vec<Vec<i64>>,    // the moves of each ply
    tried: Vec<Vec<i32>>,    // the quiet moves that each ply has tried
    lines: Vec<Vec<i32>>,    // expected moves from each ply on
    reductions: Vec<i32>,    // how much less deep to look at the later moves: about log(depth) * log(number of the move) / 2
}

impl<'a> Search<'a> {
    fn new(pos: &'a mut Position, memory: &'a mut Memory, deadline: Option<Instant>) -> Search<'a> {
        let mut reductions = vec![0; 64 * 64];
        let mut a = 0.0;
        for depth in 1..64 {
            a += 1.0 / depth as f64;
            let mut b = 0.0;
            for n in 1..64 {
                b += 1.0 / n as f64;
                reductions[depth << 6 | n] = (0.4 + (a - 0.58) * (b - 0.58) / 2.2) as i32;
            }
        }
        Search {
            pos,
            memory,
            deadline,
            stopped: false,
            nodes: 0,
            best_move: 0,
            score: 0,
            killers: vec![0; 2 * MAX_PLY + 4],
            statics: vec![0; MAX_PLY + 4],
            lists: vec![Vec::new(); MAX_PLY + 2],
            tried: vec![Vec::new(); MAX_PLY + 2],
            lines: vec![Vec::new(); MAX_PLY + 2],
            reductions,
        }
    }

    fn tick(&mut self) {
        self.nodes += 1;
        if self.nodes & 127 == 0 {
            if let Some(deadline) = self.deadline {
                if Instant::now() >= deadline {
                    self.stopped = true;
                }
            }
        }
    }

    /// Adds to each move, in the bits from 28 up, how promising it is. The loops that try the moves find out which captures
    /// lose material, only when it is their turn.
    fn order(&self, moves: &mut [i64], known: i32, ply: usize) {
        let board = &self.pos.board;
        let values = &self.pos.tables.values;
        let history = &self.memory.history;
        let first = self.killers[2 * ply];
        let second = self.killers[2 * ply + 1];
        for item in moves.iter_mut() {
            let m = *item as i32;
            let rank = if m == known {
                FIRST
            } else if m >> 16 & 255 != 0 {
                // captures and promotions: the most valuable victim first
                CAPTURE + (values[(m >> 16 & 7) as usize] * 8 - (board[(m & 255) as usize] & 7) + values[(m >> 21 & 7) as usize] * 8) as i64
            } else if m == first {
                KILLER + 1
            } else if m == second {
                KILLER
            } else {
                QUIET + history[(board[(m & 255) as usize] << 8 | m >> 8 & 255) as usize] as i64
            };
            *item = rank << 28 | m as i64;
        }
    }

    /// Follows captures until the position is quiet, so that no score is taken in the middle of an exchange
    fn quiesce(&mut self, mut alpha: i32, beta: i32, ply: usize, checked: bool) -> i32 {
        self.tick();
        if self.stopped {
            return 0;
        }
        self.lines[ply].clear();
        if ply >= MAX_PLY {
            return evaluate(self.pos, self.memory, -MATE, MATE);
        }
        let entry = self.memory.table[(self.pos.key & self.memory.mask) as usize];
        let mut known = 0;
        if entry.key == self.pos.key {
            let score = Search::settled(entry.data, alpha, beta, ply);
            if score != UNKNOWN {
                return score;
            }
            known = (entry.data & MOVE) as i32;
        }
        let mut best = ply as i32 - MATE;
        let mut bound = UPPER;
        if !checked {
            best = evaluate(self.pos, self.memory, alpha, beta);
            if best >= beta {
                return best;
            }
            if best > alpha {
                alpha = best;
                bound = EXACT;
            }
        }
        let margin = best + 180;
        let mut moves = std::mem::take(&mut self.lists[ply]);
        self.pos.moves(&mut moves, !checked);
        self.order(&mut moves, known, ply);
        let mut stopped = false;
        while !moves.is_empty() {
            let top = take_best(&mut moves);
            let m = (top & MOVE) as i32;
            if !checked {
                let values = &self.pos.tables.values;
                if margin + values[(m >> 16 & 7) as usize] + values[(m >> 21 & 7) as usize] <= alpha || !self.pos.pays(m) {
                    continue;
                }
            }
            self.pos.push(m);
            let gives = self.pos.in_check_after(m);
            let score = -self.quiesce(-beta, -alpha, ply + 1, gives);
            self.pos.pop();
            if self.stopped {
                stopped = true;
                break;
            }
            if score > best {
                best = score;
                if score > alpha {
                    alpha = score;
                    bound = EXACT;
                    known = m;
                    if score >= beta {
                        bound = LOWER;
                        break;
                    }
                }
            }
        }
        self.lists[ply] = moves;
        if stopped {
            return 0;
        }
        self.store(best, bound, 0, known, ply);
        best
    }

    /// The score of the position for the side to move, looking `depth` moves ahead. Right when it lies between alpha and beta,
    /// otherwise only a bound.
    fn negamax(&mut self, mut depth: i32, mut alpha: i32, mut beta: i32, ply: usize, checked: bool, null: bool) -> i32 {
        if ply > 0 && (self.pos.repeated(1) || self.pos.quiet >= 100 && !checked || self.pos.bare()) {
            self.lines[ply].clear();
            return 0;
        }
        if checked {
            depth += 1;
        }
        if depth <= 0 {
            return self.quiesce(alpha, beta, ply, checked);
        }
        self.tick();
        if self.stopped {
            return 0;
        }
        self.lines[ply].clear();
        if ply >= MAX_PLY {
            return evaluate(self.pos, self.memory, -MATE, MATE);
        }
        let p = ply as i32;
        alpha = alpha.max(p - MATE); // a shorter mate is known already
        beta = beta.min(MATE - p - 1);
        if alpha >= beta {
            return alpha;
        }
        let wide = beta - alpha > 1;

        let mut known = if ply == 0 { self.best_move } else { 0 };
        let entry = self.memory.table[(self.pos.key & self.memory.mask) as usize];
        if entry.key == self.pos.key {
            let data = entry.data;
            if ply > 0 {
                known = (data & MOVE) as i32;
            }
            if !wide && data >> 43 & 127 >= depth as i64 {
                let score = Search::settled(data, alpha, beta, ply);
                if score != UNKNOWN {
                    return score;
                }
            }
        }

        let fixed = if checked { -MATE } else { evaluate(self.pos, self.memory, -MATE, MATE) };
        self.statics[ply + 2] = fixed;
        let better = i32::from(fixed > self.statics[ply] && !checked); // than at our last move: the plan works
        if !wide && !checked && beta.abs() < MATED {
            if depth <= 7 && fixed - 75 * depth + 50 * better >= beta {
                return fixed; // so good that a quiet move will do
            }
            if null && depth >= 3 && fixed >= beta && self.pos.has_pieces() {
                // If we are still better after passing, a real move will be better as well.
                self.pos.push_null();
                let score = -self.negamax(depth - 4 - depth / 5 - ((fixed - beta) / 200).min(2), -beta, 1 - beta, ply + 1, false, false);
                self.pos.pop_null();
                if self.stopped {
                    return 0;
                }
                if score >= beta {
                    return score.min(MATED);
                }
            }
        }
        if known == 0 && depth >= 4 {
            depth -= 1; // nothing known: a cheaper look first
        }

        let mut moves = std::mem::take(&mut self.lists[ply]);
        let mut tried = std::mem::take(&mut self.tried[ply]);
        moves.clear();
        tried.clear();
        let mut more = true; // are there moves that are not in the list yet?
        if known != 0 {
            moves.push(FIRST << 28 | known as i64); // it is often good enough, then the others are not needed
        }
        let mut best = -MATE;
        let mut choice = 0;
        let mut bound = UPPER;
        let mut count = 0;
        let early: Option<i32> = loop {
            if moves.is_empty() {
                if !more {
                    break None;
                }
                more = false;
                self.pos.moves(&mut moves, false);
                if moves.is_empty() {
                    break Some(if checked { p - MATE } else { 0 });
                }
                if known != 0 {
                    if let Some(i) = moves.iter().position(|&x| x == known as i64) {
                        moves.remove(i);
                    }
                }
                self.order(&mut moves, 0, ply);
                continue;
            }
            let top = take_best(&mut moves);
            let m = (top & MOVE) as i32;
            let rank = top >> 28;
            if (CAPTURE..FIRST).contains(&rank) && !self.pos.pays(m) {
                moves.push(top - ((CAPTURE - LOSING) << 28)); // the last ones to try
                continue;
            }
            count += 1;
            let quiet = m >> 16 & 255 == 0;
            if best > -MATED && !checked && !wide {
                if quiet {
                    if depth <= 6 && count > (4 + 2 * depth * depth) * (1 + better) {
                        continue;
                    }
                    if depth <= 6 && fixed + 90 + 80 * depth <= alpha {
                        continue;
                    }
                } else if depth <= 4 && rank < KILLER {
                    continue; // loses material
                }
            }
            self.pos.push(m);
            let gives = self.pos.in_check_after(m);
            let score = if count == 1 {
                -self.negamax(depth - 1, -beta, -alpha, ply + 1, gives, true)
            } else {
                let mut less = 0;
                if depth >= 3 && count > 3 && rank < CAPTURE && !checked {
                    less = self.reductions[(depth.min(63) << 6 | count.min(63)) as usize];
                    if wide || gives {
                        less -= 1;
                    }
                    if better == 0 {
                        less += 1;
                    }
                    if rank >= KILLER {
                        less -= 1;
                    } else if quiet {
                        less -= (rank - QUIET).div_euclid(6000) as i32;
                    }
                    less = less.max(0).min(depth - 2);
                }
                let mut score = -self.negamax(depth - 1 - less, -alpha - 1, -alpha, ply + 1, gives, true);
                if score > alpha && less > 0 {
                    score = -self.negamax(depth - 1, -alpha - 1, -alpha, ply + 1, gives, true);
                }
                if score > alpha && score < beta {
                    score = -self.negamax(depth - 1, -beta, -alpha, ply + 1, gives, true);
                }
                score
            };
            self.pos.pop();
            if self.stopped {
                break Some(0);
            }
            if score > best {
                best = score;
                if score > alpha {
                    alpha = score;
                    choice = m;
                    bound = EXACT;
                    let (head, tail) = self.lines.split_at_mut(ply + 1);
                    let line = &mut head[ply];
                    line.clear();
                    line.push(m);
                    line.extend_from_slice(&tail[0]);
                    if ply == 0 {
                        self.best_move = m;
                        self.score = score;
                    }
                    if score >= beta {
                        bound = LOWER;
                        if quiet {
                            self.reward(m, &tried, depth, ply);
                        }
                        break None;
                    }
                }
            }
            if quiet {
                tried.push(m);
            }
        };
        self.lists[ply] = moves;
        self.tried[ply] = tried;
        if let Some(score) = early {
            return score;
        }
        self.store(best, bound, depth, if choice != 0 { choice } else { known }, ply);
        best
    }

    /// The score in an entry of the table when it answers the question of the search, else UNKNOWN
    fn settled(data: i64, alpha: i32, beta: i32, ply: usize) -> i32 {
        let mut score = (data >> 27 & 65535) as i32 - 32768;
        if score > MATED {
            score -= ply as i32; // the table counts the moves to mate from the position, the search from the root
        } else if score < -MATED {
            score += ply as i32;
        }
        let bound = data >> 50 & 3;
        if bound == EXACT || bound == LOWER && score >= beta || bound == UPPER && score <= alpha {
            score
        } else {
            UNKNOWN
        }
    }

    /// Remembers what was found out: age << 52 | bound << 50 | depth << 43 | score << 27 | best move
    fn store(&mut self, mut score: i32, bound: i64, depth: i32, m: i32, ply: usize) {
        let key = self.pos.key;
        let age = self.memory.age;
        let entry = &mut self.memory.table[(key & self.memory.mask) as usize];
        let old = entry.data;
        if entry.key == key || old >> 52 != age || depth as i64 + 3 >= old >> 43 & 127 {
            if score > MATED {
                score += ply as i32;
            } else if score < -MATED {
                score -= ply as i32;
            }
            entry.key = key;
            entry.data = age << 52 | bound << 50 | (depth as i64) << 43 | ((score + 32768) as i64) << 27 | m as i64;
        }
    }

    /// A quiet move refuted the last one: try it earlier next time, and those that came before it later.
    fn reward(&mut self, m: i32, tried: &[i32], depth: i32, ply: usize) {
        if self.killers[2 * ply] != m {
            self.killers[2 * ply + 1] = self.killers[2 * ply];
            self.killers[2 * ply] = m;
        }
        let board = &self.pos.board;
        let history = &mut self.memory.history;
        let bonus = (depth * depth * 16).min(1600);
        let i = (board[(m & 255) as usize] << 8 | m >> 8 & 255) as usize;
        history[i] += bonus - (history[i] * bonus).div_euclid(16384);
        for &t in tried {
            let i = (board[(t & 255) as usize] << 8 | t >> 8 & 255) as usize;
            history[i] -= bonus + (history[i] * bonus).div_euclid(16384);
        }
    }

    /// Looks deeper and deeper until the time is over. Returns the depth that was completed.
    fn run(&mut self, max_depth: i32) -> i32 {
        let checked = self.pos.in_check();
        let mut done = 0;
        let mut pv: Vec<i32> = Vec::new();
        for depth in 1..=max_depth {
            // The score will be close to the last one. If it is outside of the window, look again with a wider one.
            let mut width = 25;
            let mut low = if depth < 5 { -MATE } else { self.score - width };
            let mut high = if depth < 5 { MATE } else { self.score + width };
            let mut score;
            loop {
                score = self.negamax(depth, low, high, 0, checked, false);
                if self.stopped {
                    break;
                }
                width *= 4;
                if score <= low {
                    low = (score - width).max(-MATE);
                } else if score >= high {
                    high = (score + width).min(MATE);
                } else {
                    break;
                }
            }
            if self.lines[0].first() == Some(&self.best_move) {
                pv = self.lines[0].clone();
            }
            if self.stopped {
                break;
            }
            done = depth;
            self.score = score;
            if score.abs() > MATED && depth > MATE - score.abs() {
                break; // the shortest mate is found
            }
        }
        self.lines[0] = if pv.first() == Some(&self.best_move) { pv } else { vec![self.best_move] };
        done
    }
}

/// Finds a good move in at most max_ms milliseconds; 0 means without a clock, only limited by max_depth, and then the result
/// depends on nothing else.
fn search(pos: &mut Position, max_ms: i64, max_depth: i32) -> SearchResult {
    let start = Instant::now();
    let mut result = SearchResult::default();
    let legal = pos.legal_moves();
    if legal.is_empty() {
        if pos.in_check() {
            result.score = -MATE;
        }
        return result;
    }
    let mut memory = match pos.memory.take() {
        Some(memory) if max_ms > 0 => memory,
        // without a clock, start from nothing to get equal results
        _ => Box::new(Memory::new(if max_ms >= 1000 || max_ms <= 0 && max_depth > 7 { 20 } else { 17 })),
    };
    memory.age = (memory.age + 1) % 64;
    for h in memory.history.iter_mut() {
        *h = h.div_euclid(8);
    }
    let deadline = if max_ms > 0 { Some(start + Duration::from_millis(max_ms as u64)) } else { None };
    let mut s = Search::new(pos, &mut memory, deadline);
    s.best_move = legal[0] as i32;
    s.lines[0] = vec![legal[0] as i32];
    let mut max_depth = max_depth.max(1).min(MAX_PLY as i32 - 10);
    if legal.len() == 1 && max_ms > 0 {
        max_depth = max_depth.min(6); // nothing to think about
    }
    result.depth = s.run(max_depth);
    result.best_move = Some(s.best_move);
    result.score = s.score;
    if s.score > MATED {
        result.mate = (MATE - s.score + 1) / 2;
    } else if s.score < -MATED {
        result.mate = -((MATE + s.score) / 2);
    }
    result.nodes = s.nodes;
    result.pv = std::mem::take(&mut s.lines[0]);
    pos.memory = Some(memory);
    result.ms = start.elapsed().as_millis() as i64;
    result
}

// -------------------------------------------------------------------------------------------------------------- benchmark
// Searches without a clock, to a fixed depth: the result depends on nothing else, so every language must visit exactly the same
// positions. Then perft, which counts all sequences of moves: the rules, push and pop.

const FENS: [&str; 7] = [
    START,
    "r3k2r/p1ppqpb1/bn2pnp1/3PN3/1p2P3/2N2Q1p/PPPBBPPP/R3K2R w KQkq - 0 1",
    "8/2p5/3p4/KP5r/1R3p1k/8/4P1P1/8 w - - 0 1",
    "r1bq1rk1/pp2ppbp/2np1np1/8/3NP3/2N1BP2/PPPQ2PP/R3KB1R w KQ - 3 9",
    "2rq1rk1/pp1bppbp/3p1np1/8/3NP3/1BN1BP2/PPPQ2PP/2KR3R b - - 8 12",
    "8/8/1p1k2p1/p1p2p1p/P1P2P1P/1P1K2P1/8/8 w - - 0 1",
    "r2q1rk1/1b2bppp/p1n1pn2/1p6/3P4/1BN2N2/PP2QPPP/R1BR2K1 w - - 0 13",
];
const DEPTH: i32 = 11;
const PERFT: [(&str, i32); 2] = [(START, 5), (FENS[1], 4)];

fn main() {
    let mut total = 0;
    for fen in FENS {
        let mut pos = parse_fen(fen).expect("a FEN of the benchmark");
        let r = search(&mut pos, 0, DEPTH);
        total += r.nodes;
        println!("{} {} {} {}", move_uci(r.best_move.expect("a legal move")), r.score, r.depth, r.nodes);
    }
    println!("{total} positions searched");
    for (fen, depth) in PERFT {
        let mut pos = parse_fen(fen).expect("a FEN of the benchmark");
        println!("perft {} {}", depth, perft(&mut pos, depth));
    }
}
