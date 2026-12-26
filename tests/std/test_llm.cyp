# llm, llm.model: very small models with weights from a formula, written by the test itself. The expected scores were computed by an
# independent implementation in numpy (build/llm/python/gemma.py) from the same files. Two tests at the end use the real models when
# Ollama has them; without the files they pass at once.
#
# To renew the expected numbers: LLM_TEST_FILES=folder cypra test tests/std/test_llm.cyp keeps the files.

import bits, math, os, tempfile
import llm
from llm.gguf import open_gguf, find_model
from llm.model import Model, Sampler, best

# ---------------------------------------------------------------- writing GGUF files

class Writer:
    meta: list[u8] = []
    n_meta: int = 0
    infos: list[u8] = []
    data: list[u8] = []
    n: int = 0
    state: u64 = 88172645463325252
def num(b: list[u8], v: int, size: int):
    for k in range(size): b.append(u8(v >> 8 * k & 255))
def text(b: list[u8], s: str):
    d = s.encode()
    num(b, len(d), 8)
    b.extend(d)
def key(w: Writer, name: str, kind: int):
    text(w.meta, name)
    num(w.meta, kind, 4)
    w.n_meta += 1
def put_int(w: Writer, name: str, v: int):
    key(w, name, 4)
    num(w.meta, v, 4)
def put_float(w: Writer, name: str, v: float):
    key(w, name, 6)
    num(w.meta, int(bits.f32_bits(f32(v))), 4)
def put_str(w: Writer, name: str, v: str):
    key(w, name, 8)
    text(w.meta, v)
def put_strs(w: Writer, name: str, xs: list[str]):
    key(w, name, 9)
    num(w.meta, 8, 4)
    num(w.meta, len(xs), 8)
    for x in xs: text(w.meta, x)
def put_ints(w: Writer, name: str, xs: list[int], kind: int = 5):
    key(w, name, 9)
    num(w.meta, kind, 4)
    num(w.meta, len(xs), 8)
    for x in xs: num(w.meta, x, 1 if kind == 7 else 4)
def put_floats(w: Writer, name: str, xs: list[float]):
    key(w, name, 9)
    num(w.meta, 6, 4)
    num(w.meta, len(xs), 8)
    for x in xs: num(w.meta, int(bits.f32_bits(f32(x))), 4)
# A tensor of floats middle +- size, by a simple generator of random numbers
def tensor(w: Writer, name: str, shape: list[int], size: float, middle: float = 0.0):
    n = 1
    text(w.infos, name)
    num(w.infos, len(shape), 4)
    for d in shape:
        num(w.infos, d, 8)
        n *= d
    num(w.infos, 0, 4)
    num(w.infos, len(w.data), 8)
    for _ in range(n):
        w.state ^= w.state << 13
        w.state ^= w.state >> 7
        w.state ^= w.state << 17
        num(w.data, int(bits.f32_bits(f32(middle + size * (float(w.state >> 40) / 8388608.0 - 1)))), 4)
    while len(w.data) % 32 != 0: w.data.append(0)
    w.n += 1
def finish(w: Writer) -> list[u8]:
    out: list[u8] = []
    num(out, 0x46554747, 4)
    num(out, 3, 4)
    num(out, w.n, 8)
    num(out, w.n_meta, 8)
    out.extend(w.meta)
    out.extend(w.infos)
    while len(out) % 32 != 0: out.append(0)
    out.extend(w.data)
    return out

# ---------------------------------------------------------------- the small models

LETTERS = "abcdefghijklmnopqrstuvwxyz.,!"
def vocabulary(w: Writer, turns: (str, str), merges: bool) -> int:
    words = ["<pad>", "<eos>", "<bos>", "<unk>", turns[0], turns[1], "\n", "▁", "user", "model", "system"] + [c for c in LETTERS]
    kinds = [3, 3, 3, 2, 3, 3] + [1] * (len(words) - 6)
    put_strs(w, "tokenizer.ggml.tokens", words)
    put_ints(w, "tokenizer.ggml.token_type", kinds)
    if merges: put_strs(w, "tokenizer.ggml.merges", ["a b"])
    else: put_floats(w, "tokenizer.ggml.scores", [-float(i) for i in range(len(words))])
    put_int(w, "tokenizer.ggml.bos_token_id", 2)
    put_int(w, "tokenizer.ggml.eos_token_id", 1)
    put_int(w, "tokenizer.ggml.unknown_token_id", 3)
    key(w, "tokenizer.ggml.add_space_prefix", 7)
    num(w.meta, 0, 1)
    return len(words)

