// Breadth-first search and Dijkstra's shortest paths on a random graph of 200,000 nodes stored as adjacency lists.
#include <algorithm>
#include <cstdint>
#include <functional>
#include <iostream>
#include <limits>
#include <queue>
#include <utility>
#include <vector>

// The minimal standard generator of Park and Miller: every version of this program draws the same numbers.
class Random {
public:
    explicit Random(std::uint64_t seed) : state_(seed) {}
    std::uint64_t next() {
        state_ = state_ * 48271 % 2147483647;
        return state_;
    }

private:
    std::uint64_t state_;
};

struct Edge {
    int to;
    int weight;
};
using Graph = std::vector<std::vector<Edge>>;

// n nodes and m random undirected edges with weights from 1 to 100.
Graph make_graph(int n, int m, Random& rng) {
    Graph adj(n);
    for (int i = 0; i < m; ++i) {
        const int u = static_cast<int>(rng.next() % n);
        const int v = static_cast<int>(rng.next() % n);
        const int w = 1 + static_cast<int>(rng.next() % 100);
        adj[u].push_back({v, w});
        adj[v].push_back({u, w});
    }
    return adj;
}

std::vector<int> bfs(const Graph& adj, int source) {
    std::vector<int> dist(adj.size(), -1);
    std::queue<int> queue;
    dist[source] = 0;
    queue.push(source);
    while (!queue.empty()) {
        const int u = queue.front();
        queue.pop();
        for (const Edge& e : adj[u]) {
            if (dist[e.to] < 0) {
                dist[e.to] = dist[u] + 1;
                queue.push(e.to);
            }
        }
    }
    return dist;
}

constexpr long long INF = std::numeric_limits<long long>::max();

std::vector<long long> dijkstra(const Graph& adj, int source) {
    std::vector<long long> dist(adj.size(), INF);
    using Item = std::pair<long long, int>;
    std::priority_queue<Item, std::vector<Item>, std::greater<Item>> heap;
    dist[source] = 0;
    heap.push({0, source});
    while (!heap.empty()) {
        const auto [d, u] = heap.top();
        heap.pop();
        if (d > dist[u]) continue;
        for (const Edge& e : adj[u]) {
            const long long nd = d + e.weight;
            if (nd < dist[e.to]) {
                dist[e.to] = nd;
                heap.push({nd, e.to});
            }
        }
    }
    return dist;
}

int main() {
    const int n = 200'000;
    const int m = 1'000'000;
    Random rng(2024);
    const Graph adj = make_graph(n, m, rng);
    for (int source = 0; source < n; source += 25'000) {
        const std::vector<int> dist = bfs(adj, source);
        long long reached = 0, total = 0;
        int farthest = 0;
        for (int d : dist) {
            if (d >= 0) {
                ++reached;
                total += d;
                farthest = std::max(farthest, d);
            }
        }
        std::cout << "bfs from " << source << ": reached " << reached << ", eccentricity " << farthest << ", total distance " << total << '\n';
    }
    for (int source : {0, 1, 2}) {
        const std::vector<long long> dist = dijkstra(adj, source);
        long long reached = 0, total = 0, farthest = 0;
        for (long long d : dist) {
            if (d < INF) {
                ++reached;
                total += d;
                farthest = std::max(farthest, d);
            }
        }
        std::cout << "dijkstra from " << source << ": reached " << reached << ", farthest " << farthest << ", total distance " << total << '\n';
    }
}
