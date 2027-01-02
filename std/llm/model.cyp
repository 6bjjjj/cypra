# The neural network of Gemma 3 and Gemma 4: from the numbers of the tokens to a score for every token that may come next.
#
#     from llm.gguf import open_gguf, find_model
#     from llm.model import Model, Sampler
#     m = Model(open_gguf(find_model("gemma3:270m")), context=4096)
#     scores = m.feed([2, 818, 5279, 529, 7001, 563])      # one score per token of the vocabulary, as log(p) + some constant
#     print(Sampler().pick(scores))                        # 9079, " Paris"
#
# Most programs want the module llm, which adds the tokenizer, text and chats.
#
# A layer adds two things to the vector of every token: what attention collects from the tokens before it, and what a small network makes
# of the vector itself. Attention asks with a query for the keys of the tokens seen so far and adds up their values. Keys and values are kept
# (Cache), so a new token costs one pass and not one pass per token. In most layers a token sees only the last 512 tokens; their caches
# hold a little more than twice that and never grow. The other layers see the whole context.
#
# What is special in Gemma 4: heads of two sizes; layers at the end that own no keys and values but read those of an earlier layer, so that
# they are needed only for tokens whose scores are wanted; and a table that gives every token a small vector for every layer.
#
# Texts only: models with a mixture of experts are refused, and the parts for pictures and sound are not used.

# How it is made fast: the products with the matrices take most of the time, see llm/kernels.cyp. What happens between two products is done
# token by token in one loop (_between), so that each vector is fetched into the cache of a core once. Attention is a product of matrices,
# too: keys and values are stored in panels that suit the same kernel (Cache). No step makes big lists, because fresh memory is slow.
#
# The collector waits until there is as much garbage as live data, which would be gigabytes here. It has little to do, though: a few thousand
# objects, most of the memory is in lists of numbers. So it is called now and then (0.03 to 0.4 ms).

import math, random, simd
import llm.kernels as K
from heapq import heappush, heapreplace
from llm.gguf import Gguf, decode

# Tokens of a prompt that go through the network together. 64 are slower, 256 are not faster.
BATCH = 128
_SCORES = 16 << 20           # so many scores of attention are kept at a time

# These functions write without checks, and the compiler does not see it: in a parallel loop every iteration has to keep to its own part of
# the result. The callers check the ranges.
extern "simd.h" def cyx_float_panels(kind: int, w: list[f32], at: int, size: int, lo: int, hi: int, rows: int, cols: int, x: list[f32], k: int, n: int, out: list[f32]) threadsafe changes out
extern "simd.h" def cyx_skip(x: list[f32]) -> int threadsafe  # bytes up to the next multiple of 64 in memory
extern def cy_gc_collect() threadsafe

# Numbers side by side in a panel
_LANES = 16
# So many tokens more than the window are kept, to be able to go back a little
_BACK = 64