def layer(w: Writer, i: int, d: int, heads: int, kv: int, dim: int, ffn: int, ple: int):
    p = f"blk.{i}."
    if kv > 0:
        tensor(w, p + "attn_k.weight", [d, kv * dim], 0.3)
        tensor(w, p + "attn_v.weight", [d, kv * dim], 0.3)
        tensor(w, p + "attn_k_norm.weight", [dim], 0.5, 1.5)
    tensor(w, p + "attn_norm.weight", [d], 0.5, 1.0)
    tensor(w, p + "attn_q.weight", [d, heads * dim], 0.3)
    tensor(w, p + "attn_q_norm.weight", [dim], 0.5, 1.5)
    tensor(w, p + "attn_output.weight", [heads * dim, d], 0.3)
    tensor(w, p + "post_attention_norm.weight", [d], 0.5, 2.0)
    tensor(w, p + "ffn_norm.weight", [d], 0.5, 1.0)
    tensor(w, p + "ffn_gate.weight", [d, ffn], 0.4)
    tensor(w, p + "ffn_up.weight", [d, ffn], 0.4)
    tensor(w, p + "ffn_down.weight", [ffn, d], 0.4)
    tensor(w, p + "post_ffw_norm.weight", [d], 0.5, 2.0)
    if ple > 0:
        tensor(w, p + "inp_gate.weight", [d, ple], 0.4)
        tensor(w, p + "proj.weight", [ple, d], 0.4)
        tensor(w, p + "post_norm.weight", [d], 0.3, 0.5)

# Six layers, the last one sees everything; 4 heads share 2 heads of keys
def gemma3() -> list[u8]:
    w = Writer()
    put_str(w, "general.architecture", "gemma3")
    for k, v in [("block_count", 6), ("embedding_length", 24), ("feed_forward_length", 40), ("attention.head_count", 4), ("attention.head_count_kv", 2),
                 ("attention.key_length", 20), ("attention.sliding_window", 9)]: put_int(w, "gemma3." + k, v)
    put_float(w, "gemma3.attention.layer_norm_rms_epsilon", 1e-6)
    put_float(w, "gemma3.rope.freq_base", 1000000.0)
    put_str(w, "tokenizer.ggml.model", "llama")
    n = vocabulary(w, ("<start_of_turn>", "<end_of_turn>"), False)
    tensor(w, "output_norm.weight", [24], 0.5, 1.0)
    tensor(w, "token_embd.weight", [24, n], 0.4)
    for i in range(6): layer(w, i, 24, 4, 2, 20, 40, 0)
    return finish(w)
# Layers 0 to 2 have keys of their own; 3 and 5 read those of layer 2, layer 4 those of layer 1, which sees everything.
SLIDES = [1, 0, 1, 1, 0, 1]
def gemma4() -> list[u8]:
    w = Writer()
    put_str(w, "general.architecture", "gemma4")
    for k, v in [("block_count", 6), ("embedding_length", 24), ("attention.head_count", 4), ("attention.head_count_kv", 1), ("attention.key_length", 32),
                 ("attention.key_length_swa", 16), ("attention.sliding_window", 9), ("attention.shared_kv_layers", 3), ("embedding_length_per_layer_input", 8)]: put_int(w, "gemma4." + k, v)
    put_ints(w, "gemma4.feed_forward_length", [40, 40, 40, 56, 56, 56])
    put_ints(w, "gemma4.attention.sliding_window_pattern", SLIDES, 7)
    put_float(w, "gemma4.attention.layer_norm_rms_epsilon", 1e-6)
    put_float(w, "gemma4.rope.freq_base", 1000000.0)
    put_float(w, "gemma4.rope.freq_base_swa", 10000.0)
    put_float(w, "gemma4.final_logit_softcapping", 30.0)
    put_str(w, "tokenizer.ggml.model", "gemma4")
    n = vocabulary(w, ("<|turn>", "<turn|>"), True)
    tensor(w, "output_norm.weight", [24], 0.5, 1.0)
    tensor(w, "per_layer_model_proj.weight", [24, 48], 0.3)
    tensor(w, "per_layer_proj_norm.weight", [8], 0.5, 1.0)
    tensor(w, "per_layer_token_embd.weight", [48, n], 0.4)
    tensor(w, "rope_freqs.weight", [16], 2.0, 3.0)
    tensor(w, "token_embd.weight", [24, n], 0.4)
    for i in range(6):
        layer(w, i, 24, 4, 1, 16 if SLIDES[i] == 1 else 32, 40 if i < 3 else 56, 8)
        tensor(w, f"blk.{i}.layer_output_scale.weight", [1], 0.2, 0.8)
    return finish(w)
