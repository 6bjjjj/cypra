# The tokenizer of a GGUF file: text to token numbers and back.
#
#     from llm.gguf import open_gguf, find_model
#     from llm.tokenizer import Tokenizer
#     t = Tokenizer(open_gguf(find_model("gemma3:270m")))
#     ids = t.encode("Hello, Zürich")                      # [2, 9259, ...]: begins with t.bos when the model wants that
#     print(t.decode(ids), [t.piece(i) for i in ids])
#     ids = t.chat_prompt([("user", "Why is the sky blue?")])
#     s = t.stream()
#     for i in ids: print(s.push(i), end="")                # only whole characters
#     print(s.finish())
#
# The two kinds that Gemma uses: "llama" (SentencePiece: of all neighbours whose union is a token, join those with the best score)
# and "gemma4" (join the pair that comes first in the list of merges). In both, the leftmost pair wins among equals, spaces are written
# as U+2581 inside of tokens, and a character without a token becomes one token for each of its bytes.
# A Tokenizer is not changed by its methods: many threads may use the same one.

import bits
from heapq import heappush, heappop
from llm.gguf import Gguf, Texts

# Types of tokens
_NORMAL, _UNKNOWN, _CONTROL, _USER, _UNUSED, _BYTE = 1, 2, 3, 4, 5, 6

# Texts are hashed as polynomials: the hash of two joined texts follows from their hashes and the length of the second one.
_P: u64 = 0x1E3779B97F4A7C15
_M: u64 = 0x2545F4914F6CDD1D
_LOW: u64 = 0xFFFFFFFF
@inline
def _add(h: u64, c: u8) -> u64: return h *% _P +% u64(c) +% 1
def _hash(b: list[u8], at: int, end: int) -> u64:
    h: u64 = 0
    for i in range(at, end): h = _add(h, b[i])
    return h
@inline
def _same(a: list[u8], i: int, b: list[u8], j: int, n: int) -> bool:
    for k in range(n):
        if a[i + k] != b[j + k]: return False
    return True

# Numbers of texts under their hashes: open addressing, 32 bits of the hash and the number + 1 in one entry
class _Table:
    slot: list[u64]
    shift: int
    def put(self, h: u64, v: int):
        i = int(h *% _M >> self.shift)
        while self.slot[i] != 0: i = i + 1 & len(self.slot) - 1
        self.slot[i] = h << 32 | u64(v + 1)
def _table(n: int) -> _Table:
    k = 4
    while 1 << k < 2 * n: k += 1
    return _Table([u64(0)] * (1 << k), 64 - k)

_NEVER = 0x7FFFFFFFFFFFFFFF         # the priority of a pair that cannot be joined; otherwise smaller is earlier
_SMALL = 40                         # parts up to this many characters are joined by searching, longer ones with a heap
_JOIN_BITS = 22

# The working memory of one call of encode()
class _Work:
    text: list[u8] = []
    at: list[int] = [0] * 64        # start of each symbol, and the end of the last one
    hash: list[u64] = [u64(0)] * 64
    rank: list[int] = [0] * 64      # priority of the pair that starts here
    next: list[int] = []
    prev: list[int] = []
    heap: list[int] = []

# Tokens that are looked for in the text itself, by their first byte: a length and what all tokens of this length have in common
struct _Shape:
    n: int
    second: int                     # second byte, or -1 when they differ
    last: int

