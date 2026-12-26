# Language models on the processor: loads the GGUF files of Ollama or llama.cpp and writes text with them. Everything is Cypra.
#
#     import llm
#     m = llm.load("gemma4:e2b")                                   # a model of Ollama, or the path of a .gguf file
#     for piece in m.generate("The capital of France is", max_tokens=20): print(piece, end="")
#
#     chat = m.chat(system="Answer in one sentence.")
#     for piece in chat.send("Why is the sky blue?"): print(piece, end="")
#     print(chat.ask("And at sunset?"))                            # the whole answer at once
#     print(m.stats)                                               # tokens and seconds of the last answer
#
# Gemma 3 and Gemma 4 without mixture of experts; texts only. The parts are modules of their own: llm.gguf reads the files, llm.tokenizer
# turns text into tokens and back, llm.model is the network, llm.kernels has the products of matrices.
#
# generate() continues a text as it is. The control tokens of the model may be part of it ("<start_of_turn>user\n..."). chat() writes them
# itself, in the way of Ollama.
#
# Without other wishes a model always takes its best token (temperature=0): the same question gives the same answer, on every computer.
# With a temperature it chooses by chance, see Sampler in llm/model.cyp; a seed makes that repeatable.
#
# A model computes one answer at a time, on all cores. Several iterators and chats of one model may be used by turns, each gets the right
# answer; but what the model has computed for one is lost when another one goes on. A model cannot be shared by threads: `spawn` would copy it.

import time
from llm.gguf import open_gguf, find_model, find_blob
from llm.tokenizer import Tokenizer
from llm.model import Model, Sampler

# What the last generate(), send() or ask() has done so far
class Stats:
    load_seconds: float = 0.0
    prompt_tokens: int = 0
    known_tokens: int = 0           # so many of these did not have to be computed: they were the beginning of the text before
    prompt_seconds: float = 0.0
    tokens: int = 0                 # written; the first one comes out of the prompt
    seconds: float = 0.0            # for the tokens after the first one
    guessed: int = 0                # tokens guessed ahead, and how many of them were right
    right: int = 0
    # Tokens per second
    def prompt_speed(self) -> float: return (self.prompt_tokens - self.known_tokens) / self.prompt_seconds if self.prompt_seconds > 0 else 0.0
    def speed(self) -> float: return (self.tokens - 1) / self.seconds if self.seconds > 0 and self.tokens > 1 else 0.0
    def __str__(self) -> str:
        known = f" ({self.known_tokens} known)" if self.known_tokens > 0 else ""
        guess = f", {self.right} of {self.guessed} guesses right" if self.guessed > 0 else ""
        return f"prompt {self.prompt_tokens} tokens{known} in {self.prompt_seconds:.2f} s, {self.prompt_speed():.1f}/s; answer {self.tokens} tokens in {self.seconds:.2f} s, {self.speed():.1f}/s{guess}"

