// The chess benchmark of main.cyp in C++ tuned by an expert: bench/chess/engine.hpp of 19:01 (the same rules, tables, evaluation and search,
// function by function, visiting exactly the same positions) without what the benchmark does not use (opening book, weaker levels,
// SAN, outcome), and the same main as the other versions. What differs from ordinary.cpp is how a C++ expert would do it: fixed
// arrays instead of lists, 32 or 8 bits where the values fit, tables that the compiler computes, no allocation during a search, code
// of its own for each colour, kind of piece and direction (templates), and the table of known positions is fetched into the cache
// before it is needed and kept from search to search.
//
// THE BOARD is 16 x 16 with the 8 x 8 squares in the middle and OFF around them. square = 64 + 16 * rank + file, a1 = 64.
// A PIECE is kind + colour; a kind has bit 4 when it slides, with bit 1 for diagonals and bit 2 for straight lines.
// A MOVE is from | to << 8 | captured piece << 16 | kind after promotion << 21 | special << 24.
// A SCORE of the evaluation is middlegame * 2**16 + endgame.
#include <cstdio>
#include <algorithm>
#include <chrono>
#include <cstdint>
#include <cstdlib>
#include <memory>
#include <new>
#include <optional>
#include <stdexcept>
#include <string>
#include <string_view>
#include <type_traits>
#include <utility>
#include <vector>

namespace chess {

using Move = int32_t;

inline constexpr std::string_view START = "rnbqkbnr/pppppppp/8/8/8/8/PPPPPPPP/RNBQKBNR w KQkq - 0 1";

inline constexpr int PAWN = 1, KNIGHT = 2, KING = 3, BISHOP = 5, ROOK = 6, QUEEN = 7;
inline constexpr int WHITE = 8, BLACK = 16, OFF = 32;
inline constexpr std::string_view LETTERS = " PNK.BRQ";      // LETTERS[kind]
inline constexpr int DOUBLE = 1, EN_PASSANT = 2, CASTLE = 3; // special moves

inline constexpr int MATE = 30000;                           // the score of being mated is ply - MATE
inline constexpr int MATED = 29000;                          // anything beyond this is a forced mate
inline constexpr int MAX_PLY = 100;
inline constexpr int64_t HALF = int64_t{1} << 39;            // makes the lower 40 bits of Position.score positive
inline constexpr int MAX_MOVES = 440;                        // more than 15 queens and a king can have

// a // b of Python for b > 0: rounds down
constexpr int floor_div(int a, int b) { return a / b - (a % b < 0); }

// A list of at most N numbers. The items are not initialised.
template <class T, int N>
struct List {
    int32_t n;
    T items[N];

