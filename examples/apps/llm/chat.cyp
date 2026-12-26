# Language models on the command line and over HTTP, with nothing but Cypra.
#
#   chat.cyp ask MODEL PROMPT        one answer
#   chat.cyp chat MODEL              a conversation; /help lists what can be typed
#   chat.cyp bench MODEL             start-up time and tokens per second
#   chat.cyp serve MODEL [PORT]      answers the requests /api/generate and /api/chat like Ollama, on this computer only
#
# MODEL is a name that Ollama knows, such as gemma3:270m or gemma4:e2b, or the path of a GGUF file.
import argparse, http, json, sys, time
import llm

struct Options:
    context: int
    max_tokens: int
    temperature: float
    seed: int?
    system: str
    think: bool

# ---------------------------------------------------------------- ask and chat

def show(pieces: Iterator[str]):
    for s in pieces:
        print(s, end="")
        sys.stdout.flush()
    print()

def ask(m: llm.LLM, o: Options, text: str, stats: bool):
    c = m.chat(o.system, o.max_tokens, o.temperature, seed=o.seed, think=o.think)
    show(c.send(text))
    if stats: eprint(m.stats)

HELP = """/new      begin a new conversation
/stats    tokens per second of the last answer
/system   show or, with a text behind it, set the instructions
/think    think before answering, or stop that (Gemma 4)
/quit     the end; Ctrl+C does the same"""

def talk(m: llm.LLM, o: Options):
    print(f"{m.name}, loaded in {m.stats.load_seconds:.1f} s. /help for help.")
    system = o.system
    c = m.chat(system, o.max_tokens, o.temperature, seed=o.seed, think=o.think)
    while True:
        try: text = input("> ").strip()
        except EOFError:
            print()
            break
        command, _, rest = text.partition(" ")
        if not text: continue
        if command == "/quit": break
        elif command == "/help": print(HELP)
        elif command == "/stats": print(m.stats)
        elif command == "/think":
            c.think = not c.think
            print("thinking is", "on" if c.think else "off")
        elif command == "/new" or command == "/system" and rest:
            if rest: system = rest
            c = m.chat(system, o.max_tokens, o.temperature, seed=o.seed, think=c.think)
        elif command == "/system": print(system if system else "(none)")
        elif command.startswith("/"): print("unknown, /help lists what there is")
        else:
            try: show(c.send(text))
            except ValueError as e: print("error:", e)

# ---------------------------------------------------------------- bench

STORY = "The lighthouse stood at the end of a long reef, and nobody in the village remembered who had built it. "

def bench(m: llm.LLM, o: Options):
    print(f"{m.model}")
    print(f"start          {m.stats.load_seconds:.2f} s")
    p = llm.Sampler(0.0)
    prompt = m.tokenizer.encode(STORY * 60)[:min(1000, m.model.context - 200)]
    best, total = 0.0, 0.0
    for _ in range(3):
        m.model.reset()
        for _ in m.tokens(prompt, 1, p): pass
        best, total = max(best, m.stats.prompt_speed()), total + m.stats.prompt_speed()
    print(f"prompt         {len(prompt)} tokens, {best:.1f} per second at best, {total / 3:.1f} on average")
    guess = m.guess
    for k in [0, guess] if guess > 0 else [0]:
        m.guess = k
        print("one by one    " if k == 0 else "with guesses  ", end="")
        for question in ["Why is the sky blue?", "Write a Python function that parses a CSV file and prints the sum of every column."]:
            m.model.reset()
            for _ in m.tokens(m.tokenizer.chat_prompt([("user", question)]), 128, p): pass
            print(f" {m.stats.speed():.1f}", end="")
            sys.stdout.flush()
        print(" per second (prose, program)")
    m.guess = guess

# ---------------------------------------------------------------- serve

# http.Server runs each connection on a thread of its own, and threads share no memory. The model stays on the main thread; a handler
# sends it a job through a channel and waits for the answer. So requests are answered one after the other, which is right for a model
# that uses all cores. The module http sends a response as a whole: there is one JSON object per request and no streaming.
struct Job:
    chat: bool
    body: str
    reply: Channel[http.Response]

def serve(m: llm.LLM, o: Options, port: int):
    jobs = Channel[Job](64)
    app = http.Server(port=port, max_body=4 << 20)
    def forward(chat: bool, r: http.Request) -> http.Response:
        reply = Channel[http.Response](1)
        jobs.send(Job(chat, r.text, reply))
        return reply.recv()!
    app.get("/", lambda r: http.text("The model is ready.\n"))
    app.post("/api/generate", lambda r: forward(False, r))
    app.post("/api/chat", lambda r: forward(True, r))
    print(f"{m.name} answers at {app.url}")
    sys.stdout.flush()
    t = spawn _serve(app)
    for j in jobs: j.reply.send(_answer(m, o, j))
    t.join()