class LLM:
    name: str
    tokenizer: Tokenizer
    model: Model
    stats: Stats
    # So many tokens are guessed ahead at most. That changes the speed, but never the text; 0 switches it off.
    guess: int = 8
    def __repr__(self) -> str: return f"LLM({self.name!r}, {self.model})"

    # Continues the text and gives the new text in pieces, as it comes. Stops after max_tokens tokens, at the end of the context, when the
    # model says that it has finished, or before the first of the texts in `stop`. A prompt longer than the context raises ValueError.
    def generate(self, prompt: str, max_tokens: int = 256, temperature: float = 0.0, top_k: int = 64, top_p: float = 0.95, min_p: float = 0.0, seed: int? = None, stop: list[str] = []) -> Iterator[str]:
        return self.generate_ids(self.tokenizer.encode(prompt), max_tokens, Sampler(temperature, top_k, top_p, min_p, seed), stop)
    # The same for a text that is tokens already
    def generate_ids(self, ids: list[int], max_tokens: int, sampler: Sampler, stop: list[str] = []) -> Iterator[str]:
        self._check(ids)
        return _until(self._pieces(ids, max_tokens, sampler), [s for s in stop if s])
    def _pieces(self, ids: list[int], max_tokens: int, sampler: Sampler) -> Iterator[str]:
        out = self.tokenizer.stream()
        for i in self.tokens(ids, max_tokens, sampler):
            s = out.push(i)
            if s: yield s
        s = out.finish()
        if s: yield s
    def _check(self, ids: list[int]):
        if not ids: raise ValueError("the prompt is empty")
        if len(ids) >= self.model.context: raise ValueError(f"the prompt has {len(ids)} tokens, the context only {self.model.context}: load the model with a larger one")

    # The numbers of the new tokens, without the one that ends the text
    def tokens(self, prompt: list[int], max_tokens: int, sampler: Sampler) -> Iterator[int]:
        self._check(prompt)
        m, st, ids, n = self.model, Stats(self.stats.load_seconds), prompt[:], self.model.vocab
        self.stats = st
        if max_tokens < 1: return
        begin = time.perf_counter()
        st.prompt_tokens, st.known_tokens = len(ids), m.known(ids)
        token = sampler.pick(m.feed(ids), 0, n)
        st.prompt_seconds, st.tokens = time.perf_counter() - begin, 1
        if self.tokenizer.is_end(token): return
        yield token
        ids.append(token)
        row = 0
        while st.tokens < max_tokens and len(ids) < m.context:
            begin = time.perf_counter()
            guesses = self._guess(ids, row, min(self.guess, max_tokens - st.tokens - 1, m.context - len(ids)))
            scores = m.feed(ids + guesses, 1 + len(guesses))
            st.guessed += len(guesses)
            new: list[int] = []
            for k in range(1 + len(guesses)):
                new.append(sampler.pick(scores, k * n, n))
                row = k
                if self.tokenizer.is_end(new[k]) or k < len(guesses) and new[k] != guesses[k]: break
                if k < len(guesses): st.right += 1
            st.seconds += time.perf_counter() - begin
            st.tokens += len(new)
            for token in new:
                if self.tokenizer.is_end(token): return
                ids.append(token)
                yield token
    # What may come after ids: the network that some models bring for this knows it best. Without one, a text that repeats itself is
    # continued as it went on the last time; the longer it has been repeating itself, the more tokens are guessed.
    def _guess(self, ids: list[int], row: int, most: int) -> list[int]:
        if most < 1: return []
        if self.model.drafter is not None: return self.model.draft(ids, row, most)
        n = len(ids)
        if n < 8: return []
        a, b, c, d = ids[n - 4], ids[n - 3], ids[n - 2], ids[n - 1]
        for i in range(n - 2, 2, -1):
            if ids[i] == d and ids[i - 1] == c and ids[i - 2] == b and ids[i - 3] == a:
                same = 4
                while same < 6 and i >= same and ids[i - same] == ids[n - 1 - same]: same += 1
                return ids[i + 1:i + 1 + min(most, 2 * same - 4)]
        return []

    # A conversation. The options are those of generate(). With think=True, Gemma 4 thinks before it answers; its thoughts are in
    # chat.thoughts, not in the answer.
    def chat(self, system: str = "", max_tokens: int = 1024, temperature: float = 0.0, top_k: int = 64, top_p: float = 0.95, min_p: float = 0.0, seed: int? = None, stop: list[str] = [], think: bool = False) -> Chat:
        if self.tokenizer.chat_format == "": raise ValueError(f"{self.name} has no known format for chats")
        return Chat(self, [("system", system)] if system else [], Sampler(temperature, top_k, top_p, min_p, seed), max_tokens, stop, think)

