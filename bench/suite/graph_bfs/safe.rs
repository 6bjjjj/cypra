// Breadth-first search and Dijkstra's shortest paths on a random graph of 200,000 nodes stored as adjacency lists.
use std::cmp::Reverse;
use std::collections::{BinaryHeap, VecDeque};

/// The minimal standard generator of Park and Miller: every version of this program draws the same numbers.
struct Random {
    state: u64,
}

impl Random {
    fn new(seed: u64) -> Self {
        Random { state: seed }
    }

    fn next(&mut self) -> u64 {
        self.state = self.state * 48271 % 2147483647;
        self.state
    }
}

#[derive(Clone, Copy)]
struct Edge {
    to: usize,
    weight: u64,
}

/// n nodes and m random undirected edges with weights from 1 to 100.
fn make_graph(n: usize, m: usize, rng: &mut Random) -> Vec<Vec<Edge>> {
    let mut adj = vec![Vec::new(); n];
    for _ in 0..m {
        let u = (rng.next() % n as u64) as usize;
        let v = (rng.next() % n as u64) as usize;
        let weight = 1 + rng.next() % 100;
        adj[u].push(Edge { to: v, weight });
        adj[v].push(Edge { to: u, weight });
    }
    adj
}

fn bfs(adj: &[Vec<Edge>], source: usize) -> Vec<Option<u32>> {
    let mut dist = vec![None; adj.len()];
    dist[source] = Some(0);
    let mut queue = VecDeque::from([source]);
    while let Some(u) = queue.pop_front() {
        let next = dist[u].map(|d| d + 1);
        for e in &adj[u] {
            if dist[e.to].is_none() {
                dist[e.to] = next;
                queue.push_back(e.to);
            }
        }
    }
    dist
}

fn dijkstra(adj: &[Vec<Edge>], source: usize) -> Vec<u64> {
    let mut dist = vec![u64::MAX; adj.len()];
    let mut heap = BinaryHeap::new();
    dist[source] = 0;
    heap.push(Reverse((0, source)));
    while let Some(Reverse((d, u))) = heap.pop() {
        if d > dist[u] {
            continue;
        }
        for e in &adj[u] {
            let nd = d + e.weight;
            if nd < dist[e.to] {
                dist[e.to] = nd;
                heap.push(Reverse((nd, e.to)));
            }
        }
    }
    dist
}

fn main() {
    let (n, m) = (200_000, 1_000_000);
    let mut rng = Random::new(2024);
    let adj = make_graph(n, m, &mut rng);
    for source in (0..n).step_by(25_000) {
        let dist = bfs(&adj, source);
        let reached: Vec<u64> = dist.iter().flatten().map(|&d| d as u64).collect();
        println!(
            "bfs from {}: reached {}, eccentricity {}, total distance {}",
            source,
            reached.len(),
            reached.iter().max().unwrap(),
            reached.iter().sum::<u64>()
        );
    }
    for source in [0, 1, 2] {
        let dist = dijkstra(&adj, source);
        let reached: Vec<u64> = dist.into_iter().filter(|&d| d < u64::MAX).collect();
        println!(
            "dijkstra from {}: reached {}, farthest {}, total distance {}",
            source,
            reached.len(),
            reached.iter().max().unwrap(),
            reached.iter().sum::<u64>()
        );
    }
}
