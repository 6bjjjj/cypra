// Breadth-first search and Dijkstra's shortest paths on a random graph of 200,000 nodes: the same algorithms, tuned.
//  - the adjacency lists are one array in compressed sparse row form (in the same order as the lists of the other versions),
//    built with a counting pass; an edge is 4 bytes: the neighbour in the low 24 bits, the weight in the high 8;
//  - BFS uses a flat array as its queue (every node enters it once), 32-bit distances and a branch-free visit of each edge;
//  - Dijkstra keeps the lazy deletion of the other versions, with a 4-ary heap of 64-bit keys (distance << 32 | node);
//  - buffers are allocated once; the generator reduces modulo 2^31 - 1 with a shift and an add instead of a division.
#include <algorithm>
#include <cstdint>
#include <cstdio>
#include <vector>

namespace {

using u32 = uint32_t;
using u64 = uint64_t;

// The minimal standard generator of Park and Miller: every version of this program draws the same numbers.
class Random {
public:
    explicit Random(u64 seed) : state_(seed) {}
    u64 next() {
        const u64 x = state_ * 48271;
        u64 r = (x & 0x7fffffff) + (x >> 31);
        r = r >= 0x7fffffff ? r - 0x7fffffff : r;
        state_ = r;
        return r;
    }

private:
    u64 state_;
};

constexpr u32 NODE_MASK = 0xffffff;

struct Graph {
    std::vector<u32> offsets;  // n + 1 entries
    std::vector<u32> edges;    // neighbour | weight << 24
    u32 size() const { return u32(offsets.size() - 1); }
};

// n nodes and m random undirected edges with weights from 1 to 100.
Graph make_graph(u32 n, u32 m, Random& rng) {
    std::vector<u32> packed_u(m), packed_v(m);
    std::vector<u32> degree(n, 0);
    for (u32 i = 0; i < m; ++i) {
        const u32 u = u32(rng.next() % n);
        const u32 v = u32(rng.next() % n);
        const u32 w = 1 + u32(rng.next() % 100);
        packed_u[i] = u | (w << 24);  // the edge as seen from v: neighbour u
        packed_v[i] = v | (w << 24);  // the edge as seen from u: neighbour v
        ++degree[u];
        ++degree[v];
    }
    Graph g;
    g.offsets.resize(n + 1);
    u32 sum = 0;
    for (u32 i = 0; i < n; ++i) {
        g.offsets[i] = sum;
        sum += degree[i];
    }
    g.offsets[n] = sum;
    g.edges.resize(sum);
    std::vector<u32> fill(g.offsets.begin(), g.offsets.end() - 1);
    for (u32 i = 0; i < m; ++i) {
        const u32 u = packed_u[i] & NODE_MASK, v = packed_v[i] & NODE_MASK;
        g.edges[fill[u]++] = packed_v[i];
        g.edges[fill[v]++] = packed_u[i];
    }
    return g;
}

struct Stats {
    u64 reached = 0, farthest = 0, total = 0;
};

Stats bfs(const Graph& g, u32 source, std::vector<int32_t>& dist, std::vector<u32>& queue) {
    std::fill(dist.begin(), dist.end(), -1);
    const u32* offsets = g.offsets.data();
    const u32* edges = g.edges.data();
    int32_t* d = dist.data();
    u32* q = queue.data();
    u32 head = 0, tail = 0;
    d[source] = 0;
    q[tail++] = source;
    while (head < tail) {
        const u32 u = q[head++];
        const int32_t next = d[u] + 1;
        for (u32 e = offsets[u], end = offsets[u + 1]; e < end; ++e) {
            const u32 v = edges[e] & NODE_MASK;
            const int32_t old = d[v];
            const bool fresh = old < 0;
            d[v] = fresh ? next : old;
            q[tail] = v;
            tail += fresh;
        }
    }
    Stats s;
    s.reached = tail;
    for (u32 i = 0; i < tail; ++i) s.total += u32(d[q[i]]);
    s.farthest = u32(d[q[tail - 1]]);  // the queue is in order of distance
    return s;
}

class Heap4 {
public:
    bool empty() const { return a_.empty(); }
    void clear() { a_.clear(); }
    void push(u64 x) {
        a_.push_back(x);
        size_t i = a_.size() - 1;
        while (i > 0) {
            const size_t p = (i - 1) >> 2;
            if (a_[p] <= x) break;
            a_[i] = a_[p];
            i = p;
        }
        a_[i] = x;
    }
    u64 pop() {
        const u64 top = a_[0];
        const u64 x = a_.back();
        a_.pop_back();
        const size_t n = a_.size();
        if (n == 0) return top;
        size_t i = 0;
        for (;;) {
            const size_t c = 4 * i + 1;
            if (c >= n) break;
            size_t best = c;
            const size_t last = std::min(c + 4, n);
            for (size_t j = c + 1; j < last; ++j) best = a_[j] < a_[best] ? j : best;
            if (a_[best] >= x) break;
            a_[i] = a_[best];
            i = best;
        }
        a_[i] = x;
        return top;
    }

private:
    std::vector<u64> a_;
};

constexpr u32 INF = 0xffffffff;

Stats dijkstra(const Graph& g, u32 source, std::vector<u32>& dist, Heap4& heap) {
    std::fill(dist.begin(), dist.end(), INF);
    const u32* offsets = g.offsets.data();
    const u32* edges = g.edges.data();
    u32* dd = dist.data();
    heap.clear();
    dd[source] = 0;
    heap.push(source);
    while (!heap.empty()) {
        const u64 top = heap.pop();
        const u32 d = u32(top >> 32), u = u32(top);
        if (d > dd[u]) continue;
        for (u32 e = offsets[u], end = offsets[u + 1]; e < end; ++e) {
            const u32 v = edges[e] & NODE_MASK;
            const u32 nd = d + (edges[e] >> 24);
            if (nd < dd[v]) {
                dd[v] = nd;
                heap.push((u64(nd) << 32) | v);
            }
        }
    }
    Stats s;
    for (u32 x : dist)
        if (x != INF) {
            ++s.reached;
            s.total += x;
            s.farthest = std::max<u64>(s.farthest, x);
        }
    return s;
}

}  // namespace

int main() {
    const u32 n = 200'000, m = 1'000'000;
    Random rng(2024);
    const Graph g = make_graph(n, m, rng);
    std::vector<int32_t> levels(n);
    std::vector<u32> queue(n + 1);
    for (u32 source = 0; source < n; source += 25'000) {
        const Stats s = bfs(g, source, levels, queue);
        std::printf("bfs from %u: reached %llu, eccentricity %llu, total distance %llu\n", source, (unsigned long long)s.reached,
                    (unsigned long long)s.farthest, (unsigned long long)s.total);
    }
    std::vector<u32> dist(n);
    Heap4 heap;
    for (u32 source : {0u, 1u, 2u}) {
        const Stats s = dijkstra(g, source, dist, heap);
        std::printf("dijkstra from %u: reached %llu, farthest %llu, total distance %llu\n", source, (unsigned long long)s.reached,
                    (unsigned long long)s.farthest, (unsigned long long)s.total);
    }
}