    List() : n(0) {}
    int size() const { return n; }
    bool empty() const { return n == 0; }
    void clear() { n = 0; }
    void append(T x) { items[n++] = x; }
    T operator[](int i) const { return items[i]; }
    T& operator[](int i) { return items[i]; }
    void remove(T x) {                                       // the last item gets its place
        T* found = std::find(items, items + n, x);
        if (found != items + n) *found = items[--n];
    }
    const T* begin() const { return items; }
    const T* end() const { return items + n; }
};

using MoveList = List<int64_t, MAX_MOVES>;                   // 64 bits: the search adds the rank of a move above bit 28

// Takes the highest number out of a list; the last one gets its place.
inline int64_t take_best(MoveList& moves) {
    int64_t top = moves.items[0];
    int64_t* at = moves.items;
    for (int64_t *p = moves.items + 1, *end = moves.items + moves.n; p < end; p++) {
        at = *p > top ? p : at;                              // without a branch: nobody can foresee it
        top = std::max(top, *p);
    }
    *at = moves.items[--moves.n];
    return top;
}

// ------------------------------------------------------------------------------------------------------------------ weights
// For the files a to d (the others mirror them), from the eighth rank down: on the left the middlegame, on the right the endgame

inline constexpr int16_t PAWN_SQUARES[64] = {
       0,    0,    0,    0,      0,    0,    0,    0,
       1,   50,   62,   65,     73,   45,   23,   55,
      -4,    8,   32,   28,     21,   22,   -2,   -1,
     -24,   -6,  -12,    7,     -6,   -3,  -25,  -25,
     -28,  -17,  -14,    4,    -12,  -13,  -24,  -26,
     -26,   -6,  -21,  -15,    -15,  -21,  -18,  -20,
     -32,   -4,  -23,  -29,     -7,   -8,   -6,   -7,
       0,    0,    0,    0,      0,    0,    0,    0};
inline constexpr int16_t KNIGHT_SQUARES[64] = {
    -126,  -60,  -58,  -22,    -75,   -7,   -1,   16,
     -16,  -13,   31,   21,    -20,    0,   -8,   26,
      22,   28,   14,   34,    -15,   19,   32,   13,
      19,   18,   46,   35,    -13,    7,   23,   30,
       8,    0,   20,   25,     24,   18,   14,   24,
     -13,    8,   14,   13,    -17,   -3,   -4,   25,
      -1,    2,    0,   12,    -23,   -4,   10,   -4,
     -77,   -6,   12,   -3,    -31,  -29,  -43,   -3};
inline constexpr int16_t BISHOP_SQUARES[64] = {
      -6,  -32,  -44,  -21,      4,   -9,   10,    0,
     -14,  -27,  -21,   12,     -5,   16,   26,    3,
     -19,   24,   17,   13,    -13,    8,    3,    4,
       5,    0,    8,   23,     -5,   -2,    6,   21,
       5,  -11,    8,    7,      1,   19,    1,   13,
       3,   16,    7,    0,    -11,   -3,    3,    7,
      14,   19,   12,    1,    -24,  -17,   -8,    1,
      17,   -1,   -9,  -12,    -25,  -15,   -8,    0};
inline constexpr int16_t ROOK_SQUARES[64] = {
      48,   36,   29,   52,     -4,    5,   14,   -3,
      -7,  -12,   23,   34,     19,   17,    9,    1,
       1,    5,   29,   13,     15,    7,    3,    9,
     -15,    4,    5,   -5,      4,   -4,   10,    5,
     -14,  -31,  -20,   -8,      6,   10,   14,    3,
     -39,  -24,  -25,  -16,     -5,   -8,    5,   -4,
     -36,  -25,   -3,   -9,    -17,  -13,  -17,  -17,
      -7,   -4,    8,    9,     -9,  -19,  -16,  -16};
inline constexpr int16_t QUEEN_SQUARES[64] = {
     -32,   17,   40,   25,     19,    2,   25,   14,
      -8,   -4,  -12,    0,      9,   25,   32,   17,
      -6,   12,   13,    1,     16,    6,   33,   38,
      -1,   -6,  -10,    8,     10,   15,   24,   16,
      -7,  -21,   -9,   -9,    -20,   30,   26,   17,
      -8,   10,   -3,    3,    -11,  -37,  -13,  -14,
     -16,    0,   10,   13,    -13,  -45,  -32,  -32,
       1,  -10,    1,    7,    -38,  -30,  -38,  -46};
inline constexpr int16_t KING_SQUARES[64] = {
     -18,    2,    6,  -22,    -96,  -40,   -2,  -34,
      13,   23,    4,    9,      2,   18,   19,   32,
      27,   21,   21,  -12,     12,   37,   22,   27,
     -30,  -18,  -33,  -14,     -4,   24,   20,   29,
     -24,  -33,  -25,  -48,      3,   15,   20,   28,
     -19,  -12,    2,  -22,     -6,    6,   13,   13,
      57,   38,    9,  -19,    -31,  -12,    0,    7,
      43,   48,   20,   16,    -43,  -37,  -25,  -26};
//                                      -    P    N  K  -    B    R    Q
inline constexpr int MIDDLE_VALUES[8] = {0,  91, 323, 0, 0, 340, 463, 983};
inline constexpr int END_VALUES[8]    = {0, 118, 295, 0, 0, 318, 544, 997};

// By the number of squares that a piece can go to: in the first row the middlegame, in the second the endgame
inline constexpr int16_t KNIGHT_MOBILITY[2][9] = {
    {-18, -12, -8, -5, -1, 2, 7, 13, 15},
    {-50, -24, -10, 4, 13, 17, 17, 18, 19}};
inline constexpr int16_t BISHOP_MOBILITY[2][14] = {
    {-26, -19, -15, -9, -5, -5, 1, 0, 1, 4, 3, 11, 15, 23},
    {-34, -22, -17, -14, -8, 3, 6, 9, 13, 15, 21, 20, 16, 14}};
inline constexpr int16_t ROOK_MOBILITY[2][15] = {
    {-23, -16, -12, -9, -7, -4, -8, -2, 4, 1, 4, 8, 11, 8, 18},
    {-60, -22, -21, -11, -5, -4, 9, 9, 8, 14, 20, 19, 23, 23, 21}};
inline constexpr int16_t QUEEN_MOBILITY[2][28] = {
    {-20, -14, -14, -14, -13, -11, -10, -8, -6, -4, 1, -2, -4, -2, 3, 6, 7, 4, 4, 8, 8, 12, 8, 20, 17, 23, 24, 26},
    {-105, -94, -85, -86, -77, -59, -47, -32, -33, -20, -25, 8, 20, 18, 17, 28, 32, 43, 49, 57, 53, 60, 63, 60, 79, 90, 103, 109}};

constexpr int32_t pair(int middle, int end) { return middle * 65536 + end; }
constexpr int middlegame(int32_t score) { return (score + 32768) >> 16; }
constexpr int endgame(int32_t score) { return static_cast<int16_t>(score); }

inline constexpr int32_t BISHOP_PAIR = pair(21, 56);
inline constexpr int32_t TEMPO = pair(15, 4);
//                     what a piece attacks: pawn, knight, king, bishop, rook, queen
inline constexpr int32_t KNIGHT_ATTACKS[6] = {pair(-3, 7), 0, 0, pair(21, 20), pair(46, 12), pair(33, 14)};
inline constexpr int32_t BISHOP_ATTACKS[6] = {pair(-1, 8), pair(8, 22), 0, 0, pair(31, 29), pair(41, 11)};
inline constexpr int32_t ROOK_ATTACKS[6] = {pair(-4, 11), pair(0, 12), 0, pair(6, 8), 0, pair(49, 8)};
inline constexpr int32_t QUEEN_ATTACKS[6] = {pair(0, 6), pair(1, -8), 0, pair(-3, 12), pair(-7, 23), 0};
inline constexpr int32_t THREATENED = pair(-42, -39);        // a piece that a pawn attacks
inline constexpr int32_t GUARDED = pair(7, 14);              // a knight or bishop that a pawn protects
inline constexpr int32_t ROOK_OPEN_FILE = pair(32, 0);
inline constexpr int32_t ROOK_HALF_OPEN_FILE = pair(18, 5);
inline constexpr int32_t ISOLATED = pair(-8, -7);
inline constexpr int32_t DOUBLED = pair(-2, -24);
inline constexpr int32_t BACKWARD = pair(-3, -7);
inline constexpr int32_t CONNECTED[8] = {0, pair(3, -7), pair(5, 6), pair(8, 8), pair(15, 19), pair(51, 34), pair(110, 108), 0};    // by rank
inline constexpr int32_t PASSED[8] = {0, pair(3, -1), pair(2, 0), pair(24, 26), pair(25, 58), pair(31, 87), pair(88, 104), 0};
inline constexpr int32_t PASSED_FREE[8] = {0, pair(-9, 16), pair(-13, 14), pair(-18, 18), pair(6, 25), pair(19, 48), pair(69, 74), 0};
inline constexpr int32_t KING_NEAR_PASSED[8] = {0, 0, 2, 5, 9, 12, 12, 0};         // endgame, for each step that our king is closer
inline constexpr int32_t SHELTER[8] = {pair(-32, 0), pair(1, 0), pair(-5, 0), pair(-13, 0), pair(-20, 0), pair(-10, 0), pair(-18, 0), pair(-26, 0)};
inline constexpr int32_t STORM[8] = {pair(-16, 0), 0, pair(6, 0), pair(-8, 0), pair(-15, 0), pair(-18, 0), pair(-17, 0), 0};
inline constexpr int32_t ATTACK[8] = {0, 0, 8, 0, 0, 7, 10, 11};                   // danger for each square next to the king

// ---------------------------------------------------------------------------------------------------------------- the tables

// King moves from one square to another
constexpr int distance(int a, int b) {
    int ranks = (a >> 4) - (b >> 4), files = (a & 15) - (b & 15);
    return std::max(ranks < 0 ? -ranks : ranks, files < 0 ? -files : files);
}

// The directions in which a piece goes, by its kind
template <int kind> inline constexpr int WAYS[] = {1, -1, 16, -16, 17, 15, -15, -17};        // king and queen
template <> inline constexpr int WAYS<KNIGHT>[] = {33, 31, 18, 14, -14, -18, -31, -33};
template <> inline constexpr int WAYS<BISHOP>[] = {17, 15, -15, -17};
template <> inline constexpr int WAYS<ROOK>[] = {1, -1, 16, -16};

#define INLINE __attribute__((always_inline))

// f(direction) for all directions of a kind, in this order. There is no loop: every direction gets code and branches of its own.
template <int kind, class F>
[[gnu::always_inline]] inline void each_way(F f) {
    [&]<size_t... i>(std::index_sequence<i...>) INLINE { (f(WAYS<kind>[i]), ...); }(std::make_index_sequence<std::size(WAYS<kind>)>());
}
// Is f(direction) true for one of them? The others are not asked any more.
template <int kind, class F>
[[gnu::always_inline]] inline bool any_way(F f) {
    return [&]<size_t... i>(std::index_sequence<i...>) INLINE { return (f(WAYS<kind>[i]) || ...); }(std::make_index_sequence<std::size(WAYS<kind>)>());
}

// Numbers that never change, computed by the compiler
struct Tables {
    int32_t squares[64] = {};
    uint8_t rights[256] = {};                                // what a move from or to a square leaves of the castling rights
    int8_t step[257] = {};                                   // step[b - a + 128]: the direction that leads from a to b, or 0
    int8_t sight[257] = {};                                  // what sees b from a on an empty board: 6, 5, KNIGHT or 0
    uint64_t keys[32 * 256] = {};                            // keys[piece << 8 | square]
    uint64_t extra_keys[512] = {};                           // by castling rights, 16 + square of en passant, 511: Black to move
    int32_t values[8] = {0, MIDDLE_VALUES[1], MIDDLE_VALUES[2], 10000, 0, MIDDLE_VALUES[5], MIDDLE_VALUES[6], MIDDLE_VALUES[7]};
    int32_t phases[8] = {0, 0, 1, 0, 0, 1, 2, 4};
    int64_t worth[32 * 256] = {};                            // worth[piece << 8 | square], from bit 40 up the phase
    int16_t zone[257] = {};                                  // zone[square - enemy king + 128]: 1 a square, 256 next to the king
    int32_t mobility[256] = {};                              // mobility[kind << 5 | squares]
    int32_t attacks[64] = {};                                // attacks[kind << 3 | kind of the attacked piece]

    constexpr Tables() {
        for (int i = 0; i < 64; i++) squares[i] = 64 + 16 * (i >> 3) + (i & 7);
        for (uint8_t& r : rights) r = 15;
        constexpr int corners[6][2] = {{64, 2}, {71, 1}, {176, 8}, {183, 4}, {68, 3}, {180, 12}};
        for (auto& [corner, lost] : corners) rights[corner] = 15 - lost;

        for (int n = 1; n < 8; n++) {
            for (int d : WAYS<KING>) step[128 + n * d] = static_cast<int8_t>(d);
            for (int d : WAYS<ROOK>) sight[128 + n * d] = 6;
            for (int d : WAYS<BISHOP>) sight[128 + n * d] = 5;
        }
        for (int d : WAYS<KNIGHT>) sight[128 + d] = KNIGHT;

        uint64_t seed = 20260917;
        auto next = [&seed] { return seed = seed * 48271 % 2147483647; };
        auto key = [&next] { uint64_t high = next(); return high << 31 | next(); };
        for (uint64_t& k : extra_keys) k = key();
        for (uint64_t& k : keys) k = key();

        for (int16_t& z : zone) z = 1;
        for (int d : WAYS<KING>) zone[128 + d] += 256;
        zone[128] += 256;

        auto mobile = [this]<size_t N>(int kind, const int16_t (&numbers)[2][N]) {
            for (size_t n = 0; n < N; n++) mobility[kind << 5 | n] = pair(numbers[0][n], numbers[1][n]);
        };
        mobile(KNIGHT, KNIGHT_MOBILITY);
        mobile(BISHOP, BISHOP_MOBILITY);
        mobile(ROOK, ROOK_MOBILITY);
        mobile(QUEEN, QUEEN_MOBILITY);
        constexpr int victims[6] = {PAWN, KNIGHT, KING, BISHOP, ROOK, QUEEN};
        for (int i = 0; i < 6; i++) {
            attacks[KNIGHT << 3 | victims[i]] = KNIGHT_ATTACKS[i];
            attacks[BISHOP << 3 | victims[i]] = BISHOP_ATTACKS[i];
            attacks[ROOK << 3 | victims[i]] = ROOK_ATTACKS[i];
            attacks[QUEEN << 3 | victims[i]] = QUEEN_ATTACKS[i];
        }

        put(PAWN, PAWN_SQUARES);
        put(KNIGHT, KNIGHT_SQUARES);
        put(BISHOP, BISHOP_SQUARES);
        put(ROOK, ROOK_SQUARES);
        put(QUEEN, QUEEN_SQUARES);
        put(KING, KING_SQUARES);
    }