# The network that guesses for it
def assistant() -> list[u8]:
    w, a = Writer(), "gemma4-assistant."
    put_str(w, "general.architecture", "gemma4-assistant")
    for k, v in [("block_count", 2), ("embedding_length", 16), ("embedding_length_out", 24), ("attention.head_count", 2)]: put_int(w, a + k, v)
    put_ints(w, a + "attention.sliding_window_pattern", [1, 0], 7)
    tensor(w, "nextn.pre_projection.weight", [48, 16], 0.4)
    tensor(w, "nextn.post_projection.weight", [16, 24], 0.4)
    tensor(w, "output_norm.weight", [16], 0.5, 1.0)
    tensor(w, "token_embd.weight", [16, 11 + len(LETTERS)], 2.5)
    for i in range(2): layer(w, i, 16, 2, 0, 16 if i == 0 else 32, 24, 0)
    return finish(w)

FOLDER = os.environ.get("LLM_TEST_FILES", "")
def files() -> str:
    folder = FOLDER if FOLDER else tempfile.mkdtemp()
    for name, data in [("gemma3.gguf", gemma3()), ("gemma4.gguf", gemma4()), ("assistant.gguf", assistant())]:
        path = os.path.join(folder, name)
        with open(path, "wb") as f: f.write(data)
    return folder
HERE = files()
def small(name: str, exact: bool = False, context: int = 200) -> Model: return Model(open_gguf(os.path.join(HERE, name + ".gguf")), context, exact)
def loaded(name: str, context: int = 200) -> llm.LLM: return llm.load(os.path.join(HERE, name + ".gguf"), context)

# 60 tokens, more than six windows
IDS = [2] + [4 + i * i * 7 % 36 for i in range(59)]
def far(a: list[f32], b: list[f32]) -> float: return max([abs(float(x) - float(y)) for x, y in zip(a, b)])
def alike(a: list[f32], b: list[f32]) -> bool: return len(a) == len(b) and all(x == y for x, y in zip(a, b))
def greedy(m: Model, ids: list[int], n: int) -> list[int]:
    out: list[int] = []
    for _ in range(n): out.append(Sampler().pick(m.feed(ids + out)))
    return out
def fails(f) -> str:
    try: f()
    except (ValueError, OSError) as e: return e.message
    return "no error"

# ---------------------------------------------------------------- the network

SCORES3 = [f32(x) for x in [-0.75959, -0.42078, 1.18496, -1.43411, 1.16940, -0.06227, -0.59303, 1.42306, 0.83850, -0.30480, 2.11030, 2.03198, 0.94550, -1.60862, 0.58800,
    -1.83654, -0.10053, 0.11091, -0.40871, -0.46414, -0.41288, -1.28446, -1.49017, 0.50796, -0.88532, 0.51579, -0.72060, 2.34682, -1.13565, 1.22243, 1.41032, 0.76727,
    -1.25538, 0.22186, -0.02286, 0.03809, -0.39439, -0.24013, 1.72019, -0.52449]]
