// The chess benchmark of main.cyp in ordinary modern C++: the same engine (rules, evaluation, search) translated function by function,
// as one would write it at work: classes, std::vector and std::array, std::optional, exceptions. Nothing is tuned: no templates per
// colour or kind of piece, no fixed-size move lists, no prefetching, the table is allocated anew for every search (see optimized.cpp).
//
// THE BOARD is 16 x 16 with the 8 x 8 squares in the middle and OFF around them. square = 64 + 16 * rank + file, a1 = 64.
// A PIECE is kind + colour; a kind has bit 4 when it slides, with bit 1 for diagonals and bit 2 for straight lines.
// A MOVE is from | to << 8 | captured piece << 16 | kind after promotion << 21 | special << 24.
// A SCORE of the evaluation is middlegame * 2**16 + endgame.
#include <algorithm>
#include <array>
#include <cctype>
#include <chrono>
#include <cstdint>
#include <cstdlib>
#include <iostream>
#include <memory>
#include <optional>
#include <sstream>
#include <stdexcept>
#include <string>
#include <utility>
#include <vector>

namespace {

const std::string START = "rnbqkbnr/pppppppp/8/8/8/8/PPPPPPPP/RNBQKBNR w KQkq - 0 1";

constexpr int PAWN = 1, KNIGHT = 2, KING = 3, BISHOP = 5, ROOK = 6, QUEEN = 7;
constexpr int WHITE = 8, BLACK = 16, OFF = 32;
const std::string LETTERS = " PNK.BRQ";                // LETTERS[kind]
constexpr int DOUBLE = 1, EN_PASSANT = 2, CASTLE = 3;  // special moves

constexpr int MATE = 30000;                            // the score of being mated is ply - MATE
constexpr int MATED = 29000;                           // anything beyond this is a forced mate
constexpr int MAX_PLY = 100;
constexpr int64_t HALF = int64_t{1} << 39;             // Position::score holds the sum of the weights below bit 40

// Python's a // b: rounds down
int64_t floor_div(int64_t a, int64_t b) {
    int64_t q = a / b;
    return (a % b != 0 && (a < 0) != (b < 0)) ? q - 1 : q;
}

// ------------------------------------------------------------------------------------------------------------------ weights
// Value of a piece on each square, for the files a to d (the others mirror them), from the eighth rank down to the first.
// On the left the middlegame, on the right the endgame, without the value of the piece itself.
using SquareTable = std::array<int, 64>;
const SquareTable PAWN_SQUARES = {
      0,   0,   0,   0,      0,   0,   0,   0,
      1,  50,  62,  65,     73,  45,  23,  55,
     -4,   8,  32,  28,     21,  22,  -2,  -1,
    -24,  -6, -12,   7,     -6,  -3, -25, -25,
    -28, -17, -14,   4,    -12, -13, -24, -26,
    -26,  -6, -21, -15,    -15, -21, -18, -20,
    -32,  -4, -23, -29,     -7,  -8,  -6,  -7,
      0,   0,   0,   0,      0,   0,   0,   0};
const SquareTable KNIGHT_SQUARES = {
   -126, -60, -58, -22,    -75,  -7,  -1,  16,
    -16, -13,  31,  21,    -20,   0,  -8,  26,
     22,  28,  14,  34,    -15,  19,  32,  13,
     19,  18,  46,  35,    -13,   7,  23,  30,
      8,   0,  20,  25,     24,  18,  14,  24,
    -13,   8,  14,  13,    -17,  -3,  -4,  25,
     -1,   2,   0,  12,    -23,  -4,  10,  -4,
    -77,  -6,  12,  -3,    -31, -29, -43,  -3};
const SquareTable BISHOP_SQUARES = {
     -6, -32, -44, -21,      4,  -9,  10,   0,
    -14, -27, -21,  12,     -5,  16,  26,   3,
    -19,  24,  17,  13,    -13,   8,   3,   4,
      5,   0,   8,  23,     -5,  -2,   6,  21,
      5, -11,   8,   7,      1,  19,   1,  13,
      3,  16,   7,   0,    -11,  -3,   3,   7,
     14,  19,  12,   1,    -24, -17,  -8,   1,
     17,  -1,  -9, -12,    -25, -15,  -8,   0};
const SquareTable ROOK_SQUARES = {
     48,  36,  29,  52,     -4,   5,  14,  -3,
     -7, -12,  23,  34,     19,  17,   9,   1,
      1,   5,  29,  13,     15,   7,   3,   9,
    -15,   4,   5,  -5,      4,  -4,  10,   5,
    -14, -31, -20,  -8,      6,  10,  14,   3,
    -39, -24, -25, -16,     -5,  -8,   5,  -4,
    -36, -25,  -3,  -9,    -17, -13, -17, -17,
     -7,  -4,   8,   9,     -9, -19, -16, -16};
const SquareTable QUEEN_SQUARES = {
    -32,  17,  40,  25,     19,   2,  25,  14,
     -8,  -4, -12,   0,      9,  25,  32,  17,
     -6,  12,  13,   1,     16,   6,  33,  38,
     -1,  -6, -10,   8,     10,  15,  24,  16,
     -7, -21,  -9,  -9,    -20,  30,  26,  17,
     -8,  10,  -3,   3,    -11, -37, -13, -14,
    -16,   0,  10,  13,    -13, -45, -32, -32,
      1, -10,   1,   7,    -38, -30, -38, -46};
const SquareTable KING_SQUARES = {
    -18,   2,   6, -22,    -96, -40,  -2, -34,
     13,  23,   4,   9,      2,  18,  19,  32,
     27,  21,  21, -12,     12,  37,  22,  27,
    -30, -18, -33, -14,     -4,  24,  20,  29,
    -24, -33, -25, -48,      3,  15,  20,  28,
    -19, -12,   2, -22,     -6,   6,  13,  13,
     57,  38,   9, -19,    -31, -12,   0,   7,
     43,  48,  20,  16,    -43, -37, -25, -26};
//                                       -   P    N  K  -   B    R    Q
const std::array<int, 8> MIDDLE_VALUES = {0, 91, 323, 0, 0, 340, 463, 983};
const std::array<int, 8> END_VALUES = {0, 118, 295, 0, 0, 318, 544, 997};

// By the number of squares that a piece can go to: 0, 1, 2 ... first the middlegame, then the endgame
using Pairs = std::vector<std::pair<int, int>>;
const std::vector<int> KNIGHT_MOBILITY_MIDDLE = {-18, -12, -8, -5, -1, 2, 7, 13, 15};
const std::vector<int> KNIGHT_MOBILITY_END = {-50, -24, -10, 4, 13, 17, 17, 18, 19};
const std::vector<int> BISHOP_MOBILITY_MIDDLE = {-26, -19, -15, -9, -5, -5, 1, 0, 1, 4, 3, 11, 15, 23};
const std::vector<int> BISHOP_MOBILITY_END = {-34, -22, -17, -14, -8, 3, 6, 9, 13, 15, 21, 20, 16, 14};
const std::vector<int> ROOK_MOBILITY_MIDDLE = {-23, -16, -12, -9, -7, -4, -8, -2, 4, 1, 4, 8, 11, 8, 18};
const std::vector<int> ROOK_MOBILITY_END = {-60, -22, -21, -11, -5, -4, 9, 9, 8, 14, 20, 19, 23, 23, 21};
const std::vector<int> QUEEN_MOBILITY_MIDDLE = {-20, -14, -14, -14, -13, -11, -10, -8, -6, -4, 1, -2, -4, -2, 3, 6, 7, 4, 4, 8, 8, 12, 8, 20, 17, 23, 24, 26};
const std::vector<int> QUEEN_MOBILITY_END = {-105, -94, -85, -86, -77, -59, -47, -32, -33, -20, -25, 8, 20, 18, 17, 28, 32, 43, 49, 57, 53, 60, 63, 60, 79, 90, 103, 109};

// Pairs (middlegame, endgame)
const std::pair<int, int> BISHOP_PAIR = {21, 56};
const std::pair<int, int> TEMPO = {15, 4};
//            what a piece attacks: pawn, knight, king, bishop, rook, queen
const Pairs KNIGHT_ATTACKS = {{-3, 7}, {0, 0}, {0, 0}, {21, 20}, {46, 12}, {33, 14}};
const Pairs BISHOP_ATTACKS = {{-1, 8}, {8, 22}, {0, 0}, {0, 0}, {31, 29}, {41, 11}};
const Pairs ROOK_ATTACKS = {{-4, 11}, {0, 12}, {0, 0}, {6, 8}, {0, 0}, {49, 8}};
const Pairs QUEEN_ATTACKS = {{0, 6}, {1, -8}, {0, 0}, {-3, 12}, {-7, 23}, {0, 0}};
const std::pair<int, int> THREATENED = {-42, -39};     // a piece that a pawn attacks
const std::pair<int, int> GUARDED = {7, 14};           // a knight or bishop that a pawn protects
const std::pair<int, int> ROOK_OPEN_FILE = {32, 0};
const std::pair<int, int> ROOK_HALF_OPEN_FILE = {18, 5};
const std::pair<int, int> ISOLATED = {-8, -7};
const std::pair<int, int> DOUBLED = {-2, -24};
const std::pair<int, int> BACKWARD = {-3, -7};
const Pairs CONNECTED = {{0, 0}, {3, -7}, {5, 6}, {8, 8}, {15, 19}, {51, 34}, {110, 108}, {0, 0}};       // by rank
const Pairs PASSED = {{0, 0}, {3, -1}, {2, 0}, {24, 26}, {25, 58}, {31, 87}, {88, 104}, {0, 0}};
const Pairs PASSED_FREE = {{0, 0}, {-9, 16}, {-13, 14}, {-18, 18}, {6, 25}, {19, 48}, {69, 74}, {0, 0}};  // nothing in front of it
const std::vector<int> KING_NEAR_PASSED = {0, 0, 2, 5, 9, 12, 12, 0};        // endgame, for each step our king is closer
const std::vector<int> SHELTER = {-32, 1, -5, -13, -20, -10, -18, -26};      // middlegame: rank of the pawn in front of the king
const std::vector<int> STORM = {-16, 0, 6, -8, -15, -18, -17, 0};            // rank of the enemy pawn on that file
const std::vector<int> ATTACK = {0, 0, 8, 0, 0, 7, 10, 11};                  // danger for each square next to the king

// ------------------------------------------------------------------------------------------------------------- the tables

int pair(std::pair<int, int> p) { return p.first * 65536 + p.second; }
int64_t middlegame(int64_t score) { return (score + 32768) >> 16; }
int64_t endgame(int64_t score) { return ((score + 32768) & 65535) - 32768; }

// King moves from one square to another
int distance(int a, int b) { return std::max(std::abs((a >> 4) - (b >> 4)), std::abs((a & 15) - (b & 15))); }

// Numbers that never change
struct Tables {
    std::vector<int> straight = {1, -1, 16, -16};
    std::vector<int> diagonal = {17, 15, -15, -17};
    std::vector<int> around;
    std::vector<int> knight = {33, 31, 18, 14, -14, -18, -31, -33};
    std::vector<std::vector<int>> ways;                // by kind
    std::vector<int> squares;
    std::vector<int> rights = std::vector<int>(256, 15);   // what a move from or to a square leaves of the castling rights
    std::vector<int> step = std::vector<int>(257, 0);      // step[b - a + 128]: the direction that leads from a to b, or 0
    std::vector<int> sight = std::vector<int>(257, 0);     // what sees b from a on an empty board: 6, 5, KNIGHT or 0
    std::vector<uint64_t> keys = std::vector<uint64_t>(32 * 256);   // keys[piece << 8 | square]
    std::vector<uint64_t> extra_keys = std::vector<uint64_t>(512);  // castling rights, 16 + square of en passant, 511: Black to move
    std::vector<int> values = {0, MIDDLE_VALUES[1], MIDDLE_VALUES[2], 10000, 0, MIDDLE_VALUES[5], MIDDLE_VALUES[6], MIDDLE_VALUES[7]};
    std::vector<int> phases = {0, 0, 1, 0, 0, 1, 2, 4};
    std::vector<int64_t> worth = std::vector<int64_t>(32 * 256);    // worth[piece << 8 | square]
    std::vector<int> zone = std::vector<int>(257, 1);      // zone[square - enemy king + 128]: 1 a square, 256 one next to the king
    std::vector<int> mobility = std::vector<int>(256, 0);  // mobility[kind << 5 | squares]
    std::vector<int> attacks = std::vector<int>(64, 0);    // attacks[kind << 3 | kind of the attacked piece]
    std::vector<int> connected, passed, passed_free, king_near_passed, shelter, storm, attack;