class Tokenizer:
    kind: str                       # "llama" or "gemma4"
    size: int                       # number of tokens
    bos: int                        # begin of text, end of text, end of a turn in a chat, unknown; -1 when the model has none
    eos: int
    eot: int
    unk: int
    add_bos: bool                   # encode() starts with bos, ends with eos
    add_eos: bool
    chat_format: str                # "gemma3", "gemma4" or "" when chat_prompt() does not know the format
    _merging: bool                  # joins by the list of merges
    _space_first: bool
    _texts: Texts
    _type: list[u8]
    _ids: _Table
    _rank: list[int]                # llama: priority of a token
    _merges: Texts                  # gemma4: "left right"
    _pairs: _Table
    _power: list[u64]               # _P ** n
    _join: list[u64]                # bits: this pair of characters occurs inside of a token
    _byte_id: list[int]             # token of each byte
    _byte_of: dict[int, int]        # and back
    _shapes: list[_Shape]           # longest first, those for first byte c are _shapes[_first[c]:_first[c + 1]]
    _first: list[int]

    def __init__(self, g: Gguf):
        m = g.meta
        self.kind = m.get_str("tokenizer.ggml.model", "")
        if self.kind != "llama" and self.kind != "gemma4": raise ValueError(f"{g.path}: tokenizers of the kind {self.kind!r} are not supported")
        self._merging = self.kind == "gemma4"
        for key in ["tokenizer.ggml.tokens"] + (["tokenizer.ggml.merges"] if self._merging else []):
            if key not in m: raise ValueError(f"{g.path}: {key} is missing")
        t = m.texts("tokenizer.ggml.tokens")
        n = len(t)
        if n == 0 or n > 1 << 30: raise ValueError(f"{g.path}: a vocabulary of {n} tokens")
        self._texts = t
        self.size = n
        kinds = m.get_ints("tokenizer.ggml.token_type", [])
        if kinds and len(kinds) != n: raise ValueError(f"{g.path}: {n} tokens, but {len(kinds)} token types")
        self._type = [u8(k) if 1 <= k <= 6 else u8(_NORMAL) for k in kinds] if kinds else [u8(_NORMAL)] * n
        longest = 1
        for i in range(n): longest = max(longest, t.end[i] - t.at[i])
        self._power = [u64(1)] * (min(longest, 1 << 20) + 2)
        for i in range(1, len(self._power)): self._power[i] = self._power[i - 1] *% _P
        self._ids = _table(n)
        hashes = [u64(0)] * n
        parallel for i in range(n): hashes[i] = _hash(t.data, t.at[i], t.end[i])
        for i in range(n): self._ids.put(hashes[i], i)
        self._rank = []
        self._merges = Texts([], [], [])
        self._pairs = _table(0)
        self._join = [u64(0)] * (1 << _JOIN_BITS - 6)
        self._byte_id = [-1] * 256
        self._byte_of = {}
        self._shapes = []
        self._first = [0] * 257
        self._space_first = m.get_bool("tokenizer.ggml.add_space_prefix", self.kind == "llama")
        self.add_bos = m.get_bool("tokenizer.ggml.add_bos_token", True)
        self.add_eos = m.get_bool("tokenizer.ggml.add_eos_token", False)
        self.bos = self.eos = self.unk = self.eot = -1
        self.chat_format = ""
        # all fields are set: methods may be used from here on
        self.bos = self._special(g, "bos", 1)
        self.eos = self._special(g, "eos", 2)
        self.unk = self._special(g, "unknown", 0)
        self.eot = self._special(g, "eot", -1)
        for s, chat in [("<turn|>", "gemma4"), ("<end_of_turn>", "gemma3")]:
            k = self.token(s)
            if k >= 0 and self._type[k] == _CONTROL:
                if self.eot < 0: self.eot = k
                if self.token("<|turn>" if chat == "gemma4" else "<start_of_turn>") >= 0: self.chat_format = chat
                break
        self._find_shapes()
        for i in range(n):
            if self._type[i] == _BYTE: self._set_byte(i)
        if self._merging: self._load_merges(g)
        else:
            scores = m.get_floats("tokenizer.ggml.scores", [])
            if scores and len(scores) != n: raise ValueError(f"{g.path}: {n} tokens, but {len(scores)} scores")
            self._rank = [_order(scores[i]) if scores else 0 for i in range(n)]
            for i in range(n):
                k = self._type[i]
                if k == _CONTROL or k == _UNKNOWN or k == _BYTE: self._rank[i] = _NEVER
        self._find_joins()

    def _special(self, g: Gguf, name: str, default: int) -> int:
        k = g.meta.get_int(f"tokenizer.ggml.{name}_token_id", default)
        if k == 0xFFFFFFFF: return -1
        if k >= self.size:
            if f"tokenizer.ggml.{name}_token_id" not in g.meta: return -1
            raise ValueError(f"{g.path}: the {name} token is number {k} of {self.size}")
        return max(k, -1)
    # "<0x0A>" stands for the byte 10
    def _set_byte(self, i: int):
        s = self._texts[i]
        if len(s) == 6 and s.startswith("<0x") and s[5] == ">":
            v = int(s[3:5], 16)
            if self._byte_id[v] < 0:
                self._byte_id[v] = i
                self._byte_of[i] = v
    @noinline
    def _find_shapes(self):
        t = self._texts
        seen: dict[int, _Shape] = {}
        for i in range(self.size):
            k, n = self._type[i], t.end[i] - t.at[i]
            if k != _CONTROL and k != _USER and k != _UNKNOWN or n == 0: continue
            key = int(t.data[t.at[i]]) << 32 | n
            second, last = int(t.data[t.at[i] + 1]) if n > 1 else -1, int(t.data[t.end[i] - 1])
            old = seen.get(key)
            if old is None: seen[key] = _Shape(n, second, last)
            else: seen[key] = _Shape(n, second if old.second == second else -1, last if old.last == last else -1)
        for key in sorted(seen, key=lambda k: (k >> 32, -(k & 0xFFFFFFFF))):
            self._shapes.append(seen[key])
            self._first[(key >> 32) + 1] += 1
        for c in range(256): self._first[c + 1] += self._first[c]
    @noinline
    def _find_joins(self):
        t, d = self._texts, self._texts.data
        for i in range(self.size):
            k = self._type[i]
            if k == _CONTROL or k == _BYTE or k == _UNKNOWN: continue
            p, end, before = t.at[i], t.end[i], u64(0)
            while p < end:
                c = u64(0)
                for q in range(p, min(end, p + _width(d[p]))): c = c << 8 | u64(d[q])
                if before != 0:
                    j = _pair_bit(before, c)
                    self._join[j >> 6] |= u64(1) << (j & 63)
                before = c
                p += _width(d[p])
    @noinline
    def _load_merges(self, g: Gguf):
        m = g.meta.texts("tokenizer.ggml.merges")
        n = len(m)
        if n > 1 << 30: raise ValueError(f"{g.path}: {n} merges")
        self._merges = m
        hashes = [u64(0)] * n
        parallel for i in range(n): hashes[i] = self._merge_hash(m, i)
        self._pairs = _table(n)
        for i in range(n):
            if hashes[i] != 0: self._pairs.put(hashes[i], i)
    # The hash of "left right", or 0 when "leftright" is not a token
    @noinline
    def _merge_hash(self, m: Texts, i: int) -> u64:
        p, end = m.at[i], m.end[i]
        mid = p + 1
        while mid < end and m.data[mid] != 32: mid += 1
        if mid >= end - 1: return 0
        whole = _hash(m.data, mid + 1, end) +% _hash(m.data, p, mid) *% self._pow(end - mid - 1)
        slot, t = self._ids.slot, self._texts
        j = int(whole *% _M >> self._ids.shift)
        while slot[j] != 0:
            if slot[j] >> 32 == whole & _LOW:
                k = int(slot[j] & _LOW) - 1
                if t.end[k] - t.at[k] == end - p - 1 and _same(t.data, t.at[k], m.data, p, mid - p) and _same(t.data, t.at[k] + mid - p, m.data, mid + 1, end - mid - 1):
                    return _hash(m.data, p, end)
            j = j + 1 & len(slot) - 1
        return 0
    def _pow(self, n: int) -> u64: return self._power[n] if n < len(self._power) else 0

    # ---------------------------------------------------------------- tokens

    def __len__(self) -> int: return self.size
    def __repr__(self) -> str: return f"Tokenizer({self.kind}, {self.size} tokens)"
    # The number of the token with exactly this text, or -1
    def token(self, text: str) -> int:
        b = text.encode()
        return self._find(_hash(b, 0, len(b)), b, 0, len(b))
    # The text of a token as it is in the file: "▁the", "<0x0A>", "<bos>"
    def piece(self, id: int) -> str:
        if id < 0 or id >= self.size: raise ValueError(f"there is no token {id}")
        return self._texts[id]
    # True for the tokens after which a model has finished its answer
    def is_end(self, id: int) -> bool: return id >= 0 and (id == self.eos or id == self.eot)
    def is_control(self, id: int) -> bool: return 0 <= id < self.size and (self._type[id] == _CONTROL or self._type[id] == _UNKNOWN)

    @noinline
    def _find(self, h: u64, b: list[u8], at: int, end: int) -> int:
        slot, t, tag = self._ids.slot, self._texts, h & _LOW
        i = int(h *% _M >> self._ids.shift)
        while True:
            e = slot[i]
            if e == 0: return -1
            if e >> 32 == tag:
                k = int(e & _LOW) - 1
                if t.end[k] - t.at[k] == end - at and _same(t.data, t.at[k], b, at, end - at): return k
            i = i + 1 & len(slot) - 1

    # Priority of joining b[at:mid] and b[mid:end], whose hashes are h and h2
    @noinline
    def _priority(self, h: u64, h2: u64, b: list[u8], at: int, mid: int, end: int) -> int:
        n = end - mid
        if end - at > len(self._power) - 2: return _NEVER
        if not self._merging:
            k = self._find(h *% self._power[n] +% h2, b, at, end)
            return _NEVER if k < 0 else self._rank[k]
        both = (h *% _P +% 33) *% self._power[n] +% h2
        slot, m, tag = self._pairs.slot, self._merges, both & _LOW
        i = int(both *% _M >> self._pairs.shift)
        while True:
            e = slot[i]
            if e == 0: return _NEVER
            if e >> 32 == tag:
                k = int(e & _LOW) - 1
                p = m.at[k]
                if m.end[k] - p == end - at + 1 and m.data[p + mid - at] == 32 and _same(m.data, p, b, at, mid - at) and _same(m.data, p + mid - at + 1, b, mid, n): return k
            i = i + 1 & len(slot) - 1

    # ---------------------------------------------------------------- encoding

    # With `special`, the names of control tokens in the text ("<end_of_turn>") become these tokens, and the begin of text token is
    # put in front when the model wants it. Without, the text is taken as it is.
    def encode(self, text: str, special: bool = True) -> list[int]:
        out: list[int] = []
        if special and self.add_bos and self.bos >= 0: out.append(self.bos)
        self._encode(text.encode(), special, out)
        if special and self.add_eos and self.eos >= 0: out.append(self.eos)
        return out
    def _encode(self, b: list[u8], special: bool, out: list[int]):
        w = _Work()
        n, i, start, first = len(b), 0, 0, self._first
        while i < n:
            c = int(b[i])
            if first[c] == first[c + 1]:
                i += 1
                continue
            k = self._token_at(b, i, special)
            if k < 0:
                i += 1
                continue
            self._part(b, start, i, w, out)
            out.append(k)
            i += self._texts.end[k] - self._texts.at[k]
            start = i
        self._part(b, start, n, w, out)
    # The longest control or user defined token that starts at b[i], or -1
    @noinline
    def _token_at(self, b: list[u8], i: int, special: bool) -> int:
        c = int(b[i])
        for j in range(self._first[c], self._first[c + 1]):
            s = self._shapes[j]
            end = i + s.n
            if end > len(b) or s.last >= 0 and int(b[end - 1]) != s.last or s.second >= 0 and int(b[i + 1]) != s.second: continue
            k = self._find(_hash(b, i, end), b, i, end)
            if k >= 0 and (self._type[k] == _USER or special and (self._type[k] == _CONTROL or self._type[k] == _UNKNOWN)): return k
        return -1
    # Text without such tokens
    @noinline
    def _part(self, b: list[u8], start: int, end: int, w: _Work, out: list[int]):
        if start == end: return
        t = w.text
        t.clear()
        if self._space_first: _space(t)
        for i in range(start, end):
            if b[i] == 32: _space(t)
            else: t.append(b[i])
        # Cut where no token contains both neighbours: what is on one side has no influence on the other.
        p, n, before = 0, 0, u64(0)
        while p < len(t):
            wide = _width(t[p])
            h, c = u64(0), u64(0)
            for q in range(p, p + wide):
                h = _add(h, t[q])
                c = c << 8 | u64(t[q])
            if n > 0:
                j = _pair_bit(before, c)
                if self._join[j >> 6] >> (j & 63) & 1 == 0:
                    self._join_all(w, n, p, out)
                    n = 0
            if n + 1 >= len(w.at):
                w.at.extend([0] * len(w.at))
                w.hash.extend([u64(0)] * len(w.hash))
                w.rank.extend([0] * len(w.rank))
            w.at[n], w.hash[n] = p, h
            n += 1
            before = c
            p += wide
        if n > 0: self._join_all(w, n, p, out)
    # Joins the n symbols of w, which end at `end`, and puts the resulting tokens into out
    @noinline
    def _join_all(self, w: _Work, n: int, end: int, out: list[int]):
        if n > _SMALL:
            self._join_many(w, n, end, out)
            return
        t, at, hash, rank = w.text, w.at, w.hash, w.rank
        at[n] = end
        for i in range(n - 1): rank[i] = self._priority(hash[i], hash[i + 1], t, at[i], at[i + 1], at[i + 2])
        while n > 1:
            best, k = _NEVER, 0
            for i in range(n - 1):
                if rank[i] < best: best, k = rank[i], i
            if best == _NEVER: break
            hash[k] = hash[k] *% self._power[at[k + 2] - at[k + 1]] +% hash[k + 1]
            n -= 1
            for i in range(k + 1, n): at[i], hash[i], rank[i - 1] = at[i + 1], hash[i + 1], rank[i]
            at[n] = end
            if k > 0: rank[k - 1] = self._priority(hash[k - 1], hash[k], t, at[k - 1], at[k], at[k + 1])
            if k < n - 1: rank[k] = self._priority(hash[k], hash[k + 1], t, at[k], at[k + 1], at[k + 2])
        for i in range(n): self._emit(hash[i], t, at[i], at[i + 1], out)
    @noinline
    def _join_many(self, w: _Work, n: int, end: int, out: list[int]):
        t, at, hash, rank, heap = w.text, w.at, w.hash, w.rank, w.heap
        if n >= 1 << 31: raise ValueError("encode: the text is too long")
        at[n] = end
        next, prev = [i + 1 for i in range(n)], [i - 1 for i in range(n)]
        heap.clear()
        for i in range(n - 1):
            rank[i] = self._priority(hash[i], hash[i + 1], t, at[i], at[i + 1], at[i + 2])
            if rank[i] != _NEVER: heappush(heap, rank[i] << 31 | i)
        rank[n - 1] = _NEVER
        while heap:
            e = heappop(heap)
            k = e & 0x7FFFFFFF
            if rank[k] != e >> 31: continue             # one of the two has been joined with another one since
            r = next[k]
            stop = at[next[r]]
            hash[k] = hash[k] *% self._power[stop - at[r]] +% hash[r]
            rank[r] = _NEVER
            next[k] = next[r]
            if next[r] < n: prev[next[r]] = k
            rank[k] = _NEVER if next[k] == n else self._priority(hash[k], hash[next[k]], t, at[k], at[next[k]], at[next[next[k]]])
            if rank[k] != _NEVER: heappush(heap, rank[k] << 31 | k)
            p = prev[k]
            if p >= 0:
                rank[p] = self._priority(hash[p], hash[k], t, at[p], at[k], at[next[k]])
                if rank[p] != _NEVER: heappush(heap, rank[p] << 31 | p)
        i = 0
        while i < n:
            self._emit(hash[i], t, at[i], at[next[i]], out)
            i = next[i]
    @noinline
    def _emit(self, h: u64, t: list[u8], at: int, end: int, out: list[int]):
        k = self._find(h, t, at, end)
        if k >= 0:
            out.append(k)
            return
        for i in range(at, end):
            k = self._byte_id[t[i]]
            if k >= 0: out.append(k)
            elif self.unk >= 0: out.append(self.unk)

    # ---------------------------------------------------------------- decoding

    # The bytes that a token stands for; none for a control token unless `special`
    def bytes_of(self, id: int, special: bool = False) -> list[u8]:
        out: list[u8] = []
        self._bytes(id, special, out)
        return out
    @noinline
    def _bytes(self, id: int, special: bool, out: list[u8]):
        if id < 0 or id >= self.size: raise ValueError(f"there is no token {id}")
        k = self._type[id]
        if k == _BYTE:
            v = self._byte_of.get(id)
            if v is not None: out.append(u8(v))
            return
        if not special and (k == _CONTROL or k == _UNKNOWN): return
        d, i, end = self._texts.data, self._texts.at[id], self._texts.end[id]
        while i < end:
            if d[i] == 0xE2 and i + 2 < end and d[i + 1] == 0x96 and d[i + 2] == 0x81:
                out.append(32)
                i += 3
            else:
                out.append(d[i])
                i += 1
    # The text of these tokens. Control tokens are left out unless `special`; bytes that are not UTF-8 become U+FFFD as in Python's
    # decode(errors="replace").
    def decode(self, ids: list[int], special: bool = False) -> str:
        b: list[u8] = []
        for i in ids: self._bytes(i, special, b)
        if self._space_first and b and b[0] == 32: b = b[1:]
        s, _ = _utf8(b, True)
        return s
    # For tokens that arrive one at a time
    def stream(self, special: bool = False) -> Stream: return Stream(self, special, self._space_first)

    # ---------------------------------------------------------------- chats

    # The tokens of a conversation up to the point where the model answers, as Ollama writes it for this model. `messages` are pairs of
    # a role ("system", "user" or "assistant") and a text. With `think`, Gemma 4 thinks before it answers, between <|channel> and
    # <channel|>; this is what Ollama does unless it is told otherwise. As there, "<end_of_turn>" and the like inside of a message count
    # as control tokens. Gemma 3 continues a last message of the assistant.
    def chat_prompt(self, messages: list[(str, str)], think: bool = False) -> list[int]: return self.encode(self.chat_text(messages, think))
    # The same as a text, without the token for the begin of text
    def chat_text(self, messages: list[(str, str)], think: bool = False) -> str:
        for role, _ in messages:
            if role not in ["system", "user", "assistant"]: raise ValueError(f"the role of a message is system, user or assistant, not {role!r}")
        if self.chat_format == "gemma4": return _gemma4_chat(messages, think)
        if self.chat_format != "gemma3": raise ValueError("this model has no known format for chats")
        if think: raise ValueError("this model does not support thinking")
        return _gemma3_chat(messages)