SCORES4 = [f32(x) for x in [0.89781, -3.23752, -2.04182, 1.15567, -1.57967, -0.43328, 3.38877, -1.72228, 2.65303, -0.21912, -1.38147, 1.07244, -1.11126, -2.69910, 0.99695,
    -0.24366, -0.63136, -1.59144, 2.71242, 0.89159, -1.10493, 0.76433, -1.79050, -0.82329, 1.59065, -1.10212, -0.14240, 0.90919, 0.91568, 0.31384, -1.22121, -1.04441,
    1.26540, -0.49412, 1.69515, 0.84391, -0.43701, 0.17219, 0.52065, 0.34426]]
NEXT3 = [14, 2, 2, 2, 21, 21, 17, 33, 33, 33, 33, 33, 33, 26, 26, 26, 26, 26, 26, 26, 26, 17]
NEXT4 = [32, 32, 0, 19, 2, 13, 34, 35, 6, 6, 34, 38, 3, 36, 8, 8, 32, 29, 30, 32, 11, 13, 23, 23, 13, 13, 37, 31, 18, 22, 17, 9, 29, 20, 0, 0, 14, 32, 31, 22]

test "the scores are those of an independent implementation":
    for exact in [False, True]:
        a, b = small("gemma3", exact), small("gemma4", exact)
        assert far(a.feed(IDS), SCORES3) < 0.00005
        assert far(b.feed(IDS), SCORES4) < 0.00005
        assert greedy(a, IDS[:20], len(NEXT3)) == NEXT3
        assert greedy(b, IDS[:20], len(NEXT4)) == NEXT4

test "the result does not depend on how the tokens are divided":
    for name in ["gemma3", "gemma4"]:
        m = small(name)
        all = m.feed(IDS)[:]
        for step in [1, 2, 7, 33]:
            m.reset()
            for n in range(step, len(IDS), step): m.feed(IDS[:n])
            assert alike(m.feed(IDS), all)
        # scores after several tokens at once
        rows = m.feed(IDS, 20)[:]
        assert len(rows) >= 20 * m.vocab
        for k in [1, 9, 19, 20]: assert alike(m.feed(IDS[:40 + k]), rows[(k - 1) * m.vocab:k * m.vocab])

test "going back and on":
    for name in ["gemma3", "gemma4"]:
        m, fresh = small(name, context=3000), small(name, context=3000)
        long = [2] + [4 + i * i % 35 for i in range(1499)]
        m.feed(long)
        for c in m._caches: assert c.window == 0 and c.rows >= 1500 or c.rows <= 9 + 128 + 128 + 16
        assert m.known(long) == 1499 and m.known(long + [5, 6]) == 1500
        other = long[:1460] + [7] * 30          # a little back: the caches with a window still have what is needed
        assert m.known(other) == 1460
        assert alike(m.feed(other), fresh.feed(other))
        far_back = long[:700] + [9] * 5         # too far: begins anew
        assert m.known(far_back) == 0
        fresh.reset()
        assert alike(m.feed(far_back), fresh.feed(far_back))
        assert m.known([3, 4]) == 0

test "wrong use of the network":
    m = small("gemma4", context=50)
    assert "do not fit" in fails(lambda: m.feed(IDS))
    assert fails(lambda: m.feed([])) == "feed: no tokens"
    assert fails(lambda: m.feed([2, 40])) == "there is no token 40"
    assert "scores after 3" in fails(lambda: m.feed([2, 3], 3))
    assert len(m.feed(IDS[:50])) == 40
    assert "only gemma3 and gemma4" in fails(lambda: small("assistant"))
    assert "not a model that can guess" in fails(lambda: m.add_drafter(open_gguf(os.path.join(HERE, "gemma3.gguf"))))
    # a file in which a tensor has another name
    with open(os.path.join(HERE, "gemma3.gguf"), "rb") as f: data = f.read()
    name, at = b"blk.3.ffn_up", 0
    while data[at:at + len(name)] != name: at += 1
    data[at + 4] = 57
    bad = os.path.join(HERE, "bad.gguf")
    with open(bad, "wb") as f: f.write(data)
    assert "blk.3.ffn_up.weight is missing" in fails(lambda: llm.load(bad))