    Tables() {
        around = straight;
        around.insert(around.end(), diagonal.begin(), diagonal.end());
        ways = {{}, {}, knight, around, {}, diagonal, straight, around};
        for (int rank = 0; rank < 8; rank++)
            for (int file = 0; file < 8; file++) squares.push_back(64 + 16 * rank + file);
        for (auto [corner, lost] : std::vector<std::pair<int, int>>{{64, 2}, {71, 1}, {176, 8}, {183, 4}, {68, 3}, {180, 12}}) rights[corner] = 15 - lost;

        for (int d : around)
            for (int n = 1; n < 8; n++) step[128 + n * d] = d;
        for (int n = 1; n < 8; n++) {
            for (int d : straight) sight[128 + n * d] = 6;
            for (int d : diagonal) sight[128 + n * d] = 5;
        }
        for (int d : knight) sight[128 + d] = KNIGHT;

        // Random numbers that identify a position: two 31-bit numbers of a multiplicative generator make one key.
        uint64_t seed = 20260917;
        for (size_t i = 0; i < keys.size() + extra_keys.size(); i++) {
            seed = seed * 48271 % 2147483647;
            uint64_t high = seed;
            seed = seed * 48271 % 2147483647;
            if (i < 512) extra_keys[i] = high << 31 | seed;
            else keys[i - 512] = high << 31 | seed;
        }

        for (int d : around) zone[128 + d] += 256;
        zone[128] += 256;

        auto mobile = [this](int kind, const std::vector<int>& middle, const std::vector<int>& end) {
            for (size_t n = 0; n < middle.size(); n++) mobility[kind << 5 | n] = pair({middle[n], end[n]});
        };
        mobile(KNIGHT, KNIGHT_MOBILITY_MIDDLE, KNIGHT_MOBILITY_END);
        mobile(BISHOP, BISHOP_MOBILITY_MIDDLE, BISHOP_MOBILITY_END);
        mobile(ROOK, ROOK_MOBILITY_MIDDLE, ROOK_MOBILITY_END);
        mobile(QUEEN, QUEEN_MOBILITY_MIDDLE, QUEEN_MOBILITY_END);
        const std::vector<int> victims = {PAWN, KNIGHT, KING, BISHOP, ROOK, QUEEN};
        for (size_t i = 0; i < victims.size(); i++) {
            attacks[KNIGHT << 3 | victims[i]] = pair(KNIGHT_ATTACKS[i]);
            attacks[BISHOP << 3 | victims[i]] = pair(BISHOP_ATTACKS[i]);
            attacks[ROOK << 3 | victims[i]] = pair(ROOK_ATTACKS[i]);
            attacks[QUEEN << 3 | victims[i]] = pair(QUEEN_ATTACKS[i]);
        }
        for (auto p : CONNECTED) connected.push_back(pair(p));
        for (auto p : PASSED) passed.push_back(pair(p));
        for (auto p : PASSED_FREE) passed_free.push_back(pair(p));
        king_near_passed = KING_NEAR_PASSED;
        for (int n : SHELTER) shelter.push_back(n * 65536);
        for (int n : STORM) storm.push_back(n * 65536);
        attack = ATTACK;

        put(PAWN, MIDDLE_VALUES[1], END_VALUES[1], PAWN_SQUARES);
        put(KNIGHT, MIDDLE_VALUES[2], END_VALUES[2], KNIGHT_SQUARES);
        put(BISHOP, MIDDLE_VALUES[5], END_VALUES[5], BISHOP_SQUARES);
        put(ROOK, MIDDLE_VALUES[6], END_VALUES[6], ROOK_SQUARES);
        put(QUEEN, MIDDLE_VALUES[7], END_VALUES[7], QUEEN_SQUARES);
        put(KING, 0, 0, KING_SQUARES);
    }

    void put(int kind, int middle, int end, const SquareTable& numbers) {
        for (int square : squares) {
            int rank = (square >> 4) - 4;
            int file = std::min(square & 15, 7 - (square & 15));
            int row = 8 * (7 - rank);
            int64_t value = pair({middle + numbers[row + file], end + numbers[row + 4 + file]});
            int64_t phase = int64_t{phases[kind]} << 40;
            worth[(WHITE | kind) << 8 | square] = phase + value;
            worth[(BLACK | kind) << 8 | (square ^ 0xF0)] = phase - value;
        }
    }
};

const Tables tables;

// ------------------------------------------------------------------------------------------------------------------ memory

// What the search keeps from one move to the next
struct Memory {
    struct Entry { uint64_t key = 0; int64_t data = 0; };                 // what is known about a position (see Search::store)
    struct PawnEntry { uint64_t key = 0; int64_t score = 0; uint64_t passed = 0; int64_t files = 0; };
    struct ScoreEntry { uint64_t key = 0; int64_t score = 0; };           // score of evaluate()