def _gemma3_chat(messages: list[(str, str)]) -> str:
    system = "\n\n".join([text for role, text in messages if role == "system"])
    turns: list[(str, str)] = []
    for role, text in messages:
        if turns and turns[-1][0] == role: turns[-1] = (role, turns[-1][1] + "\n\n" + text)
        else: turns.append((role, text))
    out: list[str] = []
    for i, (role, text) in enumerate(turns):
        last = i == len(turns) - 1
        if role == "user":
            out.append("<start_of_turn>user\n")
            if system:          # it has no turn of its own
                out.append(system + "\n\n")
                system = ""
            out.append(text + "<end_of_turn>\n")
            if last: out.append("<start_of_turn>model\n")
        elif role == "assistant": out.append("<start_of_turn>model\n" + text + ("" if last else "<end_of_turn>\n"))
    return "".join(out)
def _gemma4_chat(messages: list[(str, str)], think: bool) -> str:
    out: list[str] = []
    turns = messages
    if think:
        out.append("<|turn>system\n<|think|>\n")
        if messages and messages[0][0] == "system":
            out.append(messages[0][1].strip())
            turns = messages[1:]
        out.append("<turn|>\n")
    for i, (role, text) in enumerate(turns):
        if role != "assistant": out.append(f"<|turn>{role}\n{text.strip()}<turn|>\n")
        else:
            if i == 0 or turns[i - 1][0] != role: out.append("<|turn>model\n")
            out.append(_without_thoughts(text).strip())
            if i == len(turns) - 1 or turns[i + 1][0] != role: out.append("<turn|>\n")
    out.append("<|turn>model\n")
    return "".join(out)