def _serve(app: http.Server): app.serve_forever()

def _answer(m: llm.LLM, o: Options, j: Job) -> http.Response:
    begin = time.perf_counter()
    try: v = json.loads(j.body)
    except json.JSONDecodeError as e: return _error(f"not JSON: {e.message}")
    try:
        x = v.get("options") ?? json.loads("{}")
        temperature, max_tokens = (x.get("temperature")?.as_float()) ?? o.temperature, (x.get("num_predict")?.as_int()) ?? o.max_tokens
        sampler = llm.Sampler(temperature, (x.get("top_k")?.as_int()) ?? 64, (x.get("top_p")?.as_float()) ?? 0.95, (x.get("min_p")?.as_float()) ?? 0.0, (x.get("seed")?.as_int()) ?? o.seed)
        think = (v.get("think")?.as_bool()) ?? o.think
        system = (v.get("system")?.as_str()) ?? o.system
        messages: list[(str, str)] = [("system", system)] if system else []
        if j.chat:
            for e in v["messages"].as_list(): messages.append((e["role"].as_str(), e["content"].as_str()))
        else: messages.append(("user", v["prompt"].as_str()))
        if not j.chat and ((v.get("raw")?.as_bool()) ?? False): pieces = m.generate_ids(m.tokenizer.encode(v["prompt"].as_str()), _most(m, max_tokens), sampler, _stop(x))
        else:
            if not messages or messages[-1][0] != "user": return _error("the last message must come from the user")
            c = m.chat("", _most(m, max_tokens), stop=_stop(x), think=think)
            c.sampler, c.messages = sampler, messages[:-1]
            pieces = c.send(messages[-1][1])
        text = "".join(list(pieces))
    except (ValueError, KeyError, TypeError) as e: return _error(str(e))
    st = m.stats
    out: dict[str, json.Value] = {"model": json.of(m.name)}
    if j.chat: out["message"] = json.of({"role": "assistant", "content": text})
    else: out["response"] = json.of(text)
    out["done"] = json.of(True)
    out["total_duration"] = json.of(_ns(time.perf_counter() - begin))
    out["prompt_eval_count"] = json.of(st.prompt_tokens)
    out["prompt_eval_duration"] = json.of(_ns(st.prompt_seconds))
    out["eval_count"] = json.of(st.tokens)
    out["eval_duration"] = json.of(_ns(st.seconds))
    return http.json(json.dumps(out, ensure_ascii=False) + "\n")
def _most(m: llm.LLM, n: int) -> int: return n if n >= 0 else m.model.context
def _ns(seconds: float) -> int: return int(seconds * 1e9)
def _error(text: str) -> http.Response: return http.json(json.dumps({"error": text}) + "\n", 400)
# "stop" is a text or a list of texts
def _stop(x: json.Value) -> list[str]:
    s = x.get("stop")
    if s is None: return []
    return [s.as_str()] if s.kind() == "string" else [e.as_str() for e in s.as_list()]

def main():
    p = argparse.ArgumentParser("chat.cyp", "Gemma 3 and Gemma 4 in Cypra")
    command = p.add_argument("command", choices=["ask", "chat", "bench", "serve"])
    model = p.add_argument("model", help="gemma3:270m, gemma4:e2b ... or a GGUF file")
    text = p.add_list("text", help="the prompt of ask, the port of serve (11500)")
    context = p.add_argument("--context", type=int, default=4096, help="tokens for question and answer together")
    max_tokens = p.add_argument("--max-tokens", type=int, default=1024, help="length of an answer")
    temperature = p.add_argument("--temperature", type=float, default=0.0, help="0: always the best token, 1: as the model was made")
    seed = p.add_argument("--seed", type=int, help="makes the choices of a temperature repeatable")
    system = p.add_argument("--system", default="", help="what the model should be or do")
    think = p.add_flag("--think", help="Gemma 4: think before the answer")
    no_guess = p.add_flag("--no-guess", help="do not guess tokens ahead: slower, the same text")
    stats = p.add_flag("--stats", help="print tokens per second to standard error")
    p.parse_args()
    what, words = command.value, text.value
    if what == "ask" and not words: p.error("ask needs a prompt")
    if what == "serve" and words and not words[0].isdigit(): p.error(f"not a port: {words[0]}")
    o = Options(context.value, max_tokens.value, temperature.value, seed.get(), system.value, think.value)
    try: m = llm.load(model.value, o.context, not no_guess.value)
    except (OSError, ValueError) as e: sys.exit(f"cannot load {model.value}: {e}")
    if no_guess.value: m.guess = 0
    try:
        if what == "ask": ask(m, o, " ".join(words), stats.value)
        elif what == "chat": talk(m, o)
        elif what == "bench": bench(m, o)
        else: serve(m, o, int(words[0]) if words else 11500)
    except (OSError, ValueError) as e: sys.exit(f"error: {e}")