    uint64_t mask;
    std::vector<Entry> table;
    std::vector<PawnEntry> pawns = std::vector<PawnEntry>(1 << 12);
    std::vector<ScoreEntry> scores = std::vector<ScoreEntry>(1 << 14);
    std::vector<int> history = std::vector<int>(32 * 256, 0);            // success of quiet moves: history[piece << 8 | to]
    int64_t age = 0;

    explicit Memory(int bits) : mask((uint64_t{1} << bits) - 1), table(size_t{1} << bits) {}
};

// ------------------------------------------------------------------------------------------------------------ the position

// What a move destroys, so that pop() can bring it back
struct Undo {
    int move;
    int state;                                         // quiet << 12 | castling << 8 | ep
    uint64_t pawn_key;
    int64_t score;
};

// The board and the moves that led to it. push and pop change it in place.
class Position {
public:
    std::array<int, 256> board;
    // The squares of the men of a colour are men[2 * colour], the king, to men[2 * colour + count[colour] - 1].
    std::array<int, 48> men{};
    std::array<int, 32> count{};
    std::array<int, 256> place{};                      // index of a man in `men`
    std::array<int, 256> pinned{};                     // only used by moves(), zero between the calls
    std::vector<int> lifted;                           // only used by pays()
    int us = WHITE;                                    // side to move
    int castling = 0;
    int ep = 0;                                        // the square behind a pawn that can be taken en passant, or 0
    int quiet = 0;                                     // moves of both sides since a capture or a pawn move
    int number = 1;
    uint64_t key = 0;                                  // identifies the position (board, side, castling, en passant)
    uint64_t pawn_key = 0;                             // the same for pawns and kings only
    int64_t score = 0;                                 // sum of Tables::worth
    std::vector<Undo> past;
    std::vector<uint64_t> past_keys;
    std::unique_ptr<Memory> memory;                    // what the search remembers from move to move

    Position() {
        board.fill(OFF);
        for (int square : tables.squares) board[square] = 0;
    }

    void put(int square, int piece) {
        int colour = piece & 24;
        int index = 2 * colour + count[colour];
        if ((piece & 7) == KING) {                     // the king comes first
            int first = men[2 * colour];
            if (count[colour] > 0) {
                men[index] = first;
                place[first] = index;
            }
            index = 2 * colour;
        }
        men[index] = square;
        place[square] = index;
        count[colour]++;
        board[square] = piece;
        key ^= tables.keys[piece << 8 | square];
        if ((piece & 7) == PAWN || (piece & 7) == KING) pawn_key ^= tables.keys[piece << 8 | square];
        score += tables.worth[piece << 8 | square];
    }

    // ---------------------------------------------------------------- attacks

    // Does a piece of this colour look at the square?
    bool attacked(int square, int them) const {
        int want = them | 6;
        for (int d : tables.straight) {
            int s = square + d;
            while (board[s] == 0) s += d;
            if ((board[s] & want) == want) return true;
        }
        want = them | 5;
        for (int d : tables.diagonal) {
            int s = square + d;
            while (board[s] == 0) s += d;
            if ((board[s] & want) == want) return true;
        }
        want = them | KNIGHT;
        for (int d : tables.knight) {
            if (board[square + d] == want) return true;
        }
        int back = them == WHITE ? -16 : 16;
        if (board[square + back - 1] == (them | PAWN) || board[square + back + 1] == (them | PAWN)) return true;
        return distance(square, men[2 * them]) == 1;
    }

    bool in_check() const { return attacked(men[2 * us], us ^ 24); }

    // The same after the move m, when only this move can have caused it
    bool in_check_after(int m) const {
        if (m >> 24 >= EN_PASSANT) return in_check();
        int them = us ^ 24;
        int king = men[2 * us];
        int b = m >> 8 & 255;
        int sight = tables.sight[b - king + 128];
        if (sight == KNIGHT) {
            if (board[b] == (them | KNIGHT)) return true;
        } else if (sight) {
            if (board[b] == (them | PAWN)) {
                if (b - king == (them == BLACK ? 15 : -15) || b - king == (them == BLACK ? 17 : -17)) return true;
            } else if ((board[b] & (them | sight)) == (them | sight)) {
                int d = tables.step[b - king + 128];
                int s = king + d;
                while (board[s] == 0) s += d;
                if (s == b) return true;
            }
        }
        int a = m & 255;                               // does a piece behind the one that moved see the king now?
        sight = tables.sight[a - king + 128];
        if (sight > KNIGHT) {
            int d = tables.step[a - king + 128];
            int s = king + d;
            while (board[s] == 0) s += d;
            return (board[s] & (them | sight)) == (them | sight);
        }
        return false;
    }

    // Where is the least valuable piece of this colour that can take on the square? 0 when there is none.
    int least(int square, int colour) const {
        int back = colour == WHITE ? -16 : 16;
        if (board[square + back - 1] == (colour | PAWN)) return square + back - 1;
        if (board[square + back + 1] == (colour | PAWN)) return square + back + 1;
        for (int d : tables.knight) {
            if (board[square + d] == (colour | KNIGHT)) return square + d;
        }
        int queen = 0;
        for (int d : tables.diagonal) {
            int s = square + d;
            while (board[s] == 0) s += d;
            if (board[s] == (colour | BISHOP)) return s;
            if (board[s] == (colour | QUEEN)) queen = s;
        }
        for (int d : tables.straight) {
            int s = square + d;
            while (board[s] == 0) s += d;
            if (board[s] == (colour | ROOK)) return s;
            if (board[s] == (colour | QUEEN)) queen = s;
        }
        if (queen) return queen;
        int king = men[2 * colour];
        return distance(square, king) == 1 ? king : 0;
    }

    // Does a capture lose no material when both sides go on taking on that square, the cheapest piece first?
    bool pays(int m) {
        const std::vector<int>& values = tables.values;
        int a = m & 255;
        int b = m >> 8 & 255;
        int gain = values[board[a] & 7] - values[m >> 16 & 7];
        if (gain <= 0 || m >> 21 > 0) return true;
        int side = us;
        bool pays = true;
        while (true) {
            lifted.push_back(board[a] << 8 | a);      // what stood behind this piece can take now
            board[a] = 0;
            side ^= 24;
            a = least(b, side);
            if (a == 0) break;
            pays = !pays;
            gain = values[board[a] & 7] - gain;
            if (gain < (pays ? 1 : 0)) break;
        }
        for (int x : lifted) board[x & 255] = x >> 8;
        lifted.clear();
        return pays;
    }

    // ---------------------------------------------------------------- moves