# Former thoughts of the model are not shown to it again.
def _without_thoughts(text: str) -> str:
    out = ""
    while True:
        before, mark, rest = text.partition("<|channel>")
        out += before
        if not mark: return out
        _, _, text = rest.partition("<channel|>")

# Turns tokens into text piece by piece: push() returns what has become complete, finish() what is left at the end.
class Stream:
    _t: Tokenizer
    _special: bool
    _strip: bool
    _rest: list[u8] = []
    def push(self, id: int) -> str:
        self._t._bytes(id, self._special, self._rest)
        if self._strip and self._rest:
            if self._rest[0] == 32: self._rest = self._rest[1:]
            self._strip = False
        s, used = _utf8(self._rest, False)
        self._rest = self._rest[used:] if used < len(self._rest) else []
        return s
    def finish(self) -> str:
        s, _ = _utf8(self._rest, True)
        self._rest = []
        return s

# U+2581, a space inside of tokens
@inline
def _space(t: list[u8]):
    t.append(0xE2)
    t.append(0x96)
    t.append(0x81)
@inline
def _width(c: u8) -> int: return 1 if c < 0xC0 else 2 if c < 0xE0 else 3 if c < 0xF0 else 4
@inline
def _pair_bit(a: u64, b: u64) -> int: return int((a *% _P ^ b) *% _M >> 64 - _JOIN_BITS)
# Numbers whose order is the opposite of the order of the scores, below 2**32
def _order(score: float) -> int:
    b = int(bits.f32_bits(f32(score) + 0))
    return b if b >= 0x80000000 else 0x7FFFFFFF - b

# The text of b with U+FFFD for what is not UTF-8, and the number of bytes used: unless this is the end, an incomplete character at the
# end is left over.
@noinline
def _utf8(b: list[u8], last: bool) -> (str, int):
    n, i, good = len(b), 0, True
    out: list[u8] = []
    start = 0               # b[start:i] is good and not copied yet
    while i < n:
        c = b[i]
        if c < 0x80:
            i += 1
            continue
        need = 1 if 0xC2 <= c <= 0xDF else 2 if 0xE0 <= c <= 0xEF else 3 if 0xF0 <= c <= 0xF4 else 0
        lo, hi = 0xA0 if c == 0xE0 else 0x90 if c == 0xF0 else 0x80, 0x9F if c == 0xED else 0x8F if c == 0xF4 else 0xBF
        k = 1
        while k <= need and i + k < n and lo <= b[i + k] <= hi:
            lo, hi = 0x80, 0xBF
            k += 1
        if need > 0 and k == need + 1:
            i += k
            continue
        if need > 0 and i + k == n and not last: break
        out.extend(b[start:i])
        out.extend(b"\xef\xbf\xbd")
        good = False
        i += k
        start = i
    if good: return (b[:i].decode(), i)
    out.extend(b[start:i])
    return (out.decode(), i)
