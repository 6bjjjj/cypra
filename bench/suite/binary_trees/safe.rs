// Binary trees (the benchmarks game program): builds and walks millions of small trees, while one big tree stays alive.

struct Node {
    left: Option<Box<Node>>,
    right: Option<Box<Node>>,
}

fn make_tree(depth: u32) -> Box<Node> {
    if depth == 0 {
        Box::new(Node { left: None, right: None })
    } else {
        Box::new(Node { left: Some(make_tree(depth - 1)), right: Some(make_tree(depth - 1)) })
    }
}

fn check_tree(node: &Node) -> u64 {
    match (&node.left, &node.right) {
        (Some(left), Some(right)) => 1 + check_tree(left) + check_tree(right),
        _ => 1,
    }
}

fn main() {
    let min_depth = 4;
    let max_depth = 18;
    let stretch_depth = max_depth + 1;
    println!("stretch tree of depth {}\t check: {}", stretch_depth, check_tree(&make_tree(stretch_depth)));

    let long_lived_tree = make_tree(max_depth);
    for depth in (min_depth..=max_depth).step_by(2) {
        let iterations = 1u64 << (max_depth - depth + min_depth);
        let check: u64 = (0..iterations).map(|_| check_tree(&make_tree(depth))).sum();
        println!("{}\t trees of depth {}\t check: {}", iterations, depth, check);
    }
    println!("long lived tree of depth {}\t check: {}", max_depth, check_tree(&long_lived_tree));
}