# Keys and values of the tokens seen so far, of one layer. Row r holds the token first + r. Both are matrices in panels of 16 rows, as
# described in llm/kernels.cyp: the rows of the first one are the tokens, those of the second one are the numbers of a value, so
#   number c of key k of row r is     keys[key_at + ((r // 16 * heads + k) * dim + c) * 16 + r % 16]
#   number c of value k of row r is   values[at + ((k * groups + c // 16) * rows + r) * 16 + c % 16]
class Cache:
    heads: int
    dim: int
    window: int                 # so many tokens are seen, 0: all
    first: int = 0              # the token in row 0
    rows: int = 0               # room for so many, a multiple of 16
    groups: int = 0             # (dim + 15) // 16
    keys: list[f32] = []
    values: list[f32] = []
    key_at: int = 0
    at: int = 0
    # Makes room for the tokens begin <= t < end. With a window, forgets tokens that nobody can see any more.
    def reserve(self, begin: int, end: int, context: int):
        limit = max(2 * self.window, self.window + 2 * _BACK) + BATCH
        if self.window > 0 and end - self.first > limit:
            gone = (begin - self.window + 1 - _BACK - self.first) // _LANES * _LANES
            keep, w = (begin - self.first - gone + _LANES - 1) // _LANES * _LANES, self.heads * self.dim
            simd.copy(self.keys, self.keys, self.key_at + gone * w, self.key_at, keep * w)
            for g in range(self.heads * self.groups):
                p = self.at + g * self.rows * _LANES
                simd.copy(self.values, self.values, p + gone * _LANES, p, keep * _LANES)
            self.first += gone
        if end - self.first > self.rows: self._grow(end - self.first, context if self.window == 0 else min(context, limit))
    def _grow(self, need: int, most: int):
        rows, w = (max(need, min(most, max(2 * self.rows, 512))) + _LANES - 1) // _LANES * _LANES, self.heads * self.dim
        self.groups = (self.dim + _LANES - 1) // _LANES
        keys, values = [f32(0)] * (rows * w + 16), [f32(0)] * (rows * self.heads * self.groups * _LANES + 16)
        key_at, at = cyx_skip(keys) // 4, cyx_skip(values) // 4
        simd.copy(self.keys, keys, self.key_at, key_at, self.rows * w)
        for g in range(self.heads * self.groups): simd.copy(self.values, values, self.at + g * self.rows * _LANES, at + g * rows * _LANES, self.rows * _LANES)
        self.rows, self.keys, self.values, self.key_at, self.at = rows, keys, values, key_at, at
    # The keys and values of token r of the cache are the n * dim numbers of x from i on.
    def put_key(self, r: int, x: list[f32], i: int):
        for k in range(self.heads): _spread(x, i + k * self.dim, self.keys, self.key_at + (r // _LANES * self.heads + k) * self.dim * _LANES + r % _LANES, self.dim)
    def put_value(self, r: int, x: list[f32], i: int):
        for k in range(self.heads):
            for g in range(self.groups): simd.copy(x, self.values, i + k * self.dim + g * _LANES, self.at + ((k * self.groups + g) * self.rows + r) * _LANES, min(_LANES, self.dim - g * _LANES))
    # Can the cache go on after the first n tokens, as if the later ones had never come?
    def can_rewind(self, n: int) -> bool: return self.first == 0 or n - self.window + 1 >= self.first

class Layer:
    window: int                 # so many tokens are seen, 0: all
    heads: int
    kv_heads: int
    dim: int                    # numbers per head
    scale: f32
    own: bool                   # has keys and values of its own
    cache: Cache
    norm: list[f32]
    q: K.Matrix
    q_norm: list[f32]
    k: K.Matrix?
    k_norm: list[f32]
    v: K.Matrix?
    o: K.Matrix
    o_norm: list[f32]
    ffn_norm: list[f32]
    gate: K.Matrix
    up: K.Matrix
    down: K.Matrix
    down_norm: list[f32]
    ple_gate: K.Matrix?         # Gemma 4: the vector per token and layer
    ple_out: K.Matrix?
    ple_norm: list[f32]
    out_scale: f32

def _layer(w: _Weights, p: str, d: int, ple: int, heads: int, kv: int, dim: int, window: int, scale: f32, own: bool, cache: Cache) -> Layer:
    down = w.matrix(p + "ffn_down.weight", d, 0)
    return Layer(window, heads, kv, dim, scale, own, cache, w.vector(p + "attn_norm.weight", d),
        w.matrix(p + "attn_q.weight", heads * dim, d), w.vector(p + "attn_q_norm.weight", dim),
        w.matrix(p + "attn_k.weight", kv * dim, d) if own else None, w.vector(p + "attn_k_norm.weight", dim) if own else [],
        w.matrix(p + "attn_v.weight", kv * dim, d) if own else None,
        w.matrix(p + "attn_output.weight", d, heads * dim), w.vector(p + "post_attention_norm.weight", d),
        w.vector(p + "ffn_norm.weight", d), w.matrix(p + "ffn_gate.weight", down.cols, d), w.matrix(p + "ffn_up.weight", down.cols, d), down,
        w.vector(p + "post_ffw_norm.weight", d),
        w.matrix(p + "inp_gate.weight", ple, d) if ple > 0 else None, w.matrix(p + "proj.weight", d, ple) if ple > 0 else None,
        w.vector(p + "post_norm.weight", d) if ple > 0 else [],
        w.vector(p + "layer_output_scale.weight", 1)[0] if p + "layer_output_scale.weight" in w.vectors else f32(1))

# Cosines and sines of the angles by which queries and keys are turned: the token's place in the text
class _Rope:
    speed: list[float]          # angle per position
    cos: list[f32]
    sin: list[f32]
    def set(self, begin: int, n: int):
        h = len(self.speed)
        for t in range(n):
            for i in range(h):
                a = float(begin + t) * self.speed[i]
                self.cos[t * h + i], self.sin[t * h + i] = f32(math.cos(a)), f32(math.sin(a))
def _rope(dim: int, base: float, scale: float, factors: list[f32]) -> _Rope:
    speed = [1.0 / (base ** (2.0 * i / dim) * scale * (float(factors[i]) if factors else 1.0)) for i in range(dim // 2)]
    return _Rope(speed, [f32(0)] * (BATCH * dim // 2), [f32(0)] * (BATCH * dim // 2))

# The small network that comes with Gemma 4. It guesses the tokens after the next one from what the big one has computed: its layers have no
# keys and values of their own but look into the caches of the model. The model then checks several guesses in one pass, which takes hardly
# longer than one token: the time goes into reading the weights.
class Drafter:
    width: int
    layers: list[Layer]
    embed: K.Matrix             # its own table of tokens, only for the scores
    before: K.Matrix            # embedding and last vector of the model -> its own vector
    after: K.Matrix             # and back
    norm: list[f32]
    scores: list[f32]

class Model:
    arch: str                   # "gemma3" or "gemma4"
    width: int                  # numbers per token
    vocab: int
    context: int                # tokens that fit in
    exact: bool
    layers: list[Layer] = []
    ids: list[int] = []         # the tokens that are in the caches
    drafter: Drafter? = None
    trace: dict[str, list[f32]]? = None     # for tests: collects the vector of the last token at every stage, under the names of llama.cpp
    _path: str
    _eps: f32
    _softcap: f32
    _most_heads: int
    _own: int                   # the layers from here on read the cache of another one
    _embed: K.Matrix
    _output: K.Matrix
    _output_norm: list[f32]
    _full: _Rope                # for layers that see everything, and for the others
    _slide: _Rope
    _caches: list[Cache] = []
    _ple: int                   # Gemma 4: length of the vector per token and layer
    _ple_table: K.Matrix?
    _ple_low: K.Matrix?         # for the layers with a cache of their own, and for the others
    _ple_high: K.Matrix?
    _ple_norm: list[f32]
    # working memory
    _x: list[f32]
    _h: list[f32]
    _heads: list[f32]
    _found: list[f32]
    _a: list[f32]
    _b: list[f32]
    _low: list[f32]
    _high: list[f32]
    _scores: list[f32]          # for one token, and for several
    _rows: list[f32] = []
    _steps: int = 0
    _work: list[f32]

    # With exact=True the products use the weights and vectors as 32-bit floats, without the rounding to 8 bits: many times slower, for checks.
    def __init__(self, g: Gguf, context: int = 4096, exact: bool = False):
        m = g.meta
        arch = m.get_str("general.architecture", "")
        if arch != "gemma3" and arch != "gemma4": raise ValueError(f"{g.path}: models of the kind {arch!r} are not supported, only gemma3 and gemma4")
        if m.get_int(arch + ".expert_count", 0) > 0: raise ValueError(f"{g.path}: models with a mixture of experts are not supported")
        n = m.get_int(arch + ".block_count")
        if n < 1 or context < 1: raise ValueError(f"{g.path}: {n} layers, a context of {context} tokens")
        self.arch, self._path = arch, g.path
        self.context, self.exact = context, exact
        self.width = d = m.get_int(arch + ".embedding_length")
        self._eps = f32(m.get_float(arch + ".attention.layer_norm_rms_epsilon"))
        self._softcap = f32(m.get_float(arch + ".final_logit_softcapping", 0.0))
        self._own = own = n - m.get_int(arch + ".attention.shared_kv_layers", 0)
        self._ple = ple = m.get_int(arch + ".embedding_length_per_layer_input", 0)
        if own < 1: raise ValueError(f"{g.path}: no layer has keys of its own")
        window = m.get_int(arch + ".attention.sliding_window", 0)
        slides = [w != 0 for w in m.get_ints(arch + ".attention.sliding_window_pattern", [])]
        if len(slides) < 2:                     # Gemma 3 gives no pattern: every sixth layer sees everything
            every = m.get_int(arch + ".attention.sliding_window_pattern", 6)
            slides = [every > 0 and i % every != every - 1 for i in range(n)]
        if window == 0: slides = [False] * n
        heads, kv_heads = _each(m.get_ints(arch + ".attention.head_count"), n), _each(m.get_ints(arch + ".attention.head_count_kv"), n)
        full_dim = m.get_int(arch + ".attention.key_length")
        slide_dim = m.get_int(arch + ".attention.key_length_swa", full_dim)

        w = _Weights(g.path, exact)
        w.load(g, own, ple * own)
        self._embed = w.matrix("token_embd.weight", 0, d)
        self.vocab = self._embed.rows
        self._output = w.matrix("output.weight", self.vocab, d) if "output.weight" in w.matrices else self._embed
        self._output_norm = w.vector("output_norm.weight", d)
        self._ple_norm = []
        self._ple_table, self._ple_low, self._ple_high = None, None, None
        if ple > 0:
            self._ple_table = w.matrix("per_layer_token_embd.weight", self.vocab, ple * n)
            self._ple_low = w.matrix("per_layer_model_proj.weight", ple * own, d)
            if own < n: self._ple_high = w.matrix("per_layer_model_proj.weight/2", ple * (n - own), d)
            self._ple_norm = [x * f32(0.5 ** 0.5) for x in w.vector("per_layer_proj_norm.weight", ple)]
        factors = w.vector("rope_freqs.weight", full_dim // 2) if "rope_freqs.weight" in w.vectors else []
        linear = m.get_float(arch + ".rope.scaling.factor", 1.0) if m.get_str(arch + ".rope.scaling.type", "none") == "linear" else 1.0
        self._full = _rope(full_dim, m.get_float(arch + ".rope.freq_base"), linear, factors)
        self._slide = _rope(slide_dim, m.get_float(arch + ".rope.freq_base_swa", 10000.0), 1.0, [])

        self._caches = []
        most_heads, most_ffn = 1, 1
        self._most_heads = max(heads)
        for i in range(n):
            p = f"blk.{i}."
            dim, h, kv = slide_dim if slides[i] else full_dim, heads[i], kv_heads[i]
            if dim < 2 or dim % 2 != 0 or h < 1 or kv < 1 or h % kv != 0: raise ValueError(f"{g.path}: layer {i} has {h} heads of {dim} numbers, {kv} of them with keys")
            mine = i < own
            if mine: cache = Cache(kv, dim, window if slides[i] else 0)
            else:                               # the last layer of the same kind that has one
                like = [k for k in range(own) if slides[k] == slides[i]]
                if not like or self._caches[like[-1]].heads != kv or self._caches[like[-1]].dim != dim: raise ValueError(f"{g.path}: layer {i} has no cache to read from")
                cache = self._caches[like[-1]]
            if mine: self._caches.append(cache)
            # Gemma 4 does not scale the scores of attention; Gemma 3 does by the size of a head, in its largest model (62 layers) by d / heads
            scale = 1.0 if arch == "gemma4" else float(d // h if n == 62 else dim) ** -0.5
            self.layers.append(_layer(w, p, d, ple, h, kv, dim, window if slides[i] else 0, f32(scale), mine, cache))
            most_heads, most_ffn = max(most_heads, h * dim), max(most_ffn, self.layers[-1].down.cols)
        self._x, self._h = [f32(0)] * (BATCH * d), [f32(0)] * (BATCH * d)
        self._heads, self._found = [f32(0)] * (BATCH * most_heads), [f32(0)] * (BATCH * most_heads)
        self._a, self._b = [f32(0)] * (BATCH * most_ffn), [f32(0)] * (BATCH * most_ffn)
        self._low, self._high = [f32(0)] * (BATCH * ple * own), []
        self._scores = [f32(0)] * self.vocab
        self._work = []
        w.share(BATCH * max(d, most_ffn, most_heads))

    def __repr__(self) -> str: return f"Model({self.arch}, {len(self.layers)} layers of {self.width}, {self.vocab} tokens, context {self.context})"

    # ---------------------------------------------------------------- use

    # The scores for the token after `ids`: a list that belongs to the model and is overwritten by the next call. What the last calls
    # have computed for the same beginning is used again. ValueError when there are more tokens than the context. With want > 1 also those
    # for the tokens before: a list that begins with `want` rows of `vocab` scores, of which the last one belongs to the end of `ids`.
    def feed(self, ids: list[int], want: int = 1) -> list[f32]:
        n = len(ids)
        if n == 0: raise ValueError("feed: no tokens")
        if n > self.context: raise ValueError(f"{n} tokens do not fit into a context of {self.context}")
        if want < 1 or want > min(n, BATCH): raise ValueError(f"feed: scores after {want} of {n} tokens")
        for i in ids:
            if i < 0 or i >= self.vocab: raise ValueError(f"there is no token {i}")
        begin = self.known(ids, want)
        del self.ids[begin:]
        # With a long context the scores of attention for many tokens would take too much memory.
        batch = max(1, min(BATCH, _SCORES // (self._most_heads * (n + 2 * _LANES))))
        if want > batch: raise ValueError(f"feed: scores after {want} tokens are too many for a context of {n}")
        self._steps += 1
        if self._steps % 64 == 0: cy_gc_collect()
        while begin < n:
            end = min(n, begin + batch)
            if end < n and n - end < want: end = n - want           # the wanted ones go together
            self._step(ids, begin, end, want if end == n else 0)
            self.ids.extend(ids[begin:end])         # only what is complete: an exception leaves the model usable
            begin = end
        return self._scores if want == 1 else self._rows
    # So many tokens of `ids` need no work because they are in the caches. The last `want` ones are computed again.
    def known(self, ids: list[int], want: int = 1) -> int:
        n, have, most = 0, self.ids, min(len(ids) - want, len(self.ids))
        while n < most and ids[n] == have[n]: n += 1
        if n < len(have) and not all(c.can_rewind(n) for c in self._caches): return 0
        return n
    # Forgets all tokens, but keeps the memory
    def reset(self): self.ids.clear()

    # ---------------------------------------------------------------- guessing ahead

    def add_drafter(self, g: Gguf):
        m, arch = g.meta, "gemma4-assistant"
        if m.get_str("general.architecture", "") != arch or self.arch != "gemma4": raise ValueError(f"{g.path}: not a model that can guess for {self.arch}")
        if m.get_int(arch + ".embedding_length_out") != self.width: raise ValueError(f"{g.path}: made for a model of another size")
        n, d = m.get_int(arch + ".block_count"), m.get_int(arch + ".embedding_length")
        heads, slides = _each(m.get_ints(arch + ".attention.head_count"), n), [w != 0 for w in m.get_ints(arch + ".attention.sliding_window_pattern")]
        if len(slides) != n or n < 1 or d > self.width: raise ValueError(f"{g.path}: {n} layers of {d}")
        w = _Weights(g.path, self.exact)
        w.load(g, n, 0)
        layers: list[Layer] = []
        for i in range(n):
            like = [k for k in range(self._own) if (self.layers[k].window > 0) == slides[i]]
            if not like: raise ValueError(f"{g.path}: layer {i} has no cache to read from")
            by = self.layers[like[-1]]
            la = _layer(w, f"blk.{i}.", d, 0, heads[i], by.kv_heads, by.dim, by.window, 1, False, by.cache)
            if la.down.cols * BATCH > len(self._a) or la.heads * la.dim * BATCH > len(self._heads): raise ValueError(f"{g.path}: too wide")
            layers.append(la)
        self.drafter = Drafter(d, layers, w.matrix("token_embd.weight", self.vocab, d), w.matrix("nextn.pre_projection.weight", d, 2 * self.width),
            w.matrix("nextn.post_projection.weight", self.width, d), w.vector("output_norm.weight", d), [f32(0)] * self.vocab)
        w.share(max(2 * self.width, len(self._a) // BATCH))

    # Up to `most` guesses for the tokens after `ids`. The last one of `ids` was chosen from row `row` of the last scores and is not in the
    # caches yet, all others are. Stops when the guesses become improbable. Must be called directly after feed().
    def draft(self, ids: list[int], row: int, most: int) -> list[int]:
        out: list[int] = []
        dr, n, d, x, h, a, eps, one = self.drafter, len(ids), self.width, self._x, self._h, self._a, self._eps, f32(1)
        if dr is None or n < 2 or n - 1 > len(self.ids) or self.ids[n - 2] != ids[n - 2]: return out
        state, token, sure = h[row * d:(row + 1) * d], ids[-1], 1.0
        self._full.set(n - 1, 1)
        self._slide.set(n - 1, 1)
        while len(out) < most:
            self._embed.row(token, a)
            simd.scale(f32(float(d) ** 0.5), a, 0, d)
            simd.copy(state, a, 0, d, d)
            self._mul(dr.before, a, 1, x)
            _between(x, h, [], one, dr.layers[0].norm, eps, 1, dr.width)
            for i, la in enumerate(dr.layers):
                self._attention(la, n - 2, 1, 0)
                _between(x, h, la.o_norm, one, la.ffn_norm, eps, 1, dr.width)
                self._feed_forward(la, 1)
                _between(x, h, la.down_norm, la.out_scale, dr.layers[i + 1].norm if i + 1 < len(dr.layers) else dr.norm, eps, 1, dr.width)
            self._mul(dr.embed, h, 1, dr.scores)
            token = simd.argmax(dr.scores)
            simd.softmax(dr.scores)
            sure *= float(dr.scores[token])
            if sure < 0.45: break               # the guesses are less often right than the network believes
            out.append(token)
            if len(out) < most: self._mul(dr.after, h, 1, state)
        return out

    # ---------------------------------------------------------------- the network

    def _note(self, name: str, x: list[f32], n: int, width: int):
        t = self.trace
        if t is not None: t[name] = x[(n - 1) * width:n * width]

    # Puts the tokens ids[begin:end] behind those in the caches, and computes the scores after the last `want` ones.
    def _step(self, ids: list[int], begin: int, end: int, want: int):
        x, h, d, eps, n, first = self._x, self._h, self.width, self._eps, end - begin, begin
        if begin == 0:
            for c in self._caches: c.first = 0
        self._full.set(begin, n)
        self._slide.set(begin, n)
        self._embeddings(ids, begin, n)
        self._note("inp_scaled", x, n, d)
        if self._ple > 0: self._make_ple(ids, begin, n, want)
        layers, one = self.layers, f32(1)
        _between(x, h, [], one, layers[0].norm, eps, n, d)              # h is what goes into a layer, x the sum
        for i, la in enumerate(layers):
            if la.own: self._remember(la, begin, n)
            if i == self._own - 1:
                # No layer further up writes to a cache, so only the tokens whose scores are wanted have to go on.
                if want == 0: return
                if want < n:
                    simd.copy(x, x, (n - want) * d, 0, want * d)
                    simd.copy(h, h, (n - want) * d, 0, want * d)
                begin, n = end - want, want
            self._attention(la, begin, n, begin - first)
            _between(x, h, la.o_norm, one, la.ffn_norm, eps, n, d)
            if self.trace is not None: self._note(f"attn_out-{i}", x, n, d)
            self._feed_forward(la, n)
            after = layers[i + 1].norm if i + 1 < len(layers) else self._output_norm
            if self._ple == 0: _between(x, h, la.down_norm, la.out_scale, after, eps, n, d)
            else:
                _between(x, h, la.down_norm, one, [], eps, n, d)
                self._add_ple(la, i, n, begin - first)
                _between(x, h, la.ple_norm, la.out_scale, after, eps, n, d)
            if self.trace is not None: self._note(f"l_out-{i}", x, n, d)
        self._note("result_norm", h, n, d)
        if n > 1 and len(self._rows) < n * self.vocab: self._rows = [f32(0)] * (n * self.vocab)
        s = self._scores if n == 1 else self._rows
        self._mul(self._output, h, n, s)
        if self._softcap > 0:
            all, cap, pieces = n * self.vocab, self._softcap, n * self.vocab // 8192 + 1
            parallel for p in range(pieces):
                a = p * all // pieces
                k = (p + 1) * all // pieces - a
                simd.cyx_scale(1 / cap, s, a, s, a, k)
                simd.cyx_tanh(s, a, s, a, k)
                simd.cyx_scale(cap, s, a, s, a, k)

    def _mul(self, m: K.Matrix, x: list[f32], n: int, out: list[f32]):
        if self.exact: _exact_mul(m, x, n, out)
        else: m.mul(x, n, out)
    def _embeddings(self, ids: list[int], begin: int, n: int):
        x, h, d = self._x, self._h, self.width
        for t in range(n):
            self._embed.row(ids[begin + t], h)
            simd.copy(h, x, 0, t * d, d)
        simd.scale(f32(float(d) ** 0.5), x, 0, n * d)

    def _feed_forward(self, la: Layer, n: int):
        self._mul(la.gate, self._h, n, self._a)
        self._mul(la.up, self._h, n, self._b)
        _gelu_times(self._a, self._b, n * la.gate.rows)
        self._mul(la.down, self._a, n, self._h)
    # Keys and values of the n tokens from `begin` on, made of _h
    def _remember(self, la: Layer, begin: int, n: int):
        c, tmp, w, dim, heads = la.cache, self._heads, la.kv_heads * la.dim, la.dim, la.kv_heads
        c.reserve(begin, begin + n, self.context)
        self._mul(la.k!, self._h, n, tmp)
        self._turn(la, la.k_norm, tmp, n, heads, 0)
        for t in range(n): c.put_key(begin - c.first + t, tmp, t * w)
        self._mul(la.v!, self._h, n, tmp)
        if self.arch == "gemma4":
            for k in range(n * heads): K.rms_norm(tmp, [], self._eps, k * dim, dim)
        for t in range(n): c.put_value(begin - c.first + t, tmp, t * w)
    # Normalises keys or queries and turns them by the angles of their places; the first token is number `row` of this step
    def _turn(self, la: Layer, norm: list[f32], x: list[f32], n: int, heads: int, row: int):
        rope, dim, eps = self._slide if la.window > 0 else self._full, la.dim, self._eps
        cos, sin, all, half = rope.cos, rope.sin, n * heads, la.dim // 2
        simd.check(len(x), 0, all * dim)
        simd.check(len(norm), 0, dim)
        for k in range(all):
            _norm(x, k * dim, norm, eps, dim)
            _rotate(x, k * dim, half, cos, sin, (row + k // heads) * half)
    # _h becomes what n tokens from `begin` on collect from the tokens that they see.
    def _attention(self, la: Layer, begin: int, n: int, row: int):
        c, q, heads, dim, out = la.cache, self._heads, la.heads, la.dim, self._found
        self._mul(la.q, self._h, n, q)
        self._turn(la, la.q_norm, q, n, heads, row)
        at = begin - c.first                    # the row of the first token
        # The tokens are computed in groups, which look at `span` rows from r0 on. The spans never become smaller, therefore the scores of
        # the group from token t on, which begin at t * heads * span, do not overlap those of the group before it.
        groups = 1 if n < 8 else max(1, min(n, n * heads // 32))
        jobs, span = [_Job(0, 0, 0, 0)] * groups, 0
        for g in range(groups):
            t0, t1 = g * n // groups, (g + 1) * n // groups
            end = (at + t1 + _LANES - 1) // _LANES * _LANES
            span = max(span, end - (max(0, at + t0 + 1 - la.window) // _LANES * _LANES if la.window > 0 else 0))
            jobs[g] = _Job(t0, t1, end - span, span)
        if len(self._work) < n * heads * span: self._work = [f32(0)] * (n * heads * span * 3 // 2)
        work = self._work
        simd.check(len(q), 0, n * heads * dim)
        simd.check(len(out), 0, n * heads * dim)
        simd.check(c.rows, 0, at + n)
        simd.check(len(c.keys), c.key_at, c.rows * c.heads * dim)
        simd.check(len(c.values), c.at, c.rows * c.heads * c.groups * _LANES)
        if groups > 1:
            parallel for g in range(groups):
                j = jobs[g]
                _score(la, c, j, q, work, 0, j.span // _LANES)
                for t in range(j.t0, j.t1): _weights(la, j, t, at + t, work)
                _sum(la, c, j, work, out, 0, c.groups)
        else:
            # one token or a few: the cores share the rows of both matrices
            j, panels = jobs[0], span // _LANES
            pieces = min(48, n * heads * dim * span // 200000 + 1)
            if pieces == 1: _score(la, c, j, q, work, 0, panels)
            else:
                parallel for p in range(pieces): _score(la, c, j, q, work, p * panels // pieces, (p + 1) * panels // pieces)
            if n * heads * span < 20000:
                for t in range(n): _weights(la, j, t, at + t, work)
            else:
                parallel for t in range(n): _weights(la, j, t, at + t, work)
            if pieces == 1: _sum(la, c, j, work, out, 0, c.groups)
            else:
                parallel for p in range(pieces): _sum(la, c, j, work, out, p * c.groups // pieces, (p + 1) * c.groups // pieces)
        self._mul(la.o, out, n, self._h)

    # Gemma 4: the vectors per token and layer. Half of them comes from a table, half from the embedding of the token. All layers with a
    # cache need them for every token, the others only for the last one.
    def _make_ple(self, ids: list[int], begin: int, n: int, want: int):
        ple, own, rest, table, norm, eps = self._ple, self._own, len(self.layers) - self._own, self._ple_table!, self._ple_norm, self._eps * f32(self.width)
        low = self._low
        self._mul(self._ple_low!, self._x, n, low)
        parallel for t in range(n): _table_part(table, ids[begin + t], 0, norm, eps, low, t * own * ple, ple, own)
        if want > 0 and rest > 0:
            if len(self._high) < want * rest * ple: self._high = [f32(0)] * (want * rest * ple)
            high = self._high
            simd.copy(self._x, self._h, (n - want) * self.width, 0, want * self.width)
            self._mul(self._ple_high!, self._h, want, high)
            for t in range(want): _table_part(table, ids[begin + n - want + t], own, norm, eps, high, t * rest * ple, ple, rest)
        if self.trace is not None:
            self.trace!["inp_per_layer-0"] = low[(n - 1) * own * ple:((n - 1) * own + 1) * ple]
            if want > 0 and rest > 0: self.trace![f"inp_per_layer-{own + rest - 1}"] = self._high[(want * rest - 1) * ple:want * rest * ple]
    def _add_ple(self, la: Layer, i: int, n: int, row: int):
        ple, own, a = self._ple, self._own, self._a
        self._mul(la.ple_gate!, self._x, n, a)
        source, at, step = (self._low, (row * own + i) * ple, own * ple) if i < own else (self._high, (i - own) * ple, (len(self.layers) - own) * ple)
        simd.check(len(a), 0, n * ple)
        simd.check(len(source), at, (n - 1) * step + ple)
        for t in range(n): _gelu_part(a, source, t * ple, at + t * step, ple)
        self._mul(la.ple_out!, a, n, self._h)

# The tokens t0 .. t1 - 1 of a step look at the rows r0 .. r0 + span - 1 of a cache, both multiples of 16.
struct _Job:
    t0: int
    t1: int
    r0: int
    span: int
# Products of all queries with the keys in the panels lo .. hi - 1 -> work[(t * heads + h) * span + r - r0]
def _score(la: Layer, c: Cache, j: _Job, q: list[f32], work: list[f32], lo: int, hi: int):
    size, share = c.heads * c.dim * _LANES, la.heads // c.heads
    at = c.key_at + j.r0 // _LANES * size
    if c.heads == 1: cyx_float_panels(K.F32, c.keys, at * 4, size * 4, lo, hi, j.span, c.dim, q, j.t0 * share, (j.t1 - j.t0) * share, work)
    else:
        for t in range(j.t0, j.t1):
            for k in range(c.heads): cyx_float_panels(K.F32, c.keys, (at + k * c.dim * _LANES) * 4, size * 4, lo, hi, j.span, c.dim, q, (t * c.heads + k) * share, share, work)
# Makes weights of the scores of token t, which has the row r: their sum is 1, and those of the rows that it does not see are 0.
def _weights(la: Layer, j: _Job, t: int, r: int, work: list[f32]):
    lo = max(0, r + 1 - la.window) - j.r0 if la.window > 0 else -j.r0
    n = r + 1 - j.r0 - lo
    for h in range(la.heads):
        p = (t * la.heads + h) * j.span
        simd.cyx_fill(0, work, p, lo)
        if la.scale != 1: simd.cyx_scale(la.scale, work, p + lo, work, p + lo, n)
        simd.cyx_softmax(work, p + lo, n)
        simd.cyx_fill(0, work, p + lo + n, j.span - lo - n)
# The sums of the values times the weights: the numbers 16 * lo .. 16 * hi - 1 of the result of every head
def _sum(la: Layer, c: Cache, j: _Job, work: list[f32], out: list[f32], lo: int, hi: int):
    size, share = c.rows * _LANES, la.heads // c.heads
    at = c.at + j.r0 * _LANES
    if c.heads == 1: cyx_float_panels(K.F32, c.values, at * 4, size * 4, lo, hi, c.dim, j.span, work, j.t0 * share, (j.t1 - j.t0) * share, out)
    else:
        for t in range(j.t0, j.t1):
            for k in range(c.heads): cyx_float_panels(K.F32, c.values, (at + k * c.groups * size) * 4, size * 4, lo, hi, c.dim, j.span, work, (t * c.heads + k) * share, share, out)

def _each(xs: list[int], n: int) -> list[int]:
    if len(xs) != 1 and len(xs) != n: raise ValueError(f"{len(xs)} values for {n} layers")
    return xs if len(xs) == n else xs * n

def _exact_mul(m: K.Matrix, x: list[f32], n: int, out: list[f32]):
    rows, cols = m.rows, m.cols
    simd.check(len(x), 0, n * cols)
    simd.check(len(out), 0, n * rows)
    parallel for r in range(rows):
        row = [f32(0)] * cols
        m.row(r, row)
        for k in range(n): simd.cyx_fill(simd.cyx_dot(row, 0, x, k * cols, cols), out, k * rows + r, 1)

# For each of n vectors of d numbers: x += normalised h, if there are weights `after` for that; x *= scale; h = normalised x, if there are
# weights `before`.
def _between(x: list[f32], h: list[f32], after: list[f32], scale: f32, before: list[f32], eps: f32, n: int, d: int):
    simd.check(len(x), 0, n * d)
    simd.check(len(h), 0, n * d)
    if len(after) > 0: simd.check(len(after), 0, d)
    if len(before) > 0: simd.check(len(before), 0, d)
    if n < 8:
        for t in range(n): _one_between(x, h, after, scale, before, eps, t * d, d)
    else:
        parts = min(n, 24)
        parallel for p in range(parts):
            for t in range(p * n // parts, (p + 1) * n // parts): _one_between(x, h, after, scale, before, eps, t * d, d)
def _one_between(x: list[f32], h: list[f32], after: list[f32], scale: f32, before: list[f32], eps: f32, at: int, d: int):
    if len(after) > 0:
        _norm(h, at, after, eps, d)
        simd.cyx_add(h, at, x, at, d)
    if scale != 1: simd.cyx_scale(scale, x, at, x, at, d)
    if len(before) > 0:
        simd.cyx_copy(x, at, h, at, d)
        _norm(h, at, before, eps, d)
# x / sqrt(mean of the squares + eps) * w, without checks
@inline
def _norm(x: list[f32], at: int, w: list[f32], eps: f32, n: int):
    f = float(simd.cyx_dot(x, at, x, at, n)) / float(n) + float(eps)
    simd.cyx_scale(f32(f ** -0.5), x, at, x, at, n)
    simd.cyx_mul(w, 0, x, at, n)

# Turns the pairs x[at + i], x[at + half + i]
def _rotate(x: list[f32], at: int, half: int, cos: list[f32], sin: list[f32], c: int):
    for i in range(half):
        a, b, u, v = x[at + i], x[at + half + i], cos[c + i], sin[c + i]
        x[at + i] = a * u - b * v
        x[at + half + i] = b * u + a * v
# to[p + 16 * c] = x[at + c]
def _spread(x: list[f32], at: int, to: list[f32], p: int, n: int):
    for c in range(n): to[p + c * _LANES] = x[at + c]

# x[k] = gelu(x[k]) * y[k] for k < n
def _gelu_times(x: list[f32], y: list[f32], n: int):
    simd.check(len(x), 0, n)
    simd.check(len(y), 0, n)
    pieces = 1 if n < 20000 else min(96, n // 5000)
    if pieces == 1: _gelu_part(x, y, 0, 0, n)
    else:
        parallel for t in range(pieces): _gelu_part(x, y, t * n // pieces, t * n // pieces, (t + 1) * n // pieces - t * n // pieces)
def _gelu_part(x: list[f32], y: list[f32], i: int, j: int, n: int):
    simd.cyx_gelu(x, i, x, i, n)
    simd.cyx_mul(y, j, x, i, n)

# x[at:at + layers * ple], the vectors from the embedding, are normalised, and those of the table for token `id` from layer `first` on added.
def _table_part(table: K.Matrix, id: int, first: int, norm: list[f32], eps: f32, x: list[f32], at: int, ple: int, layers: int):
    part = [f32(0)] * (layers * ple)
    _, block, size = K.type_info(table.kind)
    if len(table.raw) > 0 and ple % block == 0: decode(table.kind, table.raw, (id * table.cols + first * ple) // block * size, layers * ple, part, 0)
    else:
        whole = [f32(0)] * table.cols
        table.row(id, whole)
        simd.copy(whole, part, first * ple, 0, layers * ple)
    simd.check(len(x), at, layers * ple)
    for i in range(layers): _norm(x, at + i * ple, norm, eps, ple)
    simd.cyx_axpy(f32((float(ple) / 2) ** 0.5), part, 0, x, at, layers * ple)

# ---------------------------------------------------------------- weights

# Reads what the network needs from the file, in the order of the file
class _Weights:
    path: str
    exact: bool
    matrices: dict[str, K.Matrix] = {}
    vectors: dict[str, list[f32]] = {}
    # Layers from `own` on have keys and values in the file that nobody uses. The first `low` rows of per_layer_model_proj become a matrix of
    # their own.
    def load(self, g: Gguf, own: int, low: int):
        read = 0
        for name, t in g.tensors.items():
            if read > 1 << 26:
                cy_gc_collect()         # the bytes of the file are not needed any more once they are packed
                read = 0
            read += t.size
            if name.startswith("blk."):
                part = name.split(".")
                if len(part) > 2 and part[1].isdigit() and int(part[1]) >= own and part[2] in ["attn_k", "attn_v", "attn_k_norm"]: continue
            if len(t.shape) == 1: self.vectors[name] = g.floats(t)
            elif len(t.shape) == 2:
                data = g.read(t)
                if name == "per_layer_model_proj.weight" and 0 < low < t.shape[1]:
                    cut = K.row_bytes(t.kind, t.shape[0]) * low
                    self.matrices[name] = K.make_matrix([t.shape[0], low], t.kind, data[:cut], self.exact)
                    self.matrices[name + "/2"] = K.make_matrix([t.shape[0], t.shape[1] - low], t.kind, data[cut:], self.exact)
                else: self.matrices[name] = K.make_matrix(t.shape, t.kind, data, lookup=self.exact or name == "per_layer_token_embd.weight")
        cy_gc_collect()
    # Number of rows and columns as they must be, 0 for any
    def matrix(self, name: str, rows: int, cols: int) -> K.Matrix:
        m = self.matrices.get(name)
        if m is None: raise ValueError(f"{self.path}: the tensor {name} is missing")
        if rows > 0 and m.rows != rows or cols > 0 and m.cols != cols: raise ValueError(f"{self.path}: {name} is {m}, not {rows} x {cols}")
        return m
    def vector(self, name: str, n: int) -> list[f32]:
        v = self.vectors.get(name)
        if v is None: raise ValueError(f"{self.path}: the tensor {name} is missing")
        if len(v) != n: raise ValueError(f"{self.path}: {name} has {len(v)} numbers, not {n}")
        return v
    # One working memory for all matrices, for n input numbers
    def share(self, n: int):
        q, d, s = [i8(0)] * n, [f32(0)] * (n // 32 + 1), [i16(0)] * (n // 16 + 1)
        for m in self.matrices.values(): m.q, m.d, m.s = q, d, s

# ---------------------------------------------------------------- choosing a token

# The n best tokens of a list of scores and the natural logarithm of their probabilities, best first
def best(scores: list[f32], n: int, at: int = 0, size: int? = None) -> list[(int, float)]:
    if n < 1: return []
    end, top, total = len(scores) if size is None else at + size, float(simd.max(scores, at, size)), 0.0
    for i in range(at, end): total += math.exp(float(scores[i]) - top)
    return [(i, float(v) - top - math.log(total)) for v, i in _largest(scores, n, at, end)]

# The k largest scores with their tokens, the largest first, of equal ones the one with the smaller number
def _largest(x: list[f32], k: int, begin: int, end: int) -> list[(f32, int)]:
    heap: list[(f32, int)] = []
    for at in range(begin, end, 256):
        n = min(end - at, 256)
        # Most blocks have nothing that is large enough.
        if len(heap) < k or simd.max(x, at, n) > heap[0][0]:
            for i in range(at, at + n):
                if len(heap) < k: heappush(heap, (x[i], begin - i))
                elif x[i] > heap[0][0]: heapreplace(heap, (x[i], begin - i))
    return [(v, -i) for v, i in sorted(heap, reverse=True)]

# Chooses the next token. With temperature 0 always the one with the largest score. Otherwise by chance, among the top_k best (0: all), as many
# of them as are needed for a probability of top_p together, and those that are at least min_p times as probable as the best one. A
# temperature below 1 prefers the probable ones, above 1 it makes all more alike. The order of the steps is that of llama.cpp: the
# temperature comes last. The same seed gives the same choices.
class Sampler:
    temperature: float
    top_k: int
    top_p: float
    min_p: float
    _random: random.Random
    def __init__(self, temperature: float = 0.0, top_k: int = 64, top_p: float = 0.95, min_p: float = 0.0, seed: int? = None):
        if not temperature >= 0 or top_k < 0 or not 0 <= top_p <= 1 or not 0 <= min_p <= 1:
            raise ValueError(f"temperature={temperature}, top_k={top_k}, top_p={top_p}, min_p={min_p}: not possible")
        self.temperature, self.top_k, self.top_p, self.min_p = temperature, top_k, top_p, min_p
        self._random = random.Random(seed)
    # From the n scores from position `at` on, without n up to the end of the list
    def pick(self, scores: list[f32], at: int = 0, n: int? = None) -> int:
        if self.temperature == 0 or self.top_k == 1: return simd.argmax(scores, at, n)
        xs = self.choices(scores, at, n)
        r = self._random.random() * sum(p for _, p in xs)
        for i, p in xs:
            r -= p
            if r < 0: return i
        return xs[0][0]
    # The tokens that can be chosen and their probabilities (not divided by the sum)
    def choices(self, scores: list[f32], at: int = 0, n: int? = None) -> list[(int, float)]:
        end, top = len(scores) if n is None else at + n, simd.max(scores, at, n)
        if self.top_k > 0: xs = _largest(scores, self.top_k, at, end)
        else:                               # what is less probable than e**-40 times the best does not matter
            low = top - f32(40 * max(1.0, self.temperature))
            xs = [(scores[i], i - at) for i in range(at, end) if scores[i] >= low]
            if self.top_p < 1: xs.sort(key=lambda e: (-e[0], e[1]))
        if self.top_p < 1:
            total, so_far, k = sum(math.exp(float(v - top)) for v, _ in xs), 0.0, 0
            while k < len(xs) and (k == 0 or so_far < self.top_p * total):
                so_far += math.exp(float(xs[k][0] - top))
                k += 1
            del xs[k:]
        if self.min_p > 0:
            low = top + f32(math.log(self.min_p))
            xs = [(v, i) for v, i in xs if v >= low]
        return [(i, math.exp(float(v - top) / self.temperature)) for v, i in xs]