class Chat:
    llm: LLM
    messages: list[(str, str)]      # role ("system", "user" or "assistant") and text; may be changed between two questions
    sampler: Sampler
    max_tokens: int
    stop: list[str]
    think: bool
    thoughts: str = ""              # of the last answer
    _answer: list[str] = []
    _open: bool = False
    def __repr__(self) -> str: return f"Chat({self.llm.name!r}, {len(self.messages)} messages)"
    # The answer in pieces, as they come. When the conversation becomes too long for the context, the model forgets its oldest messages.
    # An answer that is not read to its end stays in the conversation as far as it was read.
    def send(self, text: str) -> Iterator[str]:
        self._close()
        self.messages.append(("user", text))
        try: ids = self._prompt()
        except ValueError as e:
            self.messages.pop()
            raise e
        self._answer, self._open, self.thoughts = [], True, ""
        return self._run(_until(self._pieces(ids), [s for s in self.stop if s]))
    def ask(self, text: str) -> str: return "".join(list(self.send(text))).strip()
    def _run(self, pieces: Iterator[str]) -> Iterator[str]:
        mine = self._answer
        for s in pieces:
            mine.append(s)
            yield s
        if mine is self._answer: self._close()
    # Adds the last answer to the messages
    def _close(self):
        if self._open: self.messages.append(("assistant", "".join(self._answer).strip()))
        self._open = False
    # Leaves at least an eighth of the context, or max_tokens, for the answer
    def _prompt(self) -> list[int]:
        t, context = self.llm.tokenizer, self.llm.model.context
        room = context - max(1, min(self.max_tokens, context // 8))
        while True:
            ids = t.chat_prompt(self.messages, self.think)
            if len(ids) <= room: return ids
            first = 1 if self.messages[0][0] == "system" else 0
            if first + 1 >= len(self.messages): raise ValueError(f"the message has {len(ids)} tokens, there is room for {room}: load the model with a larger context")
            del self.messages[first]            # a question, and what belongs to it
            while first + 1 < len(self.messages) and self.messages[first][0] != "user": del self.messages[first]
    # The text of the answer without the thoughts in front of it
    def _pieces(self, ids: list[int]) -> Iterator[str]:
        t = self.llm.tokenizer
        begin, end, inside, out, hidden = t.token("<|channel>"), t.token("<channel|>"), False, t.stream(), t.stream()
        for i in self.llm.tokens(ids, self.max_tokens, self.sampler):
            if i == begin and i >= 0: inside = True
            elif i == end and inside: inside = False
            elif inside: self.thoughts += hidden.push(i)
            else:
                s = out.push(i)
                if s: yield s
        s = out.finish()
        if s: yield s

# The pieces up to the first of the texts in `stop`. What may be the beginning of one is held back until that is clear.
def _until(pieces: Iterator[str], stop: list[str]) -> Iterator[str]:
    held = ""
    for s in pieces:
        if not stop:
            yield s
            continue
        held += s
        cut = min([k for k in [held.find(x) for x in stop] if k >= 0], default=-1)
        if cut >= 0:
            if cut > 0: yield held[:cut]
            return
        keep = 0
        for x in stop:
            for k in range(min(len(x) - 1, len(held)), keep, -1):
                if held.endswith(x[:k]):
                    keep = k
                    break
        if keep < len(held):
            yield held[:len(held) - keep]
            held = held[len(held) - keep:]
    if held: yield held

# Loads a model: "gemma3:270m" and the like from Ollama's folder, or the path of a GGUF file. The context is the greatest number of tokens
# that prompt and answer may have together; a larger one takes more memory only when it is used. With guess=False the small network that
# belongs to some models of Ollama is left out.
def load(name: str, context: int = 4096, guess: bool = True) -> LLM:
    begin = time.perf_counter()
    with open_gguf(find_model(name)) as g:
        t, m = Tokenizer(g), Model(g, context)
    if t.size != m.vocab: raise ValueError(f"{name}: {t.size} tokens, but scores for {m.vocab}")
    if guess and m.arch == "gemma4":
        try: small = find_blob(name, "draft")
        except FileNotFoundError: small = ""
        if small:
            with open_gguf(small) as g: m.add_drafter(g)
    return LLM(name, t, m, Stats(time.perf_counter() - begin))