    // Puts the legal moves into `out`; with `noisy` only captures and promotions to a queen.
    void moves(std::vector<int64_t>& out, bool noisy) {
        out.clear();
        int them = us ^ 24;
        int king = men[2 * us];

        // From the king outwards: which enemy pieces give check, which of our pieces are pinned to a line?
        int checks = 0;
        int checker = 0;
        int pins = 0;
        for (int d : tables.around) {
            int want = them | tables.sight[d + 128];
            int s = king + d;
            while (board[s] == 0) s += d;
            if (board[s] & us) {
                int shield = s;
                s += d;
                while (board[s] == 0) s += d;
                if ((board[s] & want) == want) {
                    pinned[shield] = d;
                    pins++;
                }
            } else if ((board[s] & want) == want) {
                checks++;
                checker = s;
            }
        }
        for (int d : tables.knight) {
            if (board[king + d] == (them | KNIGHT)) {
                checks++;
                checker = king + d;
            }
        }
        int up = us == WHITE ? 16 : -16;
        for (int d = up - 1; d < up + 2; d += 2) {
            if (board[king + d] == (them | PAWN)) {
                checks++;
                checker = king + d;
            }
        }

        if (checks < 2) {
            int wall = us | OFF;
            int last = us == WHITE ? 176 : 64;         // first square of the rank where pawns promote
            int home = us == WHITE ? 80 : 160;         // and of the rank where they start
            int first = 2 * us;
            for (int i = first + 1; i < first + count[us]; i++) {
                int a = men[i];
                int kind = board[a] & 7;
                int pin = pinned[a];
                if (kind == PAWN) {
                    int b = a + up;
                    if (board[b] == 0 && (pin == 0 || pin == up || pin == -up)) {
                        if ((b & 240) == last) {
                            out.push_back(QUEEN << 21 | b << 8 | a);
                            if (!noisy) {
                                for (int into = BISHOP; into < QUEEN; into++) out.push_back(into << 21 | b << 8 | a);
                                out.push_back(KNIGHT << 21 | b << 8 | a);
                            }
                        } else if (!noisy) {
                            out.push_back(b << 8 | a);
                            if ((a & 240) == home && board[b + up] == 0) out.push_back(DOUBLE << 24 | (b + up) << 8 | a);
                        }
                    }
                    for (int d = up - 1; d < up + 2; d += 2) {
                        b = a + d;
                        if ((board[b] & them) && (pin == 0 || pin == d || pin == -d)) {
                            if ((b & 240) == last) {
                                out.push_back(QUEEN << 21 | board[b] << 16 | b << 8 | a);
                                if (!noisy) {
                                    for (int into = BISHOP; into < QUEEN; into++) out.push_back(into << 21 | board[b] << 16 | b << 8 | a);
                                    out.push_back(KNIGHT << 21 | board[b] << 16 | b << 8 | a);
                                }
                            } else out.push_back(board[b] << 16 | b << 8 | a);
                        } else if (b == ep && b > 0 && ep_legal(a)) {
                            out.push_back(EN_PASSANT << 24 | (them | PAWN) << 16 | b << 8 | a);
                        }
                    }
                } else if (kind == KNIGHT) {
                    if (pin == 0) {
                        for (int d : tables.knight) {
                            int target = board[a + d];
                            if (target & them) out.push_back(target << 16 | (a + d) << 8 | a);
                            else if (target == 0 && !noisy) out.push_back((a + d) << 8 | a);
                        }
                    }
                } else {
                    for (int d : tables.ways[kind]) {
                        if (pin != 0 && pin != d && pin != -d) continue;
                        int b = a + d;
                        while (board[b] == 0) {
                            if (!noisy) out.push_back(b << 8 | a);
                            b += d;
                        }
                        if ((board[b] & wall) == 0) out.push_back(board[b] << 16 | b << 8 | a);
                    }
                }
            }
        }

        if (pins > 0) {
            for (int d : tables.around) {
                int s = king + d;
                while (board[s] == 0) s += d;
                pinned[s] = 0;
            }
        }

        if (checks == 1) {
            // A capture of the piece that gives check, or a move between it and the king
            int line = tables.step[checker - king + 128];
            int far = std::abs(checker - king);
            size_t kept = 0;
            for (int64_t m : out) {
                int b = m >> 8 & 255;
                if (b == checker || m >> 24 == EN_PASSANT || (line != 0 && tables.step[b - king + 128] == line && std::abs(b - king) < far)) {
                    out[kept++] = m;
                }
            }
            out.resize(kept);
        }

        board[king] = 0;                               // the king does not hide the squares behind it
        for (int d : tables.around) {
            int b = king + d;
            int target = board[b];
            if (((target & them) || (target == 0 && !noisy)) && !attacked(b, them)) out.push_back(target << 16 | b << 8 | king);
        }
        board[king] = us | KING;
        if (checks == 0 && !noisy && (castling & (us == WHITE ? 3 : 12))) {
            int right = us == WHITE ? castling : castling >> 2;
            if ((right & 1) && board[king + 1] == 0 && board[king + 2] == 0) {
                if (!attacked(king + 1, them) && !attacked(king + 2, them)) out.push_back(CASTLE << 24 | (king + 2) << 8 | king);
            }
            if ((right & 2) && board[king - 1] == 0 && board[king - 2] == 0 && board[king - 3] == 0) {
                if (!attacked(king - 1, them) && !attacked(king - 2, them)) out.push_back(CASTLE << 24 | (king - 2) << 8 | king);
            }
        }
    }

    // Can the pawn on square a take en passant? Two pawns leave their rank at once, so it is tried out.
    bool ep_legal(int a) {
        int victim = ep + (us == WHITE ? -16 : 16);
        int pawn = board[victim];
        board[a] = 0;
        board[victim] = 0;
        board[ep] = us | PAWN;
        bool safe = !attacked(men[2 * us], us ^ 24);
        board[a] = us | PAWN;
        board[victim] = pawn;
        board[ep] = 0;
        return safe;
    }

    std::vector<int64_t> legal_moves() {
        std::vector<int64_t> out;
        moves(out, false);
        return out;
    }

    // Plays a legal move
    void push(int m) {
        int them = us ^ 24;
        int a = m & 255;
        int b = m >> 8 & 255;
        int taken = m >> 16 & 31;
        int special = m >> 24;
        int piece = board[a];
        past.push_back({m, quiet << 12 | castling << 8 | ep, pawn_key, score});
        past_keys.push_back(key);
        uint64_t new_key = key ^ tables.extra_keys[511] ^ tables.extra_keys[castling];
        if (ep) new_key ^= tables.extra_keys[16 + ep];
        quiet++;

        if (taken) {
            int c = special != EN_PASSANT ? b : us == WHITE ? b - 16 : b + 16;
            // The last man of the list takes the free place, and leaves the number of this place for pop.
            int last = 2 * them + count[them] - 1;
            int i = place[c];
            int moved = men[last];
            men[i] = moved;
            place[moved] = i;
            men[last] = i;
            count[them]--;
            board[c] = 0;
            new_key ^= tables.keys[taken << 8 | c];
            if ((taken & 7) == PAWN) pawn_key ^= tables.keys[taken << 8 | c];
            score -= tables.worth[taken << 8 | c];
            quiet = 0;
        }

        int i = place[a];
        men[i] = b;
        place[b] = i;
        board[a] = 0;
        new_key ^= tables.keys[piece << 8 | a];
        score -= tables.worth[piece << 8 | a];
        int kind = piece & 7;
        if (kind == PAWN || kind == KING) pawn_key ^= tables.keys[piece << 8 | a];
        int promoted = m >> 21 & 7;
        if (promoted) piece = us | promoted;
        board[b] = piece;
        new_key ^= tables.keys[piece << 8 | b];
        score += tables.worth[piece << 8 | b];
        ep = 0;
        if (kind == KING) {
            pawn_key ^= tables.keys[piece << 8 | b];
            if (special == CASTLE) new_key ^= move_rook(b > a ? b + 1 : b - 2, b > a ? b - 1 : b + 1);
        } else if (kind == PAWN) {
            quiet = 0;
            if (promoted == 0) pawn_key ^= tables.keys[piece << 8 | b];
        }
        castling &= tables.rights[a] & tables.rights[b];
        if (us == BLACK) number++;
        us = them;
        if (special == DOUBLE && (board[b - 1] == (them | PAWN) || board[b + 1] == (them | PAWN))) {
            // En passant is part of the position only when the capture is legal.
            ep = (a + b) >> 1;
            if ((board[b - 1] == (them | PAWN) && ep_legal(b - 1)) || (board[b + 1] == (them | PAWN) && ep_legal(b + 1))) {
                new_key ^= tables.extra_keys[16 + ep];
            } else ep = 0;
        }
        key = new_key ^ tables.extra_keys[castling];
    }

    // Moves the rook when castling and returns the change of the key
    uint64_t move_rook(int a, int b) {
        int rook = board[a];
        int i = place[a];
        men[i] = b;
        place[b] = i;
        board[a] = 0;
        board[b] = rook;
        score += tables.worth[rook << 8 | b] - tables.worth[rook << 8 | a];
        return tables.keys[rook << 8 | a] ^ tables.keys[rook << 8 | b];
    }

    // Takes back the last move
    void pop() {
        int them = us;
        us = them ^ 24;
        key = past_keys.back();
        past_keys.pop_back();
        Undo undo = past.back();
        past.pop_back();
        score = undo.score;
        pawn_key = undo.pawn_key;
        int m = undo.move;
        ep = undo.state & 255;
        castling = undo.state >> 8 & 15;
        quiet = undo.state >> 12;
        if (us == BLACK) number--;
        int a = m & 255;
        int b = m >> 8 & 255;
        int taken = m >> 16 & 31;
        int special = m >> 24;
        int piece = (m >> 21 & 7) == 0 ? board[b] : us | PAWN;
        int i = place[b];
        men[i] = a;
        place[a] = i;
        board[b] = 0;
        board[a] = piece;
        if (taken) {
            int c = special != EN_PASSANT ? b : us == WHITE ? b - 16 : b + 16;
            int last = 2 * them + count[them];
            i = men[last];
            int moved = men[i];
            men[last] = moved;
            place[moved] = last;
            men[i] = c;
            place[c] = i;
            count[them]++;
            board[c] = taken;
        } else if (special == CASTLE) {
            int from = b > a ? b - 1 : b + 1;          // where the rook is
            int to = b > a ? b + 1 : b - 2;            // where it was
            i = place[from];
            men[i] = to;
            place[to] = i;
            board[to] = board[from];
            board[from] = 0;
        }
    }