    constexpr void put(int kind, const int16_t (&numbers)[64]) {
        for (int square : squares) {
            int rank = (square >> 4) - 4;
            int file = std::min(square & 15, 7 - (square & 15));
            int row = 8 * (7 - rank);
            int64_t value = pair(MIDDLE_VALUES[kind] + numbers[row + file], END_VALUES[kind] + numbers[row + 4 + file]);
            int64_t phase = int64_t{phases[kind]} << 40;
            worth[(WHITE | kind) << 8 | square] = phase + value;
            worth[(BLACK | kind) << 8 | (square ^ 0xF0)] = phase - value;
        }
    }
};

alignas(64) inline constexpr Tables tables;

// How much less deep to look at the later moves: about log(depth) * log(number of the move) / 2
struct Reductions {
    int32_t by[64 * 64] = {};
    constexpr Reductions() {
        double a = 0;
        for (int depth = 1; depth < 64; depth++) {
            a += 1.0 / depth;
            double b = 0;
            for (int n = 1; n < 64; n++) {
                b += 1.0 / n;
                by[depth << 6 | n] = static_cast<int32_t>(0.4 + (a - 0.58) * (b - 0.58) / 2.2);
            }
        }
    }
};
inline constexpr Reductions reductions;

// ------------------------------------------------------------------------------------------------------------------- memory

// What the search keeps from one move to the next
struct Memory {
    struct Known { uint64_t key; int64_t data; };                                  // what is known about a position (see Search::store)
    struct Pawns { uint64_t key; uint64_t passed; int32_t score; int32_t files; }; // score, passed pawns, files with pawns
    struct Score { uint64_t key; int64_t score; };                                 // score of evaluate()

    // The table of known positions. New memory comes from the system page by page, and every page costs a trap and has to be
    // cleared: for a short search that takes longer than the search. So each thread keeps the last table for the next search.
    class Table {
        struct Free { void operator()(void* p) const { std::free(p); } };
        struct Block {
            std::unique_ptr<Known[], Free> items;
            size_t size = 0;
        };
        static Block& spare() {
            static thread_local Block block;
            return block;
        }
        Block block;

    public:
        explicit Table(size_t size) {
            if (spare().size == size) {
                std::swap(block, spare());
                std::fill_n(block.items.get(), size, Known{});
            } else {
                block.items.reset(static_cast<Known*>(std::calloc(size, sizeof(Known))));
                if (!block.items) throw std::bad_alloc();
                block.size = size;
            }
        }
        ~Table() { std::swap(block, spare()); }
        Table(const Table&) = delete;
        Table& operator=(const Table&) = delete;
        Known& operator[](size_t i) const { return block.items[i]; }
    };

    uint64_t mask;
    Table table;
    Pawns pawns[1 << 12] = {};
    Score scores[1 << 14] = {};
    int32_t history[32 * 256] = {};                          // success of quiet moves: history[piece << 8 | to]
    int64_t age = 0;

    explicit Memory(int bits) : mask((uint64_t{1} << bits) - 1), table(size_t{1} << bits) {}
};

// ------------------------------------------------------------------------------------------------------------- the position

inline std::string square_name(int square) { return {"abcdefgh"[square & 15], "12345678"[(square >> 4) - 4]}; }

// The board and the moves that led to it. push and pop change it in place.
struct Position {
    struct Past { uint64_t key; uint64_t pawn_key; int64_t score; Move move; int32_t quiet; int32_t castling; int32_t ep; };

    alignas(64) uint8_t board[256];
    uint8_t men[48] = {};                                    // the men of a colour: men[2 * colour], the king, and count - 1 more
    int32_t count[32] = {};
    uint8_t place[256] = {};                                 // the index of a man in `men`
    int8_t pinned[256] = {};                                 // only used by moves(), zero between the calls
    int32_t us = WHITE;                                      // side to move
    int32_t castling = 0;
    int32_t ep = 0;                                          // the square behind a pawn that can be taken en passant, or 0
    int32_t quiet = 0;                                       // moves of both sides since a capture or a pawn move
    int32_t number = 1;
    uint64_t key = 0;                                        // identifies the position (board, side, castling, en passant)
    uint64_t pawn_key = 0;                                   // the same for pawns and kings only
    int64_t score = 0;                                       // sum of Tables.worth
    std::vector<Past> past = std::vector<Past>(512);         // what a move destroys: the first `plies` items count
    int32_t plies = 0;
    std::unique_ptr<Memory> memory;                          // what the search remembers from move to move

    Position() {
        std::fill(std::begin(board), std::end(board), OFF);
        for (int square : tables.squares) board[square] = 0;
    }

    Past& remember() {                                       // the place for what the next move destroys
        if (plies == static_cast<int32_t>(past.size())) [[unlikely]] past.resize(2 * past.size());
        return past[plies++];
    }

    bool white() const { return us == WHITE; }