test "guesses change the speed, not the text":
    big = loaded("gemma4")
    big.model.add_drafter(open_gguf(os.path.join(HERE, "assistant.gguf")))
    plain = Sampler()
    big.guess = 0
    want = list(big.tokens(IDS[:20], 100, plain))
    assert want == NEXT4[:len(want)] and big.stats.guessed == 0
    # nothing is an end here, so that the text is long
    big.tokenizer.eos = big.tokenizer.eot = -1
    big.guess = 0
    want = list(big.tokens(IDS[:20], 100, plain))
    assert len(want) == 100 and want[:40] == NEXT4
    for k in [1, 3, 8]:
        big.guess = k
        big.model.reset()
        assert list(big.tokens(IDS[:20], 100, plain)) == want
        assert big.stats.guessed > 0 and big.stats.tokens == 100
    # by chance as well, with the same seed
    big.guess = 0
    want = list(big.tokens(IDS[:20], 60, Sampler(1.5, 20, 0.9, seed=7)))
    big.guess = 8
    assert list(big.tokens(IDS[:20], 60, Sampler(1.5, 20, 0.9, seed=7))) == want
    assert list(big.tokens(IDS[:20], 60, Sampler(1.5, 20, 0.9, seed=8))) != want
    # Gemma 3 has no such network: what has been there before is guessed
    m = loaded("gemma3")
    m.tokenizer.eos = m.tokenizer.eot = -1
    m.guess = 0
    want = list(m.tokens(IDS[:20], 100, plain))
    m.guess = 8
    assert list(m.tokens(IDS[:20], 100, plain)) == want
    assert m.stats.right > 20

# ---------------------------------------------------------------- choosing

test "choosing a token":
    s = [f32(math.log(p)) for p in [0.1, 0.4, 0.05, 0.25, 0.2]]
    def ids(x: Sampler) -> list[int]: return [i for i, _ in x.choices(s)]
    assert Sampler().pick(s) == 1
    assert ids(Sampler(1, 3, 1.0)) == [1, 3, 4]
    assert ids(Sampler(1, 0, 0.8)) == [1, 3, 4] and ids(Sampler(1, 0, 0.64)) == [1, 3] and ids(Sampler(1, 5, 0.0)) == [1]
    assert sorted(ids(Sampler(1, 0, 1.0))) == [0, 1, 2, 3, 4]
    assert sorted(ids(Sampler(1, 0, 1.0, 0.3))) == [1, 3, 4]
    assert [round(p / 0.4, 3) for _, p in best_of(s)] == [1.0, 0.625, 0.5]
    for t in [0.5, 1.0, 2.0]:
        x, count, n = Sampler(t, 0, 1.0, seed=3), [0] * 5, 20000
        for _ in range(n): count[x.pick(s)] += 1
        p = [q ** (1 / t) for q in [0.1, 0.4, 0.05, 0.25, 0.2]]
        for i in range(5): assert abs(count[i] / n - p[i] / sum(p)) < 0.015
    a, b = Sampler(1.0, seed=5), Sampler(1.0, seed=5)
    assert [a.pick(s) for _ in range(50)] == [b.pick(s) for _ in range(50)]
    # a row in the middle of a list
    many = [f32(9)] * 7 + s + [f32(9)] * 3
    assert Sampler().pick(many, 7, 5) == 1 and [i for i, _ in Sampler(1, 2, 1.0).choices(many, 7, 5)] == [1, 3] and [i for i, _ in Sampler(1, 0, 0.7).choices(many, 7, 5)] == [1, 3, 4]
    assert "not possible" in fails(lambda: Sampler(-1.0)) and "not possible" in fails(lambda: Sampler(1.0, top_p=1.5))
    # the best of many
    big = [f32((i * 7919) % 100003) for i in range(100003)]
    assert [i for i, _ in best(big, 3)] == sorted(range(100003), key=lambda i: -big[i])[:3]
def best_of(s: list[f32]) -> list[(int, float)]: return [(i, math.exp(p)) for i, p in best(s, 3)]

# ---------------------------------------------------------------- texts