    // Lets the other side move twice
    void push_null() {
        past.push_back({0, quiet << 12 | castling << 8 | ep, 0, 0});
        past_keys.push_back(key);
        key ^= tables.extra_keys[511];
        if (ep) key ^= tables.extra_keys[16 + ep];
        ep = 0;
        quiet = 0;                                     // no repetition reaches back over this move
        us ^= 24;
    }

    void pop_null() {
        int state = past.back().state;
        past.pop_back();
        key = past_keys.back();
        past_keys.pop_back();
        ep = state & 255;
        quiet = state >> 12;
        us ^= 24;
    }

    // Has the position been on the board at least so many times before?
    bool repeated(int times) const {
        int n = static_cast<int>(past_keys.size());
        for (int i = n - 4; i > n - quiet - 1; i -= 2) {
            if (i < 0) break;
            if (past_keys[i] == key) {
                times--;
                if (times == 0) return true;
            }
        }
        return false;
    }

    // Has the side to move more than king and pawns?
    bool has_pieces() const {
        int first = 2 * us;
        for (int i = first + 1; i < first + count[us]; i++) {
            if ((board[men[i]] & 7) != PAWN) return true;
        }
        return false;
    }

    // Is there too little left for a mate? King against king, one knight, or bishops on squares of one colour.
    bool bare() const {
        if (count[WHITE] + count[BLACK] <= 3) {
            for (int i : {2 * WHITE + 1, 2 * BLACK + 1}) {
                if ((i & 15) < count[i >> 1]) {
                    int kind = board[men[i]] & 7;
                    return kind == KNIGHT || kind == BISHOP;
                }
            }
            return true;
        }
        int shades = 0;
        for (int colour = WHITE; colour <= BLACK; colour += 8) {
            for (int i = 2 * colour + 1; i < 2 * colour + count[colour]; i++) {
                int s = men[i];
                if ((board[s] & 7) != BISHOP) return false;
                shades |= 1 << (((s >> 4) + s) & 1);
            }
        }
        return shades != 3;
    }
};

// Number of ways to play `depth` moves: a test of the rules with known results
int64_t perft(Position& pos, int depth) {
    if (depth <= 0) return 1;
    std::vector<int64_t> moves = pos.legal_moves();
    if (depth == 1) return static_cast<int64_t>(moves.size());
    int64_t total = 0;
    for (int64_t m : moves) {
        pos.push(static_cast<int>(m));
        total += perft(pos, depth - 1);
        pos.pop();
    }
    return total;
}

// --------------------------------------------------------------------------------------------------------------- notation

std::string square_name(int square) { return std::string(1, "abcdefgh"[square & 15]) + std::to_string((square >> 4) - 3); }

// The square with this name, or 0
int parse_square(const std::string& text) {
    if (text.size() != 2) return 0;
    size_t file = std::string("abcdefgh").find(text[0]);
    size_t rank = std::string("12345678").find(text[1]);
    return file == std::string::npos || rank == std::string::npos ? 0 : static_cast<int>(64 + 16 * rank + file);
}

int parse_number(const std::string& text, const std::string& name) {
    if (text.empty() || text.size() > 6 || !std::all_of(text.begin(), text.end(), [](char c) { return c >= '0' && c <= '9'; })) {
        throw std::invalid_argument("the " + name + " is not a number: " + text);
    }
    return std::stoi(text);
}

std::vector<std::string> split(const std::string& text, char separator) {
    std::vector<std::string> parts;
    std::string part;
    std::istringstream in(text);
    while (std::getline(in, part, separator)) parts.push_back(part);
    if (!text.empty() && text.back() == separator) parts.push_back("");
    return parts;
}

// Reads a position in Forsyth-Edwards notation; the two numbers at the end may be missing. std::invalid_argument if it cannot be.
Position parse_fen(const std::string& fen) {
    std::istringstream in(fen);
    std::vector<std::string> parts;
    for (std::string word; in >> word;) parts.push_back(word);
    if (parts.size() != 4 && parts.size() != 6) throw std::invalid_argument("a FEN has 4 or 6 fields, this one has " + std::to_string(parts.size()));
    std::vector<std::string> rows = split(parts[0], '/');
    if (rows.size() != 8) throw std::invalid_argument("the board has " + std::to_string(rows.size()) + " rows instead of 8");
    Position pos;
    std::array<int, 32> kings{};
    std::array<int, 32> pawns{};
    for (int i = 0; i < 8; i++) {
        int square = 64 + 16 * (7 - i);
        int file = 0;
        for (char c : rows[i]) {
            size_t digit = std::string("12345678").find(c);
            if (digit != std::string::npos) {
                file += static_cast<int>(digit) + 1;
                continue;
            }
            size_t found = LETTERS.find(static_cast<char>(std::toupper(static_cast<unsigned char>(c))));
            if (found == std::string::npos || found < 1 || c == '.') throw std::invalid_argument(std::string("unknown piece ") + c);
            int kind = static_cast<int>(found);
            if (file > 7) throw std::invalid_argument("row " + std::to_string(8 - i) + " has more than 8 squares");
            int colour = c == LETTERS[kind] ? WHITE : BLACK;
            if (kind == KING) kings[colour]++;
            if (kind == PAWN) {
                pawns[colour]++;
                if (i == 0 || i == 7) throw std::invalid_argument("a pawn cannot stand on row " + std::to_string(8 - i));
            }
            if (pos.count[colour] == 16) throw std::invalid_argument("a side has more than 16 pieces");
            pos.put(square + file, colour | kind);
            file++;
        }
        if (file != 8) throw std::invalid_argument("row " + std::to_string(8 - i) + " has " + std::to_string(file) + " squares instead of 8");
    }
    for (int colour = WHITE; colour <= BLACK; colour += 8) {
        std::string name = colour == WHITE ? "White" : "Black";
        if (kings[colour] != 1) throw std::invalid_argument(name + " has " + std::to_string(kings[colour]) + " kings");
        if (pawns[colour] > 8) throw std::invalid_argument(name + " has " + std::to_string(pawns[colour]) + " pawns");
    }

    if (parts[1] != "w" && parts[1] != "b") throw std::invalid_argument("the side to move is w or b, not " + parts[1]);
    if (parts[1] == "b") {
        pos.us = BLACK;
        pos.key ^= tables.extra_keys[511];
    }
    if (pos.attacked(pos.men[2 * (pos.us ^ 24)], pos.us)) throw std::invalid_argument("the side that has just moved is in check");

    if (parts[2] != "-") {
        for (char c : parts[2]) {
            size_t i = std::string("KQkq").find(c);
            if (i == std::string::npos || (pos.castling >> i & 1)) throw std::invalid_argument("wrong castling rights " + parts[2]);
            pos.castling |= 1 << i;
            int row = i < 2 ? 64 : 176;
            int colour = i < 2 ? WHITE : BLACK;
            if (pos.board[row + 4] != (colour | KING) || pos.board[row + ((i & 1) ? 0 : 7)] != (colour | ROOK)) {
                throw std::invalid_argument(std::string(1, c) + " is not possible, king or rook have moved");
            }
        }
    }
    pos.key ^= tables.extra_keys[pos.castling];

    if (parts[3] != "-") {
        int square = parse_square(parts[3]);
        int up = pos.us == WHITE ? 16 : -16;
        if (square == 0 || (square & 240) != (pos.us == WHITE ? 144 : 96)) throw std::invalid_argument("wrong square " + parts[3] + " for en passant");
        if (pos.board[square] != 0 || pos.board[square + up] != 0 || pos.board[square - up] != ((pos.us ^ 24) | PAWN)) {
            throw std::invalid_argument("no pawn has just passed " + parts[3]);
        }
        pos.ep = square;
        bool legal = false;
        for (int a : {square - up - 1, square - up + 1}) {
            if (pos.board[a] == (pos.us | PAWN) && pos.ep_legal(a)) legal = true;
        }
        if (legal) pos.key ^= tables.extra_keys[16 + square];
        else pos.ep = 0;
    }
    if (parts.size() == 6) {
        pos.quiet = parse_number(parts[4], "half-move clock");
        pos.number = std::max(1, parse_number(parts[5], "number of the move"));
    }
    return pos;
}

std::string move_uci(int m) {
    std::string text = square_name(m & 255) + square_name(m >> 8 & 255);
    if (m >> 21 & 7) text += static_cast<char>(std::tolower(LETTERS[m >> 21 & 7]));
    return text;
}

// ------------------------------------------------------------------------------------------------------------- evaluation

// Pawn structure and the shelter of the kings. It rarely changes, so the result is kept in memory.pawns.
void weigh_pawns(const Position& pos, Memory::PawnEntry& entry) {
    const auto& board = pos.board;
    // For each colour and file (1 to 8) the pawn that is furthest back and the one that is furthest ahead, seen from its side
    std::vector<int> rear(40, 9);
    std::vector<int> front(40, 0);
    int64_t files = 0;
    for (int colour = WHITE; colour <= BLACK; colour += 8) {
        int turn = colour == WHITE ? 0 : 0xF0;
        for (int i = 2 * colour + 1; i < 2 * colour + pos.count[colour]; i++) {
            int s = pos.men[i];
            if ((board[s] & 7) == PAWN) {
                int rank = ((s ^ turn) >> 4) - 4;
                int file = colour + (s & 15) + 1;
                rear[file] = std::min(rear[file], rank);
                front[file] = std::max(front[file], rank);
                files |= int64_t{1} << (file - 1);     // bits 8 to 15 White, 16 to 23 Black
            }
        }
    }
    int64_t total = 0;
    uint64_t passed = 0;
    for (int colour = WHITE; colour <= BLACK; colour += 8) {
        int turn = colour == WHITE ? 0 : 0xF0;
        int up = colour == WHITE ? 16 : -16;
        int pawn = colour | PAWN;
        int enemy = colour ^ 24;
        int64_t score = 0;
        for (int i = 2 * colour + 1; i < 2 * colour + pos.count[colour]; i++) {
            int s = pos.men[i];
            if (board[s] != pawn) continue;
            int rank = ((s ^ turn) >> 4) - 4;
            int file = (s & 15) + 1;
            int ours = colour + file;
            int theirs = enemy + file;
            if (board[s - 1] == pawn || board[s + 1] == pawn || board[s - up - 1] == pawn || board[s - up + 1] == pawn) {
                score += tables.connected[rank];
            } else if (rear[ours - 1] == 9 && rear[ours + 1] == 9) score += pair(ISOLATED);
            else if (rear[ours - 1] > rank && rear[ours + 1] > rank) score += pair(BACKWARD);
            if (front[ours] > rank) score += pair(DOUBLED);
            else if (rear[theirs - 1] >= 7 - rank && rear[theirs] >= 7 - rank && rear[theirs + 1] >= 7 - rank) {
                score += tables.passed[rank];
                if (passed < uint64_t{1} << 48) passed = passed << 8 | static_cast<uint64_t>(s);
            }
        }
        int king = pos.men[2 * colour];
        int middle = std::min(std::max((king & 15) + 1, 2), 7);
        for (int file = middle - 1; file < middle + 2; file++) {
            score += tables.shelter[rear[colour + file] % 9] + tables.storm[front[enemy + file] ? 7 - front[enemy + file] : 0];
        }
        total += colour == WHITE ? score : -score;
    }
    entry.key = pos.pawn_key;
    entry.score = total;
    entry.passed = passed;
    entry.files = files;
}

// How good is the position for the side to move, in hundredths of a pawn, without looking ahead? When the material alone puts
// the score far below alpha or above beta, the details do not matter and are left out.
int evaluate(const Position& pos, Memory& memory, int alpha = -MATE, int beta = MATE) {
    Memory::ScoreEntry& slot = memory.scores[pos.key & 16383];
    if (slot.key == pos.key) return static_cast<int>(slot.score);
    const auto& board = pos.board;
    const auto& men = pos.men;
    Memory::PawnEntry& entry = memory.pawns[pos.pawn_key & 4095];
    if (entry.key != pos.pawn_key) weigh_pawns(pos, entry);
    int64_t files = entry.files;
    int64_t packed = pos.score + HALF;
    int64_t phase = std::min<int64_t>(packed >> 40, 24);   // 24 with all pieces on the board, 0 with none
    int64_t score = entry.score + packed % (2 * HALF) - HALF;
    int64_t rough = floor_div(middlegame(score) * phase + endgame(score) * (24 - phase), 24);
    if (pos.us == BLACK) rough = -rough;
    if (rough > beta + 300 || rough < alpha - 300) return static_cast<int>(rough);

    for (int colour = WHITE; colour <= BLACK; colour += 8) {
        int enemy = colour ^ 24;
        int offset = 128 - men[2 * enemy];
        int up = colour == WHITE ? 16 : -16;
        int guard = enemy | PAWN;
        int64_t side = 0;
        int danger = 0;
        int attackers = 0;
        int bishops = 0;
        for (int i = 2 * colour + 1; i < 2 * colour + pos.count[colour]; i++) {
            int s = men[i];
            int kind = board[s] & 7;
            if (kind == PAWN) continue;
            int seen = 0;
            if (kind == KNIGHT) {
                for (int d : tables.knight) {
                    int t = s + d;
                    if ((board[t] & (colour | OFF)) == 0) {
                        if (board[t]) side += tables.attacks[KNIGHT << 3 | (board[t] & 7)];
                        if (board[t + up - 1] != guard && board[t + up + 1] != guard) seen += tables.zone[t + offset];
                    }
                }
            } else {
                for (int d : tables.ways[kind]) {
                    int t = s + d;
                    while (board[t] == 0) {
                        seen += tables.zone[t + offset];
                        t += d;
                    }
                    if (board[t] & enemy) {
                        seen += tables.zone[t + offset];
                        side += tables.attacks[kind << 3 | (board[t] & 7)];
                    }
                }
                if (kind == ROOK) {
                    if (!(files >> (colour + (s & 15)) & 1)) {
                        side += (files >> (enemy + (s & 15)) & 1) ? pair(ROOK_HALF_OPEN_FILE) : pair(ROOK_OPEN_FILE);
                    }
                } else if (kind == BISHOP) bishops++;
            }
            if (board[s + up - 1] == guard || board[s + up + 1] == guard) side += pair(THREATENED);
            if (kind < ROOK && (board[s - up - 1] == (colour | PAWN) || board[s - up + 1] == (colour | PAWN))) side += pair(GUARDED);
            side += tables.mobility[kind << 5 | (seen & 31)];
            if (seen > 255) {
                attackers++;
                danger += (seen >> 8) * tables.attack[kind];
            }
        }
        if (bishops > 1) side += pair(BISHOP_PAIR);
        if (attackers > 1) side += int64_t{std::min(danger * danger / 40, 400)} << 16;
        score += colour == WHITE ? side : -side;
    }

    for (uint64_t passed = entry.passed; passed; passed >>= 8) {
        int s = static_cast<int>(passed & 255);
        int colour = board[s] & 24;
        int up = colour == WHITE ? 16 : -16;
        int rank = colour == WHITE ? (s >> 4) - 4 : 11 - (s >> 4);
        int closer = distance(men[2 * (colour ^ 24)], s + up) - distance(men[2 * colour], s + up);
        int64_t bonus = closer * tables.king_near_passed[rank] * 2;
        if (board[s + up] == 0) bonus += tables.passed_free[rank];
        score += colour == WHITE ? bonus : -bonus;
    }

    if (pos.us == BLACK) score = -score;
    score += pair(TEMPO);
    int64_t middle = middlegame(score);
    int64_t end = endgame(score);
    int strong = end > 0 ? pos.us : pos.us ^ 24;
    if (!(files >> strong & 255)) {
        if (pos.count[strong ^ 24] == 1) {             // drive a lone king to the edge, with the help of our own
            int loser = men[2 * (strong ^ 24)];
            int help = 12 * std::max(std::abs((loser >> 4) * 2 - 15), std::abs((loser & 15) * 2 - 7)) - 8 * distance(loser, men[2 * strong]);
            end += end > 0 ? help : -help;
        } else if (std::abs(end) < 400) {              // without pawns, less than a rook rarely wins
            end /= 4;
            middle /= 4;
        }
    }
    slot.key = pos.key;
    slot.score = floor_div(middle * phase + end * (24 - phase), 24);
    return static_cast<int>(slot.score);
}

// ----------------------------------------------------------------------------------------------------------------- search

constexpr int64_t MOVE = 0x7FFFFFF;                    // the bits of a move
constexpr int UPPER = 1, LOWER = 2, EXACT = 3;         // the score in the table is at most, at least or exactly this
constexpr int UNKNOWN = 1 << 20;

// The order in which moves are tried: what the table says, captures, killers, other moves (by their history), and at last the
// captures that lose material
constexpr int64_t FIRST = 1 << 28;
constexpr int64_t CAPTURE = 1 << 26;
constexpr int64_t KILLER = 1 << 25;
constexpr int64_t QUIET = 1 << 24;
constexpr int64_t LOSING = 1 << 20;

double perf_counter() { return std::chrono::duration<double>(std::chrono::steady_clock::now().time_since_epoch()).count(); }

struct SearchResult {
    std::optional<int> move;                           // empty when there is no legal move
    int score = 0;                                     // hundredths of a pawn, for the side to move
    int mate = 0;                                      // moves until mate, negative when the side to move is mated, 0: none seen
    int depth = 0;                                     // completed depth
    int64_t nodes = 0;
    int64_t ms = 0;
    std::vector<int> pv;                               // the expected moves, the first one is `move`
};

// Takes the largest number out of the list; the last one moves to its place
int64_t take_best(std::vector<int64_t>& moves) {
    int64_t top = moves[0];
    size_t at = 0;
    for (size_t i = 1; i < moves.size(); i++) {
        if (moves[i] > top) {
            top = moves[i];
            at = i;
        }
    }
    int64_t last = moves.back();
    moves.pop_back();
    if (at < moves.size()) moves[at] = last;
    return top;
}

// Principal variation search with a table of known positions, iterated with growing depth
class Search {
public:
    Position& pos;
    Memory& memory;
    double deadline;                                   // of perf_counter(), 0 when there is none
    bool stopped = false;
    int64_t nodes = 0;
    int move = 0;                                      // best move at the root so far, and its score
    int score = 0;
    std::vector<int> killers = std::vector<int>(2 * MAX_PLY + 4, 0);   // two quiet moves for each ply that refuted the move before
    std::vector<int> statics = std::vector<int>(MAX_PLY + 4, 0);       // evaluation of the positions on the way
    std::vector<std::vector<int64_t>> lists = std::vector<std::vector<int64_t>>(MAX_PLY + 2);
    std::vector<std::vector<int>> tried = std::vector<std::vector<int>>(MAX_PLY + 2);
    std::vector<std::vector<int>> lines = std::vector<std::vector<int>>(MAX_PLY + 2);   // expected moves from each ply on
    std::vector<int> reductions = std::vector<int>(64 * 64, 0);        // about log(depth) * log(number of the move) / 2

