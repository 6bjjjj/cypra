# llm.gguf and llm.tokenizer. The expected numbers come from the Python packages gguf, sentencepiece and tokenizers and from llama.cpp.
import bits, os, tempfile
from llm.gguf import open_gguf, find_model, find_blob, decode, kind_name, kind_bytes, Gguf
from llm.tokenizer import Tokenizer

# Writes a GGUF file.
class Writer:
    head: list[u8] = []
    count: int = 0
    infos: list[u8] = []
    tensors: int = 0
    data: list[u8] = []
    def key(self, name: str, kind: int):
        text(self.head, name)
        number(self.head, kind, 4)
        self.count += 1
    def num(self, name: str, kind: int, v: int):
        self.key(name, kind)
        number(self.head, v, [1, 1, 2, 2, 4, 4, 4, 1, 0, 0, 8, 8, 8][kind])
    def str(self, name: str, v: str):
        self.key(name, 8)
        text(self.head, v)
    def list(self, name: str, kind: int, n: int):
        self.key(name, 9)
        number(self.head, kind, 4)
        number(self.head, n, 8)
    def strs(self, name: str, v: list[str]):
        self.list(name, 8, len(v))
        for s in v: text(self.head, s)
    def tensor(self, name: str, shape: list[int], kind: int, bytes: list[u8]):
        text(self.infos, name)
        number(self.infos, len(shape), 4)
        for d in shape: number(self.infos, d, 8)
        number(self.infos, kind, 4)
        number(self.infos, len(self.data), 8)
        self.data.extend(bytes)
        while len(self.data) % 32 != 0: self.data.append(0)
        self.tensors += 1
    def bytes(self, version: int = 3) -> list[u8]:
        b = b"GGUF"
        number(b, version, 4)
        number(b, self.tensors, 8)
        number(b, self.count, 8)
        b += self.head + self.infos
        while len(b) % 32 != 0: b.append(0)
        return b + self.data
def number(b: list[u8], v: int, n: int):
    for i in range(n): b.append(u8(v >> 8 * i & 255))
def text(b: list[u8], s: str):
    e = s.encode()
    number(b, len(e), 8)
    b.extend(e)
def save(path: str, b: list[u8]) -> str:
    with open(path, "wb") as f: f.write_bytes(b)
    return path
# The message of the ValueError that opening gives, or "" when the file is fine
def problem(path: str) -> str:
    try:
        open_gguf(path).close()
        return ""
    except ValueError as e: return str(e)

def everything() -> Writer:
    w = Writer()
    w.str("general.name", "Zürich 😀")
    w.num("u8", 0, 254)
    w.num("i8", 1, 254)
    w.num("u16", 2, 65000)
    w.num("i16", 3, 65533)
    w.num("u32", 4, 4000000000)
    w.num("i32", 5, 0xFFFFFFFC)
    w.num("f32", 6, 0x3FC00000)
    w.num("bool", 7, 1)
    w.num("u64", 10, 0x7FFFFFFFFFFFFFFF)
    w.num("big", 10, -1)
    w.num("i64", 11, -5)
    w.num("f64", 12, bits.f64_bits(-0.1))
    w.list("ints", 5, 3)
    for v in [7, -1, 0]: number(w.head, v, 4)
    w.list("floats", 6, 2)
    for v in [0x3F800000, 0xC0000000]: number(w.head, v, 4)
    w.list("bools", 7, 2)
    for v in [1, 0]: number(w.head, v, 1)
    w.strs("strs", ["", "é", "x" * 300])
    w.list("nested", 9, 2)
    for v in [5, 6]:
        number(w.head, 4, 4)        # each a list of one u32
        number(w.head, 1, 8)
        number(w.head, v, 4)
    w.list("empty", 0, 0)
    w.tensor("a", [3, 2], 0, [u8(i) for i in range(24)])
    w.tensor("b", [2], 1, [0x00, 0x3C, 0x00, 0xC0])
    w.tensor("scalar", [], 0, [0, 0, 0x28, 0x42])
    return w