test "texts in pieces":
    m = loaded("gemma3")
    m.tokenizer.eos = m.tokenizer.eot = -1
    whole = "".join(list(m.generate("hello, model.", max_tokens=50)))
    assert m.stats.tokens == 50 and m.stats.prompt_tokens == 14 and len(whole) > 0
    assert "".join(list(m.generate("hello, model.", max_tokens=50))) == whole and m.stats.known_tokens == 13
    assert whole.startswith("".join(list(m.generate("hello, model.", max_tokens=9))))
    assert list(m.generate("hello", max_tokens=0)) == []
    # until one of some texts
    word = whole[5:8]
    assert "".join(list(m.generate("hello, model.", max_tokens=50, stop=["???", word]))) == whole[:whole.find(word)]
    # several at the same time
    a, b = m.generate("hello, model.", max_tokens=50), m.generate("abc", max_tokens=50)
    x, y = "", ""
    for _ in range(20):
        x += next(a, "")
        y += next(b, "")
    assert whole.startswith(x) and "".join(list(m.generate("abc", max_tokens=50))).startswith(y)
    # the end of the context
    n = len(list(m.tokens([2] * 190, 100, Sampler())))
    assert n == 11
    assert "the context only 200" in fails(lambda: m.generate("a" * 300)) and "empty" in fails(lambda: m.generate_ids([], 5, Sampler()))

def pieces(xs: list[str]) -> Iterator[str]:
    for x in xs: yield x
test "texts that end an answer":
    def until(xs: list[str], stop: list[str]) -> str: return "|".join(list(llm._until(pieces(xs), stop)))
    assert until(["ab", "cd"], []) == "ab|cd"
    assert until(["ab", "cd"], ["bc"]) == "a"
    assert until(["ab", "xd"], ["bc"]) == "a|bxd"
    assert until(["a", "b", "a", "b", "c"], ["abc"]) == "ab"
    assert until(["one ST", "OP two"], ["STOP", "two"]) == "one "
    assert until(["x", "yy"], ["yyy"]) == "x|yy"

test "chats":
    for name in ["gemma3", "gemma4"]:
        m = loaded(name)
        c = m.chat(system="be a user", max_tokens=12)
        first = c.ask("hello")
        assert c.messages == [("system", "be a user"), ("user", "hello"), ("assistant", first)]
        list(c.send("again"))
        assert len(c.messages) == 5 and m.stats.known_tokens > 10
        # an answer that is not read to its end
        for s in c.send("more"): break
        d = m.chat(max_tokens=3)
        d.ask("something else")
        c.ask("and more")
        assert c.messages[5] == ("user", "more") and c.messages[6][0] == "assistant" and c.messages[7] == ("user", "and more")
        # the context is 200 tokens: the oldest messages go, the system message stays
        for i in range(12): c.ask("a question, " + "abc" * i)
        assert c.messages[0][0] == "system" and c.messages[1][0] == "user" and len(c.messages) < 20
        assert len(m.tokenizer.chat_prompt(c.messages[:-1])) < 200
        k = len(c.messages)
        assert "larger context" in fails(lambda: c.send("abc" * 100)) and len(c.messages) <= k

# ---------------------------------------------------------------- the real ones, when they are there

def there(name: str) -> bool:
    try: return os.path.isfile(find_model(name))
    except OSError: return False
test "gemma3:270m":
    if there("gemma3:270m"):
        m = llm.load("gemma3:270m", context=512)
        assert "".join(list(m.generate("The capital of France is", max_tokens=2))) == " Paris."
        assert "blue" in m.chat(max_tokens=60).ask("Which color does the sky have on a clear day?").lower()
test "gemma4:e2b":
    # 4 GB of memory: only on request
    if os.environ.get("LLM_TEST_BIG", "") and there("gemma4:e2b"):
        m = llm.load("gemma4:e2b", context=512)
        assert "".join(list(m.generate("The capital of France is", max_tokens=2))) == " Paris."
        a = m.chat(max_tokens=60).ask("Name the three primary colors, separated by commas.")
        assert "red" in a.lower() and m.stats.guessed > 0
        c = m.chat(max_tokens=600, think=True)
        assert "323" in c.ask("What is 17 times 19?") and len(c.thoughts) > 0