    Search(Position& pos, Memory& memory, double deadline) : pos(pos), memory(memory), deadline(deadline) {
        double a = 0;
        for (int depth = 1; depth < 64; depth++) {
            a += 1.0 / depth;
            double b = 0;
            for (int n = 1; n < 64; n++) {
                b += 1.0 / n;
                reductions[depth << 6 | n] = static_cast<int>(0.4 + (a - 0.58) * (b - 0.58) / 2.2);
            }
        }
    }

    void tick() {
        nodes++;
        if ((nodes & 127) == 0 && deadline > 0 && perf_counter() >= deadline) stopped = true;
    }

    // Adds to each move, in the bits from 28 up, how promising it is
    void order(std::vector<int64_t>& moves, int known, int ply) const {
        const auto& board = pos.board;
        const std::vector<int>& values = tables.values;
        int first = killers[2 * ply];
        int second = killers[2 * ply + 1];
        for (int64_t& item : moves) {
            int m = static_cast<int>(item);
            int64_t rank;
            if (m == known) rank = FIRST;
            else if (m >> 16 & 255) rank = CAPTURE + values[m >> 16 & 7] * 8 - (board[m & 255] & 7) + values[m >> 21 & 7] * 8;    // the most valuable victim first
            else if (m == first) rank = KILLER + 1;
            else if (m == second) rank = KILLER;
            else rank = QUIET + memory.history[board[m & 255] << 8 | (m >> 8 & 255)];
            item = rank << 28 | m;
        }
    }

