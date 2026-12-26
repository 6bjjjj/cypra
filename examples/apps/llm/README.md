# llm: a language model on the command line and over HTTP

Runs Gemma 3 and Gemma 4 from the files that Ollama has downloaded (`ollama pull gemma4:e2b`), or from any GGUF file of these
models. Reading the file, the tokenizer, the network and the sampling are Cypra; the inner loops of the matrix products are C with
vector instructions in `std/simd.h`. Ollama itself is not needed to run a model, only to get one.

```
cypra run chat.cyp ask gemma3:270m "Give me three names for a cat."
cypra run chat.cyp chat gemma4:e2b --system "Answer in one sentence."
cypra run chat.cyp ask gemma4:e2b "What is 17 times 19?" --think --stats
cypra run chat.cyp bench gemma4:e2b
cypra run chat.cyp serve gemma4:e2b 11500
```

| Option | |
|---|---|
| `--context 4096` | tokens for question and answer together; a larger one takes more memory only when it is used |
| `--max-tokens 1024` | length of an answer |
| `--temperature 0` | 0 always takes the best token; 1 is what the models were made for |
| `--seed 7` | makes the choices of a temperature repeatable |
| `--system TEXT` | instructions for the whole conversation |
| `--think` | Gemma 4 thinks before it answers (the thoughts are not shown) |
| `--no-guess` | do not guess tokens ahead: slower, the same text |
| `--stats` | tokens per second, on standard error |

`cypra build chat.cyp` makes one executable without dependencies.

## In a program

```python
import llm
m = llm.load("gemma4:e2b", context=4096)
for piece in m.generate("The capital of France is", max_tokens=20): print(piece, end="")
chat = m.chat(system="Answer in one sentence.")
for piece in chat.send("Why is the sky blue?"): print(piece, end="")
print(chat.ask("And at sunset?"))
print(m.stats)
```

`generate` continues a text as it is, `chat` writes the turns the way the model expects them. More in `std/llm.cyp`.

## The server

`serve` answers two of the requests of Ollama, on this computer only:

```
curl http://127.0.0.1:11500/api/generate -d '{"prompt": "Name three colors.", "options": {"num_predict": 40}}'
curl http://127.0.0.1:11500/api/chat -d '{"messages": [{"role": "user", "content": "Hello"}]}'
```

Known are `prompt`, `system`, `raw`, `messages`, `think`, and in `options` `num_predict`, `temperature`, `top_k`, `top_p`, `min_p`,
`seed` and `stop`. Each request gets one JSON object with the whole answer: the module `http` cannot send a response in parts yet, so
there is no streaming. Requests are answered one after the other. A beginning that the model has just computed, such as the earlier
turns of the same conversation, is not computed again.

## How exact is it?

The network was compared with two independent programs, llama.cpp and one in numpy, with weights and vectors as 32-bit floats
(`Model(..., exact=True)`). After every layer the numbers agree with numpy to about five digits. In 419 steps of 12 texts the best token was
always the one of llama.cpp, and the logarithms of the probabilities differ by 0.004 to 0.012.

In normal use the vectors are rounded to 8 bits before a product, as llama.cpp does with these files. That moves the same logarithms by
0.2 to 0.6 for Gemma 3 and 0.5 to 1.2 for Gemma 4; for llama.cpp it is 0.2 to 0.6 and, on the two texts tried, 0.5 to 0.6. So where two tokens
are almost equally good, the text can go another way than Ollama's.

## Speed and memory

Measured with `chat.cyp bench` on a Ryzen AI 9 HX 370 (12 cores) that other programs kept 25 to 100 % busy all the time: the slowest
and the fastest of several runs, in tokens per second. Ollama 0.40 ran on the processor only, between these runs.

| | gemma3:270m | Ollama | gemma4:e2b | Ollama |
|---|---|---|---|---|
| prompt of 1000 tokens | 1110 to 2520 | 855 to 980 | 330 to 760 | 350 to 470 |
| answer, one token after the other | 53 to 127 | 41 to 66 | 10 to 25 | |
| answer, with guesses | 52 to 129 | | 24 to 62 | 16 to 26 |
| start | 0.2 to 1 s | | 1.7 to 4.4 s | |
| memory at most | 0.6 GB | | 3.9 GB | |

*Guesses*: Gemma 4 comes with a small network that guesses the next tokens; Ollama uses it, too. The large network checks several
guesses in one pass, which does not take much longer than one token, because most of the time goes into reading the weights from memory. Wrong
guesses are dropped, so the text is the same with and without them. Programs and lists are guessed well, prose less. Gemma 3 has no
such network: there a text that repeats itself is guessed to go on in the same way.

`--native` makes no clear difference: the kernels choose their instructions when the program starts.

Not supported: pictures and sound, tools, the models with a mixture of experts. Of the larger models of both families none was tried.