test "gguf metadata and tensors":
    with tempfile.TemporaryDirectory() as d:
        g = open_gguf(save(os.path.join(d, "a.gguf"), everything().bytes()))
        m = g.meta
        assert m.get_str("general.name") == "Zürich 😀" and [m.get_int(k) for k in ["u8", "i8", "u16", "i16", "u32", "i32", "u64", "i64"]] == [254, -2, 65000, -3, 4000000000, -4, 0x7FFFFFFFFFFFFFFF, -5]
        assert m.get_float("f32") == 1.5 and m.get_float("f64") == -0.1 and m.get_float("u8") == 254.0 and m.get_bool("bool")
        assert m.get_ints("ints") == [7, -1, 0] and m.get_floats("floats") == [1.0, -2.0] and m.get_ints("bools") == [1, 0] and m.get_ints("u8") == [254] and m.get_ints("empty") == []
        assert [len(s) for s in m.get_strs("strs")] == [0, 1, 300] and m.kind("nested") == "list[list]" and m.kind("f32") == "f32" and m.kind("none") == "" and m.count("strs") == 3
        assert m.get_int("none", 5) == 5 and m.get_str("none", "x") == "x" and m.get_ints("none", []) == [] and "u8" in m and "none" not in m and len(m) == 19 and m.keys()[1] == "u8"
        for f in [lambda: str(m.get_int("big")), lambda: str(m.get_int("f32")), lambda: m.get_str("u8"), lambda: str(m.get_strs("ints")), lambda: str(m.get_ints("strs")), lambda: str(m.get_ints("nested")), lambda: str(m.get_float("general.name"))]:
            try:
                f()
                assert False
            except ValueError: pass
        try:
            m.get_int("none")
            assert False
        except KeyError as e: assert str(e) == "'none'"
        assert g.version == 3 and [t.name for t in g.tensors.values()] == ["a", "b", "scalar"]
        t = g.tensors["a"]
        assert t.shape == [3, 2] and t.size == 24 and t.offset == g.data_start and t.count() == 6
        # in any order, also backwards
        assert g.floats(g.tensors["scalar"]) == [f32(42)] and g.floats(g.tensors["b"]) == [f32(1), f32(-2)] and g.read(t) == [u8(i) for i in range(24)] and g.read(t)[0] == 0
        g.close()
        assert open_gguf(save(os.path.join(d, "b.gguf"), everything().bytes(2))).version == 2

test "damaged gguf files":
    with tempfile.TemporaryDirectory() as d:
        p, good = os.path.join(d, "x"), everything().bytes()
        assert problem(save(p, good)) == ""
        # cut off anywhere: only the padding at the end is not missed
        for n in [0, 3, 4, 23, 24, 25, 60, len(good) - 32, *range(100, len(good) - 40, 211)]: assert "not a valid GGUF file" in problem(save(p, good[:n]))
        def broken(at: int, v: list[int]) -> str:
            b = good.copy()
            for i, x in enumerate(v): b[at + i] = u8(x)
            return problem(save(p, b))
        assert "does not start with GGUF" in broken(0, [71, 71, 77, 76]) and "version 9" in broken(4, [9]) and "big endian" in broken(4, [0, 0, 0, 3])
        assert "number of tensors" in broken(8, [255] * 8) and "number of tensors" in broken(8, [0, 0, 0, 0, 0, 0, 0, 64]) and "number of metadata" in broken(16, [255] * 4)
        assert "a key at byte 24" in broken(24, [255] * 8) and "a key at byte 24" in broken(24, [0, 0, 0, 0, 0, 0, 0, 128]) and "not UTF-8" in broken(32, [255])
        assert "unknown type 13" in broken(44, [13]) and "unknown type" in broken(44, [255] * 4)
        for change in ["align", "twice", "shape", "huge", "kind", "block", "deep", "bool"]:
            w = Writer()
            if change == "align": w.num("general.alignment", 4, 12)
            elif change == "twice":
                w.num("k", 4, 1)
                w.num("k", 4, 1)
            elif change == "shape": w.tensor("t", [9], 0, [0, 0, 0, 0])
            elif change == "huge": w.tensor("t", [1 << 40, 1 << 40], 0, [0, 0, 0, 0])
            elif change == "kind": w.tensor("t", [1], 4, [0, 0, 0, 0])
            elif change == "block": w.tensor("t", [33], 8, [u8(0)] * 34)
            elif change == "bool": w.num("k", 7, 2)
            else:
                w.list("k", 9, 1)
                for _ in range(20):
                    number(w.head, 9, 4)
                    number(w.head, 1, 8)
                w.head.extend([u8(0)] * 100)
            assert problem(save(p, w.bytes())) != ""
        for v in [0, 3, 99999]:
            w = Writer()
            w.str("tokenizer.ggml.model", "llama")
            w.strs("tokenizer.ggml.tokens", ["a", "b"] if v > 0 else [])
            w.num("tokenizer.ggml.bos_token_id", 4, v)
            try:
                Tokenizer(open_gguf(save(p, w.bytes())))
                assert False
            except ValueError: pass