    // Follows captures until the position is quiet, so that no score is taken in the middle of an exchange
    int quiesce(int alpha, int beta, int ply, bool checked) {
        tick();
        if (stopped) return 0;
        lines[ply].clear();
        if (ply >= MAX_PLY) return evaluate(pos, memory);
        const Memory::Entry& entry = memory.table[pos.key & memory.mask];
        int known = 0;
        if (entry.key == pos.key) {
            int found = settled(entry.data, alpha, beta, ply);
            if (found != UNKNOWN) return found;
            known = static_cast<int>(entry.data & MOVE);
        }
        int best = ply - MATE;
        int bound = UPPER;
        if (!checked) {
            best = evaluate(pos, memory, alpha, beta);
            if (best >= beta) return best;
            if (best > alpha) {
                alpha = best;
                bound = EXACT;
            }
        }
        int margin = best + 180;
        std::vector<int64_t>& moves = lists[ply];
        pos.moves(moves, !checked);
        order(moves, known, ply);
        const std::vector<int>& values = tables.values;
        while (!moves.empty()) {
            int64_t top = take_best(moves);
            int m = static_cast<int>(top & MOVE);
            if (!checked) {
                if (margin + values[m >> 16 & 7] + values[m >> 21 & 7] <= alpha || !pos.pays(m)) continue;
            }
            pos.push(m);
            int found = -quiesce(-beta, -alpha, ply + 1, pos.in_check_after(m));
            pos.pop();
            if (stopped) return 0;
            if (found > best) {
                best = found;
                if (found > alpha) {
                    alpha = found;
                    bound = EXACT;
                    known = m;
                    if (found >= beta) {
                        bound = LOWER;
                        break;
                    }
                }
            }
        }
        store(best, bound, 0, known, ply);
        return best;
    }

    // The score of the position for the side to move, looking `depth` moves ahead. Right when it lies between alpha and beta,
    // otherwise only a bound.
    int negamax(int depth, int alpha, int beta, int ply, bool checked, bool null) {
        if (ply > 0 && (pos.repeated(1) || (pos.quiet >= 100 && !checked) || pos.bare())) {
            lines[ply].clear();
            return 0;
        }
        if (checked) depth++;
        if (depth <= 0) return quiesce(alpha, beta, ply, checked);
        tick();
        if (stopped) return 0;
        std::vector<int>& line = lines[ply];
        line.clear();
        if (ply >= MAX_PLY) return evaluate(pos, memory);
        alpha = std::max(alpha, ply - MATE);           // a shorter mate is known already
        beta = std::min(beta, MATE - ply - 1);
        if (alpha >= beta) return alpha;
        bool wide = beta - alpha > 1;

        int known = 0;
        if (ply == 0) known = move;
        const Memory::Entry& entry = memory.table[pos.key & memory.mask];
        if (entry.key == pos.key) {
            int64_t data = entry.data;
            if (ply > 0) known = static_cast<int>(data & MOVE);
            if (!wide && (data >> 43 & 127) >= depth) {
                int found = settled(data, alpha, beta, ply);
                if (found != UNKNOWN) return found;
            }
        }

        int fixed = checked ? -MATE : evaluate(pos, memory);
        statics[ply + 2] = fixed;
        int better = fixed > statics[ply] && !checked ? 1 : 0;      // than at our last move: the plan works
        if (!wide && !checked && std::abs(beta) < MATED) {
            if (depth <= 7 && fixed - 75 * depth + 50 * better >= beta) return fixed;         // so good that a quiet move will do
            if (null && depth >= 3 && fixed >= beta && pos.has_pieces()) {
                // If we are still better after passing, a real move will be better as well.
                pos.push_null();
                int found = -negamax(depth - 4 - depth / 5 - std::min((fixed - beta) / 200, 2), -beta, 1 - beta, ply + 1, false, false);
                pos.pop_null();
                if (stopped) return 0;
                if (found >= beta) return std::min(found, MATED);
            }
        }
        if (known == 0 && depth >= 4) depth--;         // nothing known: a cheaper look first

        std::vector<int64_t>& moves = lists[ply];
        moves.clear();
        bool more = true;                              // are there moves that are not in the list yet?
        if (known) moves.push_back(FIRST << 28 | known);
        std::vector<int>& tried_here = tried[ply];
        tried_here.clear();
        int best = -MATE;
        int choice = 0;
        int bound = UPPER;
        int count = 0;
        while (true) {
            if (moves.empty()) {
                if (!more) break;
                more = false;
                pos.moves(moves, false);
                if (moves.empty()) return checked ? ply - MATE : 0;
                if (known) {
                    auto it = std::find(moves.begin(), moves.end(), known);
                    if (it != moves.end()) moves.erase(it);
                }
                order(moves, 0, ply);
                continue;
            }
            int64_t top = take_best(moves);
            int m = static_cast<int>(top & MOVE);
            int64_t rank = top >> 28;
            if (CAPTURE <= rank && rank < FIRST && !pos.pays(m)) {
                moves.push_back(top - ((CAPTURE - LOSING) << 28));     // the last ones to try
                continue;
            }
            count++;
            bool quiet = (m >> 16 & 255) == 0;
            if (best > -MATED && !checked && !wide) {
                if (quiet) {
                    if (depth <= 6 && count > (4 + 2 * depth * depth) * (1 + better)) continue;
                    if (depth <= 6 && fixed + 90 + 80 * depth <= alpha) continue;
                } else if (depth <= 4 && rank < KILLER) continue;      // loses material
            }
            pos.push(m);
            bool gives = pos.in_check_after(m);
            int found;
            if (count == 1) found = -negamax(depth - 1, -beta, -alpha, ply + 1, gives, true);
            else {
                int less = 0;
                if (depth >= 3 && count > 3 && rank < CAPTURE && !checked) {
                    less = reductions[std::min(depth, 63) << 6 | std::min(count, 63)];
                    if (wide || gives) less--;
                    if (!better) less++;
                    if (rank >= KILLER) less--;
                    else if (quiet) less -= static_cast<int>(floor_div(rank - QUIET, 6000));
                    less = std::min(std::max(less, 0), depth - 2);
                }
                found = -negamax(depth - 1 - less, -alpha - 1, -alpha, ply + 1, gives, true);
                if (found > alpha && less > 0) found = -negamax(depth - 1, -alpha - 1, -alpha, ply + 1, gives, true);
                if (found > alpha && found < beta) found = -negamax(depth - 1, -beta, -alpha, ply + 1, gives, true);
            }
            pos.pop();
            if (stopped) return 0;
            if (found > best) {
                best = found;
                if (found > alpha) {
                    alpha = found;
                    choice = m;
                    bound = EXACT;
                    line.clear();
                    line.push_back(m);
                    line.insert(line.end(), lines[ply + 1].begin(), lines[ply + 1].end());
                    if (ply == 0) {
                        move = m;
                        score = found;
                    }
                    if (found >= beta) {
                        bound = LOWER;
                        if (quiet) reward(m, tried_here, depth, ply);
                        break;
                    }
                }
            }
            if (quiet) tried_here.push_back(m);
        }

        store(best, bound, depth, choice ? choice : known, ply);
        return best;
    }

