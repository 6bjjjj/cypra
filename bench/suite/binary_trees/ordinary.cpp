// Binary trees (the benchmarks game program): builds and walks millions of small trees, while one big tree stays alive.
#include <iostream>
#include <memory>

struct Node {
    std::unique_ptr<Node> left;
    std::unique_ptr<Node> right;
};

std::unique_ptr<Node> make_tree(int depth) {
    auto node = std::make_unique<Node>();
    if (depth > 0) {
        node->left = make_tree(depth - 1);
        node->right = make_tree(depth - 1);
    }
    return node;
}

long long check_tree(const Node& node) {
    if (!node.left || !node.right) return 1;
    return 1 + check_tree(*node.left) + check_tree(*node.right);
}

int main() {
    const int min_depth = 4;
    const int max_depth = 18;
    const int stretch_depth = max_depth + 1;
    std::cout << "stretch tree of depth " << stretch_depth << "\t check: " << check_tree(*make_tree(stretch_depth)) << '\n';

    auto long_lived_tree = make_tree(max_depth);
    for (int depth = min_depth; depth <= max_depth; depth += 2) {
        const int iterations = 1 << (max_depth - depth + min_depth);
        long long check = 0;
        for (int i = 0; i < iterations; ++i) check += check_tree(*make_tree(depth));
        std::cout << iterations << "\t trees of depth " << depth << "\t check: " << check << '\n';
    }
    std::cout << "long lived tree of depth " << max_depth << "\t check: " << check_tree(*long_lived_tree) << '\n';
}
