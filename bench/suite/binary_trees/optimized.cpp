// Binary trees (the benchmarks game program), tuned: the same trees are built node by node and walked recursively, but a
// node is 8 bytes (two 32-bit indices into an arena instead of two pointers), a node is allocated by bumping an index, and a
// tree that dies is freed all at once by resetting the arena to where it was before the tree was built.
#include <cstdint>
#include <cstdio>
#include <memory>

namespace {

struct Node {
    uint32_t left, right;  // index 0 is "no child": slot 0 of the arena is never handed out
};

class Arena {
public:
    explicit Arena(size_t capacity) : nodes_(new Node[capacity]) {}
    uint32_t mark() const { return top_; }
    void release(uint32_t mark) { top_ = mark; }

    uint32_t make_tree(int depth) {
        Node* nodes = nodes_.get();
        const uint32_t i = top_;
        if (depth <= 1) {  // a leaf, or a node with two leaves: no recursion for the bottom two levels
            if (depth == 0) {
                nodes[i] = {0, 0};
                top_ = i + 1;
            } else {
                nodes[i] = {i + 1, i + 2};
                nodes[i + 1] = {0, 0};
                nodes[i + 2] = {0, 0};
                top_ = i + 3;
            }
            return i;
        }
        top_ = i + 1;
        const uint32_t left = make_tree(depth - 1);
        const uint32_t right = make_tree(depth - 1);
        nodes[i] = {left, right};
        return i;
    }

    uint32_t check_tree(uint32_t i) const {
        const Node* nodes = nodes_.get();
        const Node n = nodes[i];
        if (n.left == 0 || n.right == 0) return 1;
        return 1 + check_tree(n.left) + check_tree(n.right);
    }

private:
    std::unique_ptr<Node[]> nodes_;
    uint32_t top_ = 1;
};

}  // namespace

int main() {
    const int min_depth = 4;
    const int max_depth = 18;
    const int stretch_depth = max_depth + 1;
    Arena arena((size_t(2) << stretch_depth) + (size_t(2) << max_depth) + 16);

    uint32_t base = arena.mark();
    std::printf("stretch tree of depth %d\t check: %u\n", stretch_depth, arena.check_tree(arena.make_tree(stretch_depth)));
    arena.release(base);

    const uint32_t long_lived_tree = arena.make_tree(max_depth);
    base = arena.mark();
    for (int depth = min_depth; depth <= max_depth; depth += 2) {
        const int iterations = 1 << (max_depth - depth + min_depth);
        uint64_t check = 0;
        for (int i = 0; i < iterations; ++i) {
            check += arena.check_tree(arena.make_tree(depth));
            arena.release(base);
        }
        std::printf("%d\t trees of depth %d\t check: %llu\n", iterations, depth, (unsigned long long)check);
    }
    std::printf("long lived tree of depth %d\t check: %u\n", max_depth, arena.check_tree(long_lived_tree));
}