test "decoding of blocks":
    # (type, number of values, where the scales are, checksum of the decoded bits), three blocks each
    for kind, n, scales, sum in [(2, 96, [0], 8778481045504), (3, 96, [0, 2], 5191403390976), (6, 96, [0], 8972228501504), (7, 96, [0, 2], 5061791477248), (8, 96, [0], 11139201248128),
        (10, 768, [80, 82], 312095286284672), (11, 768, [108], 602628561136128), (12, 768, [0, 2], 330319950308808), (13, 768, [0, 2], 332342710885972), (14, 768, [208], 636400864371556)]:
        size = kind_bytes(kind, n)
        b = [u8(i * i * 7 + i * 37 + 11 & 255) for i in range(size)]
        for k in range(3):
            for j, p in enumerate(scales):
                b[k * (size // 3) + p] = u8(k)
                b[k * (size // 3) + p + 1] = 0xB4 if j == 1 else 0x38
        out = [f32(0)] * (n + 1)
        decode(kind, b, 0, n, out, 1)
        s = 0
        for i in range(n): s = s +% int(bits.f32_bits(out[i + 1])) *% (i + 1)
        assert s == sum, kind_name(kind)
    try:
        decode(8, [u8(0)] * 34, 0, 64, [f32(0)] * 64, 0)
        assert False
    except ValueError: pass

HEAD = [("<pad>", 3), ("</s>", 3), ("<s>", 3), ("<unk>", 2), ("<start_of_turn>", 3), ("<end_of_turn>", 3), ("\n", 4), ("\n\n", 4), ("  ", 4)]
TEXTS = ["", "a", "ab", "aba", "abab", "ababa", "aaaa", "bababa", "cabab", "hello hello", " hello", "hellohell hel", "a\n\n\nb  c   a", "é€م مر", "<s>ab</s>", "<start_of_turn>a<end_of_turn>\n", "<s", "ab" * 30, "cab aaab" * 9]
def small(kind: str, dir: str, space_first: bool = False) -> Tokenizer:
    w = Writer()
    w.str("tokenizer.ggml.model", kind)
    tokens, types = [s for s, _ in HEAD], [k for _, k in HEAD]
    for i in range(256):
        tokens.append(f"<0x{i:02X}>")
        types.append(6)
    more = ["▁", "a", "b", "c", "h", "e", "l", "o", "é", "م", "ر", "<", "s", ">", "ab", "ba", "aba", "he", "ll", "hell", "hello", "▁hello", "▁a", "مر", "aa", "▁▁", "cab"]
    w.strs("tokenizer.ggml.tokens", tokens + more)
    w.list("tokenizer.ggml.token_type", 5, len(tokens) + len(more))
    for k in types + [1] * len(more): number(w.head, k, 4)
    scores = [0.0] * len(tokens) + [-100.0 - i for i in range(14)] + [-1.0, -2.0, -2.0, -4.0, -5.0, -6.0, -7.0, -8.0, -9.0, -10.0, -1.5, -300.0, -0.5]
    w.list("tokenizer.ggml.scores", 6, len(scores))
    for x in scores: number(w.head, int(bits.f32_bits(f32(x))), 4)
    w.strs("tokenizer.ggml.merges", ["a b", "c ab", "ab a", "a ba", "b a", "a a", "▁ ▁", "h e", "l l", "he ll", "hell o", "▁ hello", "▁ a", "م ر", "o o", "nothing", " "])
    for name, v in [("bos", 2), ("eos", 1), ("unknown", 3)]: w.num(f"tokenizer.ggml.{name}_token_id", 4, v)
    w.num("tokenizer.ggml.add_space_prefix", 7, int(space_first))
    return Tokenizer(open_gguf(save(os.path.join(dir, "t.gguf"), w.bytes())))

test "tokenizer of a small vocabulary":
    long = [[279] * 30, [291, 265, 289, 279] * 9]
    want = [[], [266], [279], [281], [279, 279], [279, 281], [289, 289], [267, 279, 281], [291, 279], [285, 286], [286], [285, 284, 265, 282, 271], [266, 7, 6, 267, 8, 268, 8, 287],
        [273, 235, 139, 181, 274, 265, 288], [2, 279, 1], [4, 266, 5, 6], [276, 277]] + long
    with tempfile.TemporaryDirectory() as d:
        a = small("llama", d)
        for s, w in zip(TEXTS, want):
            assert a.encode(s) == [2] + w, s
            assert a.decode(w, special=True) == s
        b = small("gemma4", d)
        for s, w in zip(TEXTS, want): assert b.encode(s)[1:] == w, s
        for t in [a, b]:
            assert t.encode("<s>a", special=False) == [276, 277, 278, 266] and t.encode("\n", special=False) == [6] and t.encode("") == [2]
            assert (t.bos, t.eos, t.eot, t.unk, t.chat_format) == (2, 1, 5, 3, "gemma3") and t.is_end(1) and t.is_end(5) and not t.is_end(2)
            assert t.piece(265) == "▁" and t.token("▁hello") == 286 and t.token("xyz") == -1 and t.bytes_of(265) == [32] and t.bytes_of(2) == [] and t.bytes_of(9 + 0xE2) == [0xE2]
            assert t.decode([2, 286, 5]) == " hello" and t.decode([2, 286], special=True) == "<s> hello"
            assert parallel [len(t.encode(s)) for s in TEXTS] == [len(t.encode(s)) for s in TEXTS]
        c = small("llama", d, True)
        assert c.encode("hello") == [2, 286] and c.encode("<s>a hello") == [2, 2, 287, 286] and c.decode([286, 286]) == "hello hello"

test "streams and bytes that are not UTF-8":
    with tempfile.TemporaryDirectory() as d:
        t = small("llama", d)
        def push(bytes: list[int]) -> list[str]:
            s = t.stream()
            r = [s.push(9 + x) for x in bytes]
            r.append(s.finish())
            assert "".join(r) == t.decode([9 + x for x in bytes])
            return r
        assert push([0xF0, 0x9F, 0x98, 0x80]) == ["", "", "", "😀", ""] and push([0xE2, 0x82]) == ["", "", "\ufffd"] and push([0xE2, 0x82, 65]) == ["", "", "\ufffdA", ""]
        assert push([0xFF, 0xC0, 0x80]) == ["\ufffd", "\ufffd", "\ufffd", ""] and push([0xED, 0xA0, 0x80]) == ["", "\ufffd\ufffd", "\ufffd", ""] and push([0xF4, 0x90]) == ["", "\ufffd\ufffd", ""] and push([]) == [""]
        s = t.stream()
        assert [s.push(i) for i in [2, 285, 286, 5]] == ["", "hello", " hello", ""]

test "chats":
    with tempfile.TemporaryDirectory() as d:
        t = small("llama", d)
        chat = [("system", "s1"), ("user", " hi "), ("assistant", "yo"), ("assistant", "x"), ("user", "why?")]
        assert t.chat_text(chat) == "<start_of_turn>user\ns1\n\n hi <end_of_turn>\n<start_of_turn>model\nyo\n\nx<end_of_turn>\n<start_of_turn>user\nwhy?<end_of_turn>\n<start_of_turn>model\n"
        assert t.chat_text([("user", "hi"), ("assistant", "yo")]) == "<start_of_turn>user\nhi<end_of_turn>\n<start_of_turn>model\nyo"
        assert t.chat_prompt([("user", "a")])[:2] == [2, 4]
        t.chat_format = "gemma4"
        assert t.chat_text(chat) == "<|turn>system\ns1<turn|>\n<|turn>user\nhi<turn|>\n<|turn>model\nyox<turn|>\n<|turn>user\nwhy?<turn|>\n<|turn>model\n"
        assert t.chat_text([("user", "a"), ("assistant", "<|channel>thought\nhm<channel|> b "), ("user", "c")], think=True) == "<|turn>system\n<|think|>\n<turn|>\n<|turn>user\na<turn|>\n<|turn>model\nb<turn|>\n<|turn>user\nc<turn|>\n<|turn>model\n"
        for bad in [[("tool", "x")], [("", "")]]:
            try:
                t.chat_text(bad)
                assert False
            except ValueError: pass

test "models of ollama":
    with tempfile.TemporaryDirectory() as d:
        old = os.environ.get("OLLAMA_MODELS", "")
        os.environ["OLLAMA_MODELS"] = d
        os.makedirs(os.path.join(d, "blobs"))
        for p in ["registry.ollama.ai/library/tiny", "registry.ollama.ai/me/tiny"]: os.makedirs(os.path.join(d, "manifests", p))
        blob = save(os.path.join(d, "blobs", "sha256-ab"), [1])
        layer = '{"mediaType": "application/vnd.ollama.image.model", "digest": "sha256:ab", "size": 1}'
        with open(os.path.join(d, "manifests/registry.ollama.ai/library/tiny/1b"), "w") as f: f.write('{"layers": [' + layer + "]}")
        # a manifest that names others, of which the first is for another program
        with open(os.path.join(d, "manifests/registry.ollama.ai/me/tiny/latest"), "w") as f:
            f.write('{"manifests": [{"mediaType": "application/vnd.docker.distribution.manifest.v2+json", "digest": "sha256:c1"}, {"mediaType": "application/vnd.docker.distribution.manifest.v2+json", "digest": "sha256:c2"}]}')
        with open(os.path.join(d, "blobs", "sha256-c1"), "w") as f: f.write('{"format": "safetensors", "layers": [' + layer.replace(":ab", ":ff") + "]}")
        with open(os.path.join(d, "blobs", "sha256-c2"), "w") as f: f.write('{"format": "gguf", "layers": [' + layer + "]}")
        assert find_model("tiny:1b") == blob and find_model("library/tiny:1b") == blob and find_model("me/tiny") == blob and find_model(blob) == blob
        for name in ["tiny", "tiny:2b", "../tiny:1b", "", "a:b:c", "x.gguf", "a/b/c/d/e"]:
            try:
                find_model(name)
                assert False, name
            except FileNotFoundError: pass
        try:
            find_blob("tiny:1b", "template")
            assert False
        except FileNotFoundError: pass
        os.remove(blob)
        try:
            find_model("tiny:1b")
            assert False
        except FileNotFoundError as e: assert "incomplete" in str(e)
        if old: os.environ["OLLAMA_MODELS"] = old
        else: del os.environ["OLLAMA_MODELS"]

# With the real models, when Ollama has them
def real(name: str) -> Tokenizer?:
    try: return Tokenizer(open_gguf(find_model(name)))
    except FileNotFoundError: return None
test "the tokenizers of gemma":
    texts = ["Hello, مرحبا بالعالم!", "天空为什么是蓝色的？ 👍🏽", "def f(x):\n    return x  # ok\n\n\n", "\U0010FFFF" + " " * 40, "<start_of_turn>user<turn|>"]
    ids = [[2, 9259, 236764, 150423, 107602, 17193, 236888], [2, 141370, 38157, 237026, 240123, 40074, 237536, 103712, 242713],
        [2, 2063, 517, 236769, 236781, 1473, 107, 140, 2060, 1123, 138, 236865, 7546, 109], [2, 482, 381, 429, 429, 167, 145]]
    chat = [("system", "Be brief."), ("user", "hi"), ("assistant", "Hello"), ("user", "why?")]
    t = real("gemma3:270m")
    if t is not None:
        assert [t.encode(s) for s in texts] == ids + [[2, 105, 2364, 236820, 887, 111038]]
        assert t.chat_prompt(chat) == [2, 105, 2364, 107, 3912, 8652, 236761, 108, 2202, 106, 107, 105, 4368, 107, 9259, 106, 107, 105, 2364, 107, 36425, 236881, 106, 107, 105, 4368, 107]
        assert [t.decode(t.encode(s)) for s in texts[:4]] == texts[:4]
    t = real("gemma4:e2b")
    if t is not None:
        assert [t.encode(s) for s in texts] == ids + [[2, 236820, 3041, 236779, 1340, 236779, 887, 236813, 2364, 106]]
        assert t.chat_prompt(chat) == [2, 105, 9731, 107, 3912, 8652, 236761, 106, 107, 105, 2364, 107, 2202, 106, 107, 105, 4368, 107, 9259, 106, 107, 105, 2364, 107, 36425, 236881, 106, 107, 105, 4368, 107]