    void put(int square, int piece) {
        int colour = piece & 24;
        int index = 2 * colour + count[colour];
        if ((piece & 7) == KING) {                           // the king comes first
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
    template <int them>
    bool attacked(int square) const {
        auto slider = [&](int d, int want) INLINE {
            int s = square + d;
            while (board[s] == 0) s += d;
            return (board[s] & want) == want;
        };
        if (any_way<ROOK>([&](int d) INLINE { return slider(d, them | 6); })) return true;
        if (any_way<BISHOP>([&](int d) INLINE { return slider(d, them | 5); })) return true;
        if (any_way<KNIGHT>([&](int d) INLINE { return board[square + d] == (them | KNIGHT); })) return true;
        constexpr int back = them == WHITE ? -16 : 16;
        if (board[square + back - 1] == (them | PAWN) || board[square + back + 1] == (them | PAWN)) return true;
        return distance(square, men[2 * them]) == 1;
    }

    bool attacked(int square, int them) const { return them == WHITE ? attacked<WHITE>(square) : attacked<BLACK>(square); }

    bool in_check() const { return attacked(men[2 * us], us ^ 24); }

    // The same after the move m, when only this move can have caused it
    bool in_check_after(Move m) const {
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
        int a = m & 255;                                     // does a piece behind the one that moved see the king now?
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
        int from = 0;
        if (any_way<KNIGHT>([&](int d) INLINE { return board[from = square + d] == (colour | KNIGHT); })) return from;
        int queen = 0;
        auto slider = [&](int d, int piece) INLINE {
            from = square + d;
            while (board[from] == 0) from += d;
            if (board[from] == (colour | QUEEN)) queen = from;
            return board[from] == piece;
        };
        if (any_way<BISHOP>([&](int d) INLINE { return slider(d, colour | BISHOP); })) return from;
        if (any_way<ROOK>([&](int d) INLINE { return slider(d, colour | ROOK); })) return from;
        if (queen) return queen;
        int king = men[2 * colour];
        return distance(square, king) == 1 ? king : 0;
    }

    // Does a capture lose no material when both sides go on taking on that square, the cheapest piece first?
    bool pays(Move m) {
        const int32_t* values = tables.values;
        int a = m & 255;
        int b = m >> 8 & 255;
        int gain = values[board[a] & 7] - values[m >> 16 & 7];
        if (gain <= 0 || m >> 21 > 0) return true;
        int side = us;
        bool pays = true;
        List<int32_t, 40> lifted;
        while (true) {
            lifted.append(board[a] << 8 | a);                // what stood behind this piece can take now
            board[a] = 0;
            side ^= 24;
            a = least(b, side);
            if (a == 0) break;
            pays = !pays;
            gain = values[board[a] & 7] - gain;
            if (gain < (pays ? 1 : 0)) break;
        }
        for (int x : lifted) board[x & 255] = x >> 8;
        return pays;
    }

    // ---------------------------------------------------------------- moves

    // Puts the legal moves into `list`; with `noisy` only captures and promotions to a queen.
    void moves(MoveList& list, bool noisy) {
        if (us == WHITE) noisy ? moves<WHITE, true>(list) : moves<WHITE, false>(list);
        else noisy ? moves<BLACK, true>(list) : moves<BLACK, false>(list);
    }
    template <int us, bool noisy>
    void moves(MoveList& list) {
        int64_t* out = list.items;                           // where the next move goes
        constexpr int them = us ^ 24;
        int king = men[2 * us];

        // From the king outwards: which enemy pieces give check, which of our pieces are pinned to a line?
        int checks = 0;
        int checker = 0;
        int pins = 0;
        each_way<KING>([&](int d) INLINE {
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
        });
        each_way<KNIGHT>([&](int d) INLINE {
            if (board[king + d] == (them | KNIGHT)) {
                checks++;
                checker = king + d;
            }
        });
        constexpr int up = us == WHITE ? 16 : -16;
        for (int d : {up - 1, up + 1}) {
            if (board[king + d] == (them | PAWN)) {
                checks++;
                checker = king + d;
            }
        }

        if (checks < 2) {
            constexpr int last = us == WHITE ? 176 : 64;     // first square of the rank where pawns promote
            constexpr int home = us == WHITE ? 80 : 160;     // and of the rank where they start
            int first = 2 * us;
            for (int i = first + 1, end = first + count[us]; i < end; i++) {
                int a = men[i];
                int kind = board[a] & 7;
                int pin = pinned[a];
                if (kind == PAWN) {
                    int b = a + up;
                    if (board[b] == 0 && (pin == 0 || pin == up || pin == -up)) {
                        if ((b & 240) == last) {
                            *out++ = QUEEN << 21 | b << 8 | a;
                            if (!noisy) {
                                for (int into : {BISHOP, ROOK, KNIGHT}) *out++ = into << 21 | b << 8 | a;
                            }
                        } else if (!noisy) {
                            *out++ = b << 8 | a;
                            if ((a & 240) == home && board[b + up] == 0) *out++ = DOUBLE << 24 | (b + up) << 8 | a;
                        }
                    }
                    for (int d : {up - 1, up + 1}) {
                        b = a + d;
                        if (board[b] & them && (pin == 0 || pin == d || pin == -d)) {
                            int take = board[b] << 16 | b << 8 | a;
                            if ((b & 240) == last) {
                                *out++ = QUEEN << 21 | take;
                                if (!noisy) {
                                    for (int into : {BISHOP, ROOK, KNIGHT}) *out++ = into << 21 | take;
                                }
                            } else *out++ = take;
                        } else if (b == ep && b > 0 && ep_legal(a)) *out++ = EN_PASSANT << 24 | (them | PAWN) << 16 | b << 8 | a;
                    }
                } else if (kind == KNIGHT) {
                    if (pin == 0) {
                        each_way<KNIGHT>([&](int d) INLINE {
                            int target = board[a + d];
                            if (target & them) *out++ = target << 16 | (a + d) << 8 | a;
                            else if (target == 0 && !noisy) *out++ = (a + d) << 8 | a;
                        });
                    }
                } else {
                    auto slide = [&](int d) INLINE {
                        if (pin != 0 && pin != d && pin != -d) return;
                        int b = a + d;
                        while (board[b] == 0) {
                            if (!noisy) *out++ = b << 8 | a;
                            b += d;
                        }
                        if ((board[b] & (us | OFF)) == 0) *out++ = board[b] << 16 | b << 8 | a;
                    };
                    if (kind == BISHOP) each_way<BISHOP>(slide);
                    else if (kind == ROOK) each_way<ROOK>(slide);
                    else each_way<QUEEN>(slide);
                }
            }
        }

        if (pins > 0) {
            each_way<KING>([&](int d) INLINE {
                int s = king + d;
                while (board[s] == 0) s += d;
                pinned[s] = 0;
            });
        }

        if (checks == 1) {
            // A capture of the piece that gives check, or a move between it and the king
            int line = tables.step[checker - king + 128];
            int far = std::abs(checker - king);
            int64_t* kept = list.items;
            for (int64_t* p = list.items; p != out; p++) {
                Move m = static_cast<Move>(*p);
                int b = m >> 8 & 255;
                if (b == checker || m >> 24 == EN_PASSANT || (line != 0 && tables.step[b - king + 128] == line && std::abs(b - king) < far)) *kept++ = m;
            }
            out = kept;
        }

        board[king] = 0;                                     // the king does not hide the squares behind it
        each_way<KING>([&](int d) INLINE {
            int b = king + d;
            int target = board[b];
            if ((target & them || (target == 0 && !noisy)) && !attacked<them>(b)) *out++ = target << 16 | b << 8 | king;
        });
        board[king] = us | KING;
        if (checks == 0 && !noisy && castling & (us == WHITE ? 3 : 12)) {
            int right = us == WHITE ? castling : castling >> 2;
            if (right & 1 && board[king + 1] == 0 && board[king + 2] == 0) {
                if (!attacked<them>(king + 1) && !attacked<them>(king + 2)) *out++ = CASTLE << 24 | (king + 2) << 8 | king;
            }
            if (right & 2 && board[king - 1] == 0 && board[king - 2] == 0 && board[king - 3] == 0) {
                if (!attacked<them>(king - 1) && !attacked<them>(king - 2)) *out++ = CASTLE << 24 | (king - 2) << 8 | king;
            }
        }
        list.n = static_cast<int32_t>(out - list.items);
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

    MoveList legal_moves() {
        MoveList out;
        moves(out, false);
        return out;
    }

    // Plays a legal move
    void push(Move m) {
        const uint64_t* keys = tables.keys;
        const int64_t* worth = tables.worth;
        int us = this->us;
        int them = us ^ 24;
        int a = m & 255;
        int b = m >> 8 & 255;
        int taken = m >> 16 & 31;
        int special = m >> 24;
        int piece = board[a];
        remember() = {key, pawn_key, score, m, quiet, castling, ep};
        uint64_t key = this->key ^ tables.extra_keys[511] ^ tables.extra_keys[castling];
        if (ep) key ^= tables.extra_keys[16 + ep];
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
            key ^= keys[taken << 8 | c];
            if ((taken & 7) == PAWN) pawn_key ^= keys[taken << 8 | c];
            score -= worth[taken << 8 | c];
            quiet = 0;
        }

        int i = place[a];
        men[i] = b;
        place[b] = i;
        board[a] = 0;
        key ^= keys[piece << 8 | a];
        score -= worth[piece << 8 | a];
        int kind = piece & 7;
        if (kind == PAWN || kind == KING) pawn_key ^= keys[piece << 8 | a];
        int promoted = m >> 21 & 7;
        if (promoted) piece = us | promoted;
        board[b] = piece;
        key ^= keys[piece << 8 | b];
        score += worth[piece << 8 | b];
        ep = 0;
        if (kind == KING) {
            pawn_key ^= keys[piece << 8 | b];
            if (special == CASTLE) key ^= move_rook(b > a ? b + 1 : b - 2, b > a ? b - 1 : b + 1);
        } else if (kind == PAWN) {
            quiet = 0;
            if (promoted == 0) pawn_key ^= keys[piece << 8 | b];
        }
        castling &= tables.rights[a] & tables.rights[b];
        if (us == BLACK) number++;
        this->us = them;
        if (special == DOUBLE && (board[b - 1] == (them | PAWN) || board[b + 1] == (them | PAWN))) {
            // En passant is part of the position only when the capture is legal.
            ep = (a + b) >> 1;
            if ((board[b - 1] == (them | PAWN) && ep_legal(b - 1)) || (board[b + 1] == (them | PAWN) && ep_legal(b + 1))) key ^= tables.extra_keys[16 + ep];
            else ep = 0;
        }
        this->key = key ^ tables.extra_keys[castling];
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
        int them = this->us;
        int us = them ^ 24;
        this->us = us;
        const Past& last_move = past[--plies];
        key = last_move.key;
        score = last_move.score;
        pawn_key = last_move.pawn_key;
        Move m = last_move.move;
        ep = last_move.ep;
        castling = last_move.castling;
        quiet = last_move.quiet;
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
            int from = b > a ? b - 1 : b + 1;                // where the rook is
            int to = b > a ? b + 1 : b - 2;                  // where it was
            i = place[from];
            men[i] = to;
            place[to] = i;
            board[to] = board[from];
            board[from] = 0;
        }
    }

    // Lets the other side move twice
    void push_null() {
        remember() = {key, pawn_key, score, 0, quiet, castling, ep};
        key ^= tables.extra_keys[511];
        if (ep) key ^= tables.extra_keys[16 + ep];
        ep = 0;
        quiet = 0;                                           // no repetition reaches back over this move
        us ^= 24;
    }

    void pop_null() {
        const Past& last = past[--plies];
        key = last.key;
        ep = last.ep;
        quiet = last.quiet;
        us ^= 24;
    }

    // Has the position been on the board at least so many times before?
    bool repeated(int times) const {
        for (int i = plies - 4, end = std::max(plies - quiet, 0); i >= end; i -= 2) {
            if (past[i].key == key && --times == 0) return true;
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
            for (int colour : {WHITE, BLACK}) {
                if (count[colour] > 1) {
                    int kind = board[men[2 * colour + 1]] & 7;
                    return kind == KNIGHT || kind == BISHOP;
                }
            }
            return true;
        }
        int shades = 0;
        for (int colour : {WHITE, BLACK}) {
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
inline int64_t perft(Position& pos, int depth) {
    if (depth <= 0) return 1;
    MoveList moves;
    pos.moves(moves, false);
    if (depth == 1) return moves.size();
    int64_t total = 0;
    for (int64_t m : moves) {
        pos.push(static_cast<Move>(m));
        total += perft(pos, depth - 1);
        pos.pop();
    }
    return total;
}


// ---------------------------------------------------------------------------------------------------------------- notation

// The square with this name, or 0
inline int parse_square(std::string_view text) {
    if (text.size() != 2) return 0;
    size_t file = std::string_view("abcdefgh").find(text[0]);
    size_t rank = std::string_view("12345678").find(text[1]);
    return file > 7 || rank > 7 ? 0 : static_cast<int>(64 + 16 * rank + file);
}

inline int parse_number(std::string_view text, std::string_view name) {
    int number = 0;
    bool good = !text.empty() && text.size() <= 6;
    for (size_t i = 0; good && i < text.size(); i++) {
        good = text[i] >= '0' && text[i] <= '9';
        number = number * 10 + (text[i] - '0');
    }
    if (!good) throw std::invalid_argument("the " + std::string(name) + " is not a number: " + std::string(text));
    return number;
}

// The words of a text, without the spaces around them
inline std::vector<std::string_view> split(std::string_view text) {
    constexpr std::string_view SPACE = " \t\n\r\v\f";
    std::vector<std::string_view> words;
    for (size_t a = text.find_first_not_of(SPACE); a != text.npos;) {
        size_t b = std::min(text.find_first_of(SPACE, a), text.size());
        words.push_back(text.substr(a, b - a));
        a = text.find_first_not_of(SPACE, b);
    }
    return words;
}

// Reads a position in Forsyth-Edwards notation; the two numbers at the end may be missing. std::invalid_argument if it cannot be.
inline Position parse_fen(std::string_view fen) {
    auto fail = [](const std::string& why) { throw std::invalid_argument(why); };
    std::vector<std::string_view> parts = split(fen);
    if (parts.size() != 4 && parts.size() != 6) fail("a FEN has 4 or 6 fields, this one has " + std::to_string(parts.size()));
    std::vector<std::string_view> rows;
    for (std::string_view rest = parts[0];;) {
        size_t slash = rest.find('/');
        rows.push_back(rest.substr(0, slash));
        if (slash == rest.npos) break;
        rest.remove_prefix(slash + 1);
    }
    if (rows.size() != 8) fail("the board has " + std::to_string(rows.size()) + " rows instead of 8");
    Position pos;
    int kings[32] = {};
    int pawns[32] = {};
    for (int i = 0; i < 8; i++) {
        std::string row = std::to_string(8 - i);
        int square = 64 + 16 * (7 - i);
        int file = 0;
        for (char c : rows[i]) {
            if (c >= '1' && c <= '8') {
                file += c - '0';
                continue;
            }
            char upper = c >= 'a' && c <= 'z' ? static_cast<char>(c - 32) : c;
            size_t found = LETTERS.find(upper);
            if (found == LETTERS.npos || found < 1 || c == '.') fail(std::string("unknown piece ") + c);
            int kind = static_cast<int>(found);
            if (file > 7) fail("row " + row + " has more than 8 squares");
            int colour = c == LETTERS[kind] ? WHITE : BLACK;
            if (kind == KING) kings[colour]++;
            if (kind == PAWN) {
                pawns[colour]++;
                if (i == 0 || i == 7) fail("a pawn cannot stand on row " + row);
            }
            if (pos.count[colour] == 16) fail("a side has more than 16 pieces");
            pos.put(square + file, colour | kind);
            file++;
        }
        if (file != 8) fail("row " + row + " has " + std::to_string(file) + " squares instead of 8");
    }
    for (int colour : {WHITE, BLACK}) {
        std::string name = colour == WHITE ? "White" : "Black";
        if (kings[colour] != 1) fail(name + " has " + std::to_string(kings[colour]) + " kings");
        if (pawns[colour] > 8) fail(name + " has " + std::to_string(pawns[colour]) + " pawns");
    }

    if (parts[1] != "w" && parts[1] != "b") fail("the side to move is w or b, not " + std::string(parts[1]));
    if (parts[1] == "b") {
        pos.us = BLACK;
        pos.key ^= tables.extra_keys[511];
    }
    if (pos.attacked(pos.men[2 * (pos.us ^ 24)], pos.us)) fail("the side that has just moved is in check");

    if (parts[2] != "-") {
        for (char c : parts[2]) {
            size_t i = std::string_view("KQkq").find(c);
            if (i > 3 || pos.castling >> i & 1) fail("wrong castling rights " + std::string(parts[2]));
            pos.castling |= 1 << i;
            int row = i < 2 ? 64 : 176;
            int colour = i < 2 ? WHITE : BLACK;
            if (pos.board[row + 4] != (colour | KING) || pos.board[row + (i & 1 ? 0 : 7)] != (colour | ROOK)) {
                fail(std::string(1, c) + " is not possible, king or rook have moved");
            }
        }
    }
    pos.key ^= tables.extra_keys[pos.castling];

    if (parts[3] != "-") {
        int square = parse_square(parts[3]);
        int up = pos.us == WHITE ? 16 : -16;
        if (square == 0 || (square & 240) != (pos.us == WHITE ? 144 : 96)) fail("wrong square " + std::string(parts[3]) + " for en passant");
        if (pos.board[square] != 0 || pos.board[square + up] != 0 || pos.board[square - up] != ((pos.us ^ 24) | PAWN)) {
            fail("no pawn has just passed " + std::string(parts[3]));
        }
        pos.ep = square;
        bool legal = false;
        for (int a : {square - up - 1, square - up + 1}) legal = legal || (pos.board[a] == (pos.us | PAWN) && pos.ep_legal(a));
        if (legal) pos.key ^= tables.extra_keys[16 + square];
        else pos.ep = 0;
    }
    if (parts.size() == 6) {
        pos.quiet = parse_number(parts[4], "half-move clock");
        pos.number = std::max(1, parse_number(parts[5], "number of the move"));
    }
    return pos;
}

inline std::string move_uci(Move m) {
    std::string text = square_name(m & 255) + square_name(m >> 8 & 255);
    if (int kind = m >> 21 & 7) text += static_cast<char>(LETTERS[kind] + 32);
    return text;
}


// -------------------------------------------------------------------------------------------------------------- evaluation

// Pawn structure and the shelter of the kings. It rarely changes, so the result is kept in memory.pawns.
inline void weigh_pawns(const Position& pos, Memory::Pawns& entry) {
    const uint8_t* board = pos.board;
    // For each colour and file (1 to 8) the pawn that is furthest back and the one that is furthest ahead, seen from its side
    int32_t rear[40];
    int32_t front[40] = {};
    std::fill(std::begin(rear), std::end(rear), 9);
    int files = 0;
    for (int colour : {WHITE, BLACK}) {
        int turn = colour == WHITE ? 0 : 0xF0;
        for (int i = 2 * colour + 1; i < 2 * colour + pos.count[colour]; i++) {
            int s = pos.men[i];
            if ((board[s] & 7) == PAWN) {
                int rank = ((s ^ turn) >> 4) - 4;
                int file = colour + (s & 15) + 1;
                rear[file] = std::min(rear[file], rank);
                front[file] = std::max(front[file], rank);
                files |= 1 << (file - 1);                    // bits 8 to 15 White, 16 to 23 Black
            }
        }
    }
    int32_t total = 0;
    uint64_t passed = 0;
    for (int colour : {WHITE, BLACK}) {
        int turn = colour == WHITE ? 0 : 0xF0;
        int up = colour == WHITE ? 16 : -16;
        int pawn = colour | PAWN;
        int enemy = colour ^ 24;
        int32_t score = 0;
        for (int i = 2 * colour + 1; i < 2 * colour + pos.count[colour]; i++) {
            int s = pos.men[i];
            if (board[s] != pawn) continue;
            int rank = ((s ^ turn) >> 4) - 4;
            int file = (s & 15) + 1;
            int ours = colour + file;
            int theirs = enemy + file;
            if (board[s - 1] == pawn || board[s + 1] == pawn || board[s - up - 1] == pawn || board[s - up + 1] == pawn) score += CONNECTED[rank];
            else if (rear[ours - 1] == 9 && rear[ours + 1] == 9) score += ISOLATED;
            else if (rear[ours - 1] > rank && rear[ours + 1] > rank) score += BACKWARD;
            if (front[ours] > rank) score += DOUBLED;
            else if (rear[theirs - 1] >= 7 - rank && rear[theirs] >= 7 - rank && rear[theirs + 1] >= 7 - rank) {
                score += PASSED[rank];
                if (passed < uint64_t{1} << 48) passed = passed << 8 | static_cast<uint64_t>(s);
            }
        }
        int king = pos.men[2 * colour];
        int middle = std::min(std::max((king & 15) + 1, 2), 7);
        for (int file = middle - 1; file < middle + 2; file++) {
            score += SHELTER[rear[colour + file] % 9] + STORM[front[enemy + file] ? 7 - front[enemy + file] : 0];
        }
        total += colour == WHITE ? score : -score;
    }
    entry = {pos.pawn_key, passed, total, files};
}

// The pieces of one colour: what they attack, how far they can go, and what they do to the other king
template <int colour>
int32_t weigh_pieces(const Position& pos, int files) {
    const uint8_t* board = pos.board;
    const int16_t* zone = tables.zone;
    constexpr int enemy = colour ^ 24;
    constexpr int up = colour == WHITE ? 16 : -16;
    constexpr int guard = enemy | PAWN;
    int offset = 128 - pos.men[2 * enemy];
    int32_t side = 0;
    int danger = 0;
    int attackers = 0;
    int bishops = 0;
    for (int i = 2 * colour + 1, end = 2 * colour + pos.count[colour]; i < end; i++) {
        int s = pos.men[i];
        int kind = board[s] & 7;
        if (kind == PAWN) continue;
        int seen = 0;
        auto slide = [&](int d) INLINE {
            int t = s + d;
            while (board[t] == 0) {
                seen += zone[t + offset];
                t += d;
            }
            if (board[t] & enemy) {
                seen += zone[t + offset];
                side += tables.attacks[kind << 3 | (board[t] & 7)];
            }
        };
        if (kind == KNIGHT) {
            each_way<KNIGHT>([&](int d) INLINE {
                int t = s + d;
                if ((board[t] & (colour | OFF)) == 0) {
                    if (board[t]) side += tables.attacks[KNIGHT << 3 | (board[t] & 7)];
                    if (board[t + up - 1] != guard && board[t + up + 1] != guard) seen += zone[t + offset];
                }
            });
        } else if (kind == BISHOP) {
            each_way<BISHOP>(slide);
            bishops++;
        } else if (kind == ROOK) {
            each_way<ROOK>(slide);
            if (!(files >> (colour + (s & 15)) & 1)) side += files >> (enemy + (s & 15)) & 1 ? ROOK_HALF_OPEN_FILE : ROOK_OPEN_FILE;
        } else each_way<QUEEN>(slide);
        if (board[s + up - 1] == guard || board[s + up + 1] == guard) side += THREATENED;
        if (kind < ROOK && (board[s - up - 1] == (colour | PAWN) || board[s - up + 1] == (colour | PAWN))) side += GUARDED;
        side += tables.mobility[kind << 5 | (seen & 31)];
        if (seen > 255) {
            attackers++;
            danger += (seen >> 8) * ATTACK[kind];
        }
    }
    if (bishops > 1) side += BISHOP_PAIR;
    if (attackers > 1) side += std::min(danger * danger / 40, 400) << 16;
    return side;
}

// How good is the position for the side to move, in hundredths of a pawn, without looking ahead? When the material alone
// puts the score far below alpha or above beta, the details do not matter and are left out.
inline int evaluate(const Position& pos, Memory& memory, int alpha = -MATE, int beta = MATE) {
    Memory::Score& slot = memory.scores[pos.key & 16383];
    if (slot.key == pos.key) return static_cast<int>(slot.score);
    const uint8_t* board = pos.board;
    const uint8_t* men = pos.men;
    Memory::Pawns& entry = memory.pawns[pos.pawn_key & 4095];
    if (entry.key != pos.pawn_key) weigh_pawns(pos, entry);
    int files = entry.files;
    int64_t packed = pos.score + HALF;
    int phase = static_cast<int>(std::min<int64_t>(packed >> 40, 24));             // 24 with all pieces on the board, 0 with none
    int32_t score = entry.score + static_cast<int32_t>((packed & (2 * HALF - 1)) - HALF);
    int rough = floor_div(middlegame(score) * phase + endgame(score) * (24 - phase), 24);
    if (pos.us == BLACK) rough = -rough;
    if (rough > beta + 300 || rough < alpha - 300) return rough;

    score += weigh_pieces<WHITE>(pos, files) - weigh_pieces<BLACK>(pos, files);

    for (uint64_t passed = entry.passed; passed; passed >>= 8) {
        int s = passed & 255;
        int colour = board[s] & 24;
        int up = colour == WHITE ? 16 : -16;
        int rank = colour == WHITE ? (s >> 4) - 4 : 11 - (s >> 4);
        int closer = distance(men[2 * (colour ^ 24)], s + up) - distance(men[2 * colour], s + up);
        int32_t bonus = closer * KING_NEAR_PASSED[rank] * 2;
        if (board[s + up] == 0) bonus += PASSED_FREE[rank];
        score += colour == WHITE ? bonus : -bonus;
    }

    if (pos.us == BLACK) score = -score;
    score += TEMPO;
    int middle = middlegame(score);
    int end = endgame(score);
    int strong = end > 0 ? pos.us : pos.us ^ 24;
    if (!(files >> strong & 255)) {
        if (pos.count[strong ^ 24] == 1) {                   // drive a lone king to the edge, with the help of our own
            int loser = men[2 * (strong ^ 24)];
            int help = 12 * std::max(std::abs((loser >> 4) * 2 - 15), std::abs((loser & 15) * 2 - 7)) - 8 * distance(loser, men[2 * strong]);
            end += end > 0 ? help : -help;
        } else if (std::abs(end) < 400) {                    // without pawns, less than a rook rarely wins
            end /= 4;
            middle /= 4;
        }
    }
    slot = {pos.key, floor_div(middle * phase + end * (24 - phase), 24)};
    return static_cast<int>(slot.score);
}

// ------------------------------------------------------------------------------------------------------------------ search

inline constexpr Move MOVE = 0x7FFFFFF;                      // the bits of a move
inline constexpr int UPPER = 1, LOWER = 2, EXACT = 3;        // the score in the table is at most, at least or exactly this
inline constexpr int UNKNOWN = 1 << 20;

// The order in which moves are tried
inline constexpr int FIRST = 1 << 28;
inline constexpr int CAPTURE = 1 << 26;
inline constexpr int KILLER = 1 << 25;
inline constexpr int QUIET = 1 << 24;
inline constexpr int LOSING = 1 << 20;

inline double perf_counter() { return std::chrono::duration<double>(std::chrono::steady_clock::now().time_since_epoch()).count(); }

struct SearchResult {
    std::optional<Move> move;                                // empty when there is no legal move
    int score = 0;                                           // hundredths of a pawn, for the side to move
    int mate = 0;                                            // moves until mate, negative when the side to move is mated
    int depth = 0;                                           // completed depth
    int64_t nodes = 0;
    int64_t ms = 0;
    std::vector<Move> pv;                                    // the expected moves, the first one is `move`
};

// Principal variation search with a table of known positions, iterated with growing depth
struct Search {
    using Line = List<Move, MAX_PLY + 2>;

    Position& pos;
    Memory& memory;
    double deadline;                                         // of perf_counter(), 0 when there is none
    bool stopped = false;
    int64_t nodes = 0;
    Move move = 0;                                           // best move at the root so far, and its score
    int score = 0;
    Move killers[2 * MAX_PLY + 4] = {};                      // two quiet moves for each ply that refuted the move before
    int32_t statics[MAX_PLY + 4] = {};                       // evaluation of the positions on the way
    Line lines[MAX_PLY + 2];                                 // expected moves from each ply on
    MoveList lists[MAX_PLY + 2];
    List<Move, MAX_MOVES> tried[MAX_PLY + 2];

    Search(Position& pos, Memory& memory, double deadline) : pos(pos), memory(memory), deadline(deadline) {}

    void tick() {
        nodes++;
        if ((nodes & 127) == 0 && deadline > 0 && perf_counter() >= deadline) stopped = true;
    }

    // The table is much larger than the caches. The position that will be looked up next is known some steps before, so the memory
    // is asked for it in time: with the key after a move that is not played yet, or with the present keys.
    void fetch_after(Move m) const {
        int a = m & 255, b = m >> 8 & 255, piece = pos.board[a], into = m >> 21 & 7 ? pos.us | (m >> 21 & 7) : piece;
        uint64_t key = pos.key ^ tables.extra_keys[511] ^ tables.keys[piece << 8 | a] ^ tables.keys[into << 8 | b] ^ tables.keys[(m >> 16 & 31) << 8 | b];
        if (pos.ep) key ^= tables.extra_keys[16 + pos.ep];   // en passant and lost castling rights are left out: only a guess
        __builtin_prefetch(&memory.table[key & memory.mask]);
    }
    void fetch() const {
        __builtin_prefetch(&memory.table[pos.key & memory.mask]);
        __builtin_prefetch(&memory.scores[pos.key & 16383]);
        __builtin_prefetch(&memory.pawns[pos.pawn_key & 4095]);
    }

    // Adds to each move, in the bits from 28 up, how promising it is. The loops that try the moves find out which captures
    // lose material, only when it is their turn.
    void order(MoveList& moves, Move known, int ply) const {
        const uint8_t* board = pos.board;
        const int32_t* values = tables.values;
        const int32_t* history = memory.history;
        Move first = killers[2 * ply];
        Move second = killers[2 * ply + 1];
        for (int i = 0; i < moves.n; i++) {
            Move m = static_cast<Move>(moves[i]);
            int rank;
            if (m == known) rank = FIRST;
            else if (m >> 16 & 255) rank = CAPTURE + values[m >> 16 & 7] * 8 - (board[m & 255] & 7) + values[m >> 21 & 7] * 8;     // the most valuable victim first
            else if (m == first) rank = KILLER + 1;
            else if (m == second) rank = KILLER;
            else rank = QUIET + history[board[m & 255] << 8 | (m >> 8 & 255)];
            moves[i] = int64_t{rank} << 28 | m;
        }
    }

    // Follows captures until the position is quiet, so that no score is taken in the middle of an exchange
    int quiesce(int alpha, int beta, int ply, bool checked) {
        tick();
        if (stopped) return 0;
        lines[ply].clear();
        if (ply >= MAX_PLY) return evaluate(pos, memory);
        const Memory::Known& entry = memory.table[pos.key & memory.mask];
        Move known = 0;
        if (entry.key == pos.key) {
            int score = settled(entry.data, alpha, beta, ply);
            if (score != UNKNOWN) return score;
            known = entry.data & MOVE;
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
        MoveList& moves = lists[ply];
        pos.moves(moves, !checked);
        order(moves, known, ply);
        const int32_t* values = tables.values;
        while (!moves.empty()) {
            Move m = take_best(moves) & MOVE;
            if (!checked) {
                if (margin + values[m >> 16 & 7] + values[m >> 21 & 7] <= alpha) continue;
                fetch_after(m);
                if (!pos.pays(m)) continue;
            }
            pos.push(m);
            fetch();
            int score = -quiesce(-beta, -alpha, ply + 1, pos.in_check_after(m));
            pos.pop();
            if (stopped) return 0;
            if (score > best) {
                best = score;
                if (score > alpha) {
                    alpha = score;
                    bound = EXACT;
                    known = m;
                    if (score >= beta) {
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
        Line& line = lines[ply];
        line.clear();
        if (ply >= MAX_PLY) return evaluate(pos, memory);
        alpha = std::max(alpha, ply - MATE);                 // a shorter mate is known already
        beta = std::min(beta, MATE - ply - 1);
        if (alpha >= beta) return alpha;
        bool wide = beta - alpha > 1;

        Move known = ply == 0 ? move : 0;
        const Memory::Known& entry = memory.table[pos.key & memory.mask];
        if (entry.key == pos.key) {
            int64_t data = entry.data;
            if (ply > 0) known = data & MOVE;
            if (!wide && (data >> 43 & 127) >= depth) {
                int score = settled(data, alpha, beta, ply);
                if (score != UNKNOWN) return score;
            }
        }

        int fixed = checked ? -MATE : evaluate(pos, memory);
        statics[ply + 2] = fixed;
        int better = fixed > statics[ply] && !checked ? 1 : 0;                     // than at our last move: the plan works
        if (!wide && !checked && std::abs(beta) < MATED) {
            if (depth <= 7 && fixed - 75 * depth + 50 * better >= beta) return fixed;                  // so good that a quiet move will do
            if (null && depth >= 3 && fixed >= beta && pos.has_pieces()) {
                // If we are still better after passing, a real move will be better as well.
                pos.push_null();
                int score = -negamax(depth - 4 - depth / 5 - std::min((fixed - beta) / 200, 2), -beta, 1 - beta, ply + 1, false, false);
                pos.pop_null();
                if (stopped) return 0;
                if (score >= beta) return std::min(score, MATED);
            }
        }
        if (known == 0 && depth >= 4) depth--;               // nothing known: a cheaper look first

        MoveList& moves = lists[ply];
        moves.clear();
        bool more = true;                                    // are there moves that are not in the list yet?
        if (known) moves.append(int64_t{FIRST} << 28 | known);                     // it is often good enough, then the others are not needed
        auto& tried = this->tried[ply];
        tried.clear();
        int best = -MATE;
        Move choice = 0;
        int bound = UPPER;
        int count = 0;
        while (true) {
            if (moves.empty()) {
                if (!more) break;
                more = false;
                pos.moves(moves, false);
                if (moves.empty()) return checked ? ply - MATE : 0;
                if (known) moves.remove(known);
                order(moves, 0, ply);
                continue;
            }
            int64_t top = take_best(moves);
            Move m = top & MOVE;
            int rank = static_cast<int>(top >> 28);
            if (CAPTURE <= rank && rank < FIRST) {
                fetch_after(m);
                if (!pos.pays(m)) {
                    moves.append(top - (int64_t{CAPTURE - LOSING} << 28));         // the last ones to try
                    continue;
                }
            }
            count++;
            bool quiet = (m >> 16 & 255) == 0;
            if (best > -MATED && !checked && !wide) {
                if (quiet) {
                    if (depth <= 6 && count > (4 + 2 * depth * depth) * (1 + better)) continue;
                    if (depth <= 6 && fixed + 90 + 80 * depth <= alpha) continue;
                } else if (depth <= 4 && rank < KILLER) continue;                  // loses material
            }
            pos.push(m);
            fetch();
            bool gives = pos.in_check_after(m);
            int score;
            if (count == 1) score = -negamax(depth - 1, -beta, -alpha, ply + 1, gives, true);
            else {
                int less = 0;
                if (depth >= 3 && count > 3 && rank < CAPTURE && !checked) {
                    less = reductions.by[std::min(depth, 63) << 6 | std::min(count, 63)];
                    if (wide || gives) less--;
                    if (!better) less++;
                    if (rank >= KILLER) less--;
                    else if (quiet) less -= floor_div(rank - QUIET, 6000);
                    less = std::min(std::max(less, 0), depth - 2);
                }
                score = -negamax(depth - 1 - less, -alpha - 1, -alpha, ply + 1, gives, true);
                if (score > alpha && less > 0) score = -negamax(depth - 1, -alpha - 1, -alpha, ply + 1, gives, true);
                if (score > alpha && score < beta) score = -negamax(depth - 1, -beta, -alpha, ply + 1, gives, true);
            }
            pos.pop();
            if (stopped) return 0;
            if (score > best) {
                best = score;
                if (score > alpha) {
                    alpha = score;
                    choice = m;
                    bound = EXACT;
                    const Line& rest = lines[ply + 1];
                    line.items[0] = m;
                    std::copy(rest.begin(), rest.end(), line.items + 1);
                    line.n = rest.n + 1;
                    if (ply == 0) {
                        move = m;
                        this->score = score;
                    }
                    if (score >= beta) {
                        bound = LOWER;
                        if (quiet) reward(m, tried, depth, ply);
                        break;
                    }
                }
            }
            if (quiet) tried.append(m);
        }

        store(best, bound, depth, choice ? choice : known, ply);
        return best;
    }

    // The score in an entry of the table when it answers the question of the search, else UNKNOWN
    static int settled(int64_t data, int alpha, int beta, int ply) {
        int score = static_cast<int>(data >> 27 & 65535) - 32768;
        if (score > MATED) score -= ply;                     // the table counts the moves to mate from the position, the search from the root
        else if (score < -MATED) score += ply;
        int bound = data >> 50 & 3;
        return bound == EXACT || (bound == LOWER && score >= beta) || (bound == UPPER && score <= alpha) ? score : UNKNOWN;
    }

    // Remembers what was found out: age << 52 | bound << 50 | depth << 43 | score << 27 | best move
    void store(int score, int bound, int depth, Move m, int ply) {
        uint64_t key = pos.key;
        Memory::Known& entry = memory.table[key & memory.mask];
        int64_t old = entry.data;
        if (entry.key == key || old >> 52 != memory.age || depth + 3 >= (old >> 43 & 127)) {
            if (score > MATED) score += ply;
            else if (score < -MATED) score -= ply;
            entry.key = key;
            entry.data = memory.age << 52 | int64_t{bound} << 50 | int64_t{depth} << 43 | int64_t{score + 32768} << 27 | m;
        }
    }

    // A quiet move refuted the last one: try it earlier next time, and those that came before it later.
    void reward(Move m, const List<Move, MAX_MOVES>& tried, int depth, int ply) {
        if (killers[2 * ply] != m) {
            killers[2 * ply + 1] = killers[2 * ply];
            killers[2 * ply] = m;
        }
        const uint8_t* board = pos.board;
        int32_t* history = memory.history;
        int bonus = std::min(depth * depth * 16, 1600);
        int32_t& good = history[board[m & 255] << 8 | (m >> 8 & 255)];
        good += bonus - (good * bonus >> 14);
        for (Move t : tried) {
            int32_t& bad = history[board[t & 255] << 8 | (t >> 8 & 255)];
            bad -= bonus + (bad * bonus >> 14);
        }
    }

    // Looks deeper and deeper until the time is over. Returns the depth that was completed.
    int run(int max_depth) {
        bool checked = pos.in_check();
        int done = 0;
        Line pv;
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
            if (std::abs(found) > MATED && depth > MATE - std::abs(found)) break;  // the shortest mate is found
        }
        if (pv.empty() || pv[0] != move) {
            pv.clear();
            pv.append(move);
        }
        lines[0] = pv;
        return done;
    }
};

// Finds a good move in at most max_ms milliseconds; 0 means without a clock, only limited by max_depth, and then the result
// depends on nothing else.
inline SearchResult search(Position& pos, int max_ms, int max_depth = 64) {
    double start = perf_counter();
    SearchResult result;
    MoveList legal = pos.legal_moves();
    if (legal.empty()) {
        if (pos.in_check()) result.score = -MATE;
        return result;
    }
    if (!pos.memory || max_ms <= 0) {                        // without a clock, start from nothing to get equal results
        pos.memory.reset();
        pos.memory = std::make_unique<Memory>(max_ms >= 1000 || (max_ms <= 0 && max_depth > 7) ? 20 : 17);
    }
    Memory& memory = *pos.memory;
    memory.age = (memory.age + 1) % 64;
    for (int32_t& h : memory.history) h >>= 3;
    auto s = std::make_unique<Search>(pos, memory, max_ms > 0 ? start + max_ms / 1000.0 : 0.0);
    s->move = static_cast<Move>(legal[0]);
    s->lines[0].append(s->move);
    max_depth = std::min(std::max(max_depth, 1), MAX_PLY - 10);
    if (legal.size() == 1 && max_ms > 0) max_depth = std::min(max_depth, 6);       // nothing to think about
    result.depth = s->run(max_depth);
    result.move = s->move;
    result.score = s->score;
    if (s->score > MATED) result.mate = (MATE - s->score + 1) / 2;
    else if (s->score < -MATED) result.mate = -((MATE + s->score) / 2);
    result.nodes = s->nodes;
    result.pv.assign(s->lines[0].begin(), s->lines[0].end());
    result.ms = static_cast<int64_t>((perf_counter() - start) * 1000);
    return result;
}

#undef INLINE
}  // namespace chess

// -------------------------------------------------------------------------------------------------------------- benchmark
// Searches without a clock, to a fixed depth: the result depends on nothing else, so every language must visit exactly the same
// positions. Then perft, which counts all sequences of moves: the rules, push and pop.
using namespace chess;

constexpr std::string_view FENS[] = {
    START, "r3k2r/p1ppqpb1/bn2pnp1/3PN3/1p2P3/2N2Q1p/PPPBBPPP/R3K2R w KQkq - 0 1", "8/2p5/3p4/KP5r/1R3p1k/8/4P1P1/8 w - - 0 1",
    "r1bq1rk1/pp2ppbp/2np1np1/8/3NP3/2N1BP2/PPPQ2PP/R3KB1R w KQ - 3 9", "2rq1rk1/pp1bppbp/3p1np1/8/3NP3/1BN1BP2/PPPQ2PP/2KR3R b - - 8 12",
    "8/8/1p1k2p1/p1p2p1p/P1P2P1P/1P1K2P1/8/8 w - - 0 1", "r2q1rk1/1b2bppp/p1n1pn2/1p6/3P4/1BN2N2/PP2QPPP/R1BR2K1 w - - 0 13"};
constexpr int DEPTH = 11;
constexpr std::pair<std::string_view, int> PERFT[] = {{START, 5}, {FENS[1], 4}};

int main() {
    int64_t total = 0;
    for (std::string_view fen : FENS) {
        Position pos = parse_fen(fen);
        SearchResult r = search(pos, 0, DEPTH);
        total += r.nodes;
        std::printf("%s %d %d %lld\n", move_uci(*r.move).c_str(), r.score, r.depth, static_cast<long long>(r.nodes));
    }
    std::printf("%lld positions searched\n", static_cast<long long>(total));
    for (auto [fen, depth] : PERFT) {
        Position pos = parse_fen(fen);
        std::printf("perft %d %lld\n", depth, static_cast<long long>(perft(pos, depth)));
    }
}