    // The score in an entry of the table when it answers the question of the search, else UNKNOWN
    static int settled(int64_t data, int alpha, int beta, int ply) {
        int found = static_cast<int>(data >> 27 & 65535) - 32768;
        if (found > MATED) found -= ply;               // the table counts the moves to mate from the position, the search from the root
        else if (found < -MATED) found += ply;
        int bound = static_cast<int>(data >> 50 & 3);
        return bound == EXACT || (bound == LOWER && found >= beta) || (bound == UPPER && found <= alpha) ? found : UNKNOWN;
    }

    // Remembers what was found out: age << 52 | bound << 50 | depth << 43 | score << 27 | best move
    void store(int found, int bound, int depth, int m, int ply) {
        uint64_t key = pos.key;
        Memory::Entry& entry = memory.table[key & memory.mask];
        int64_t old = entry.data;
        if (entry.key == key || old >> 52 != memory.age || depth + 3 >= (old >> 43 & 127)) {
            if (found > MATED) found += ply;
            else if (found < -MATED) found -= ply;
            entry.key = key;
            entry.data = memory.age << 52 | int64_t{bound} << 50 | int64_t{depth} << 43 | int64_t{found + 32768} << 27 | m;
        }
    }

    // A quiet move refuted the last one: try it earlier next time, and those that came before it later.
    void reward(int m, const std::vector<int>& before, int depth, int ply) {
        if (killers[2 * ply] != m) {
            killers[2 * ply + 1] = killers[2 * ply];
            killers[2 * ply] = m;
        }
        const auto& board = pos.board;
        std::vector<int>& history = memory.history;
        int bonus = std::min(depth * depth * 16, 1600);
        int i = board[m & 255] << 8 | (m >> 8 & 255);
        history[i] += bonus - static_cast<int>(floor_div(int64_t{history[i]} * bonus, 16384));
        for (int t : before) {
            i = board[t & 255] << 8 | (t >> 8 & 255);
            history[i] -= bonus + static_cast<int>(floor_div(int64_t{history[i]} * bonus, 16384));
        }
    }

    // Looks deeper and deeper until the time is over. Returns the depth that was completed.
    int run(int max_depth) {
        bool checked = pos.in_check();
        int done = 0;
        std::vector<int> pv;
        for (int depth = 1; depth <= max_depth; depth++) {
            // The score will be close to the last one. If it is outside of the window, look again with a wider one.
            int width = 25;
            int low = depth < 5 ? -MATE : score - width;
            int high = depth < 5 ? MATE : score + width;
            int found;
            while (true) {
                found = negamax(depth, low, high, 0, checked, false);
                if (stopped) break;
                width *= 4;
                if (found <= low) low = std::max(found - width, -MATE);
                else if (found >= high) high = std::min(found + width, MATE);
                else break;
            }
            if (!lines[0].empty() && lines[0][0] == move) pv = lines[0];
            if (stopped) break;
            done = depth;
            score = found;
            if (std::abs(found) > MATED && depth > MATE - std::abs(found)) break;      // the shortest mate is found
        }
        lines[0] = !pv.empty() && pv[0] == move ? pv : std::vector<int>{move};
        return done;
    }
};

// Finds a good move in at most max_ms milliseconds; 0 means without a clock, only limited by max_depth, and then the result
// depends on nothing else.
SearchResult search(Position& pos, int max_ms, int max_depth = 64) {
    double start = perf_counter();
    SearchResult result;
    std::vector<int64_t> legal = pos.legal_moves();
    if (legal.empty()) {
        if (pos.in_check()) result.score = -MATE;
        return result;
    }
    if (!pos.memory || max_ms <= 0) {                  // without a clock, start from nothing to get equal results
        pos.memory = std::make_unique<Memory>(max_ms >= 1000 || (max_ms <= 0 && max_depth > 7) ? 20 : 17);
    }
    Memory& memory = *pos.memory;
    memory.age = (memory.age + 1) % 64;
    for (int& h : memory.history) h = static_cast<int>(floor_div(h, 8));
    auto s = std::make_unique<Search>(pos, memory, max_ms > 0 ? start + max_ms / 1000.0 : 0.0);
    s->move = static_cast<int>(legal[0]);
    s->lines[0] = {static_cast<int>(legal[0])};
    max_depth = std::min(std::max(max_depth, 1), MAX_PLY - 10);
    if (legal.size() == 1 && max_ms > 0) max_depth = std::min(max_depth, 6);   // nothing to think about
    result.depth = s->run(max_depth);
    result.move = s->move;
    result.score = s->score;
    if (s->score > MATED) result.mate = (MATE - s->score + 1) / 2;
    else if (s->score < -MATED) result.mate = -((MATE + s->score) / 2);
    result.nodes = s->nodes;
    result.pv = s->lines[0];
    result.ms = static_cast<int64_t>((perf_counter() - start) * 1000);
    return result;
}

}  // namespace

// -------------------------------------------------------------------------------------------------------------- benchmark
// Searches without a clock, to a fixed depth: the result depends on nothing else, so every language must visit exactly the same
// positions. Then perft, which counts all sequences of moves: the rules, push and pop.

int main() {
    const std::vector<std::string> fens = {
        START, "r3k2r/p1ppqpb1/bn2pnp1/3PN3/1p2P3/2N2Q1p/PPPBBPPP/R3K2R w KQkq - 0 1", "8/2p5/3p4/KP5r/1R3p1k/8/4P1P1/8 w - - 0 1",
        "r1bq1rk1/pp2ppbp/2np1np1/8/3NP3/2N1BP2/PPPQ2PP/R3KB1R w KQ - 3 9", "2rq1rk1/pp1bppbp/3p1np1/8/3NP3/1BN1BP2/PPPQ2PP/2KR3R b - - 8 12",
        "8/8/1p1k2p1/p1p2p1p/P1P2P1P/1P1K2P1/8/8 w - - 0 1", "r2q1rk1/1b2bppp/p1n1pn2/1p6/3P4/1BN2N2/PP2QPPP/R1BR2K1 w - - 0 13"};
    const int depth = 11;
    const std::vector<std::pair<std::string, int>> perfts = {{START, 5}, {fens[1], 4}};

    int64_t total = 0;
    for (const std::string& fen : fens) {
        Position pos = parse_fen(fen);
        SearchResult r = search(pos, 0, depth);
        total += r.nodes;
        std::cout << move_uci(r.move.value()) << ' ' << r.score << ' ' << r.depth << ' ' << r.nodes << '\n';
    }
    std::cout << total << " positions searched\n";
    for (const auto& [fen, plies] : perfts) {
        Position pos = parse_fen(fen);
        std::cout << "perft " << plies << ' ' << perft(pos, plies) << '\n';
    }
}
