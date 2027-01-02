#!/usr/bin/env node
// Tests of tools/vscode without starting VS Code. Usage: node tests/tools/vscode_test.js [path to cypra]
//  1. the JSON files and what they refer to,
//  2. the grammar, with the real TextMate engine if VS Code is installed (its files are only read; set VSCODE_APP to its
//     resources/app folder when it is somewhere unusual),
//  3. the extension itself against a stand-in for the `vscode` module and a real `cypra lsp`.
"use strict";
const fs = require("fs"), os = require("os"), path = require("path"), Module = require("module");
const ROOT = path.resolve(__dirname, "../..");
const EXT = path.join(ROOT, "tools/vscode");
const CYPRA = path.resolve(process.argv[2] || process.env.CYPRA || path.join(ROOT, "build/bin/cypra.exe"));
let failures = 0;
function check(name, ok, got) {
  console.log(`${ok ? "ok  " : "FAIL"} ${name}${ok ? "" : "\n     got: " + JSON.stringify(got)}`);
  if (!ok) failures++;
}
const read = (f) => JSON.parse(fs.readFileSync(path.join(EXT, f), "utf8"));

// ---------------------------------------------------------------------------------------- 1. JSON files
function files() {
  const p = read("package.json");
  const c = p.contributes;
  for (const f of [p.main, c.languages[0].configuration, c.grammars[0].path, c.snippets[0].path]) check(`${f} exists`, fs.existsSync(path.join(EXT, f)));
  const commands = new Set(c.commands.map((x) => x.command));
  const used = Object.values(c.menus).flat().map((x) => x.command);
  check("menus use declared commands", used.every((x) => commands.has(x)), used);
  const source = fs.readFileSync(path.join(EXT, "extension.js"), "utf8");
  check("every command is registered", [...commands].every((x) => source.includes(`registerCommand("${x}"`)), [...commands]);
  const settings = Object.keys(c.configuration.properties).map((k) => k.replace("cypra.", ""));
  const asked = [...source.matchAll(/setting\("(\w+)"\)/g)].map((m) => m[1]);
  check("settings are declared", asked.every((s) => settings.includes(s)), asked);
  const l = read("language-configuration.json");
  const word = new RegExp(l.wordPattern.pattern, l.wordPattern.flags);
  check("words may use any script", "عدد".match(word)[0] === "عدد" && "a.b".match(word)[0] === "a", word.source);
  const inc = new RegExp(l.indentationRules.increaseIndentPattern), dec = new RegExp(l.indentationRules.decreaseIndentPattern);
  check("indentation", inc.test("    def f(x):") && inc.test("if x:  # y") && !inc.test("if x: return") && !inc.test("x = {") && dec.test("  else:") && !dec.test("x = 1"));
  l.onEnterRules.forEach((r) => new RegExp(r.beforeText));
  new RegExp(l.folding.markers.start);
  const pm = new RegExp(c.problemMatchers[0].pattern.regexp).exec("dir/a b.cyp:3:7: error: 'x' is not defined");
  check("problem matcher", pm && pm[1] === "dir/a b.cyp" && pm[2] === "3" && pm[5] === "'x' is not defined", pm);
  const snippets = read("snippets/cypra.json");
  const bad = Object.entries(snippets).filter(([, s]) => !s.prefix || !s.body || !s.description);
  check(`${Object.keys(snippets).length} snippets`, bad.length === 0, bad);
  // placeholders replaced by their defaults must give correct Cypra; collected for the formatter below
  const plain = (b) => {
    let t = [].concat(b).join("\n").replace(/\t/g, "    ");
    for (let i = 0; i < 5; i++) t = t.replace(/\$\{\d+:((?:[^{}$\\]|\\.)*)\}/g, "$1");
    return t.replace(/\$\{\d+\}|\$\d+/g, "") + "\n";
  };
  return Object.entries(snippets).map(([n, s]) => [n, plain(s.body)]);
}

// ---------------------------------------------------------------------------------------- 2. the grammar
function appFolder() {
  const found = [];
  if (process.env.VSCODE_APP) found.push(process.env.VSCODE_APP);
  const bases = [
    process.env.LOCALAPPDATA && path.join(process.env.LOCALAPPDATA, "Programs/Microsoft VS Code"),
    "C:/Program Files/Microsoft VS Code", "/usr/share/code", "/Applications/Visual Studio Code.app/Contents",
  ].filter(Boolean);
  for (const b of bases) {
    const subs = fs.existsSync(b) ? fs.readdirSync(b).map((d) => path.join(b, d)) : [];
    for (const d of [b, ...subs]) for (const r of ["resources/app", "Resources/app"]) found.push(path.join(d, r));
  }
  return found.find((d) => fs.existsSync(path.join(d, "node_modules.asar")) || fs.existsSync(path.join(d, "node_modules/vscode-textmate")));
}

/** Files of VS Code's node_modules, which may be packed in an asar archive. */
function moduleFile(app, name) {
  const plain = path.join(app, "node_modules", name);
  if (fs.existsSync(plain)) return fs.readFileSync(plain);
  const loose = path.join(app, "node_modules.asar.unpacked", name);
  if (fs.existsSync(loose)) return fs.readFileSync(loose);
  const fd = fs.openSync(path.join(app, "node_modules.asar"), "r");
  const head = Buffer.alloc(16);
  fs.readSync(fd, head, 0, 16, 0);
  const json = Buffer.alloc(head.readUInt32LE(12));
  fs.readSync(fd, json, 0, json.length, 16);
  let node = JSON.parse(json.toString("utf8"));
  for (const part of name.split("/")) node = node.files[part];
  const data = Buffer.alloc(node.size);
  fs.readSync(fd, data, 0, node.size, 8 + head.readUInt32LE(4) + Number(node.offset));
  fs.closeSync(fd);
  return data;
}

async function grammar() {
  const app = appFolder();
  if (!app) {
    console.log("skip the grammar: VS Code was not found");
    return;
  }
  const load = (name) => {
    const m = new Module(name);
    m._compile(moduleFile(app, name).toString("utf8"), name);
    return m.exports;
  };
  const tm = load("vscode-textmate/release/main.js"), onig = load("vscode-oniguruma/release/main.js");
  await onig.loadWASM(moduleFile(app, "vscode-oniguruma/release/onig.wasm"));
  const registry = new tm.Registry({
    onigLib: Promise.resolve({ createOnigScanner: (p) => new onig.OnigScanner(p), createOnigString: (s) => new onig.OnigString(s) }),
    loadGrammar: async () => tm.parseRawGrammar(fs.readFileSync(path.join(EXT, "syntaxes/cypra.tmLanguage.json"), "utf8"), "cypra.json"),
  });
  const g = await registry.loadGrammar("source.cypra");
  const tokens = (text) => {
    let stack = tm.INITIAL;
    return text.split("\n").map((line) => {
      const r = g.tokenizeLine(line, stack);
      stack = r.ruleStack;
      return r.tokens.map((t) => ({ text: line.slice(t.startIndex, t.endIndex), scopes: t.scopes }));
    });
  };
  /** Checks that a piece of the last line has (or, with '!', lacks) a scope. */
  const scope = (text, piece, ...want) => {
    const lines = tokens(text);
    const t = lines[lines.length - 1].find((x) => x.text === piece || x.text.trim() === piece);
    const has = (w) => t.scopes.some((s) => s.startsWith(w));
    check(`${piece}  in  ${text.split("\n").pop()}`, t && want.every((w) => (w[0] === "!" ? !has(w.slice(1)) : has(w))), t ? t.scopes : lines[lines.length - 1].map((x) => x.text));
  };
  scope("def area(w: int, h=1) -> float:", "def", "storage.type.function");
  scope("def area(w: int, h=1) -> float:", "area", "entity.name.function");
  scope("def area(w: int, h=1) -> float:", "w", "variable.parameter");
  scope("def area(w: int, h=1) -> float:", "int", "support.type");
  scope("def area(w: int, h=1) -> float:", "h", "variable.parameter");
  scope("def area(w: int, h=1) -> float:", "1", "constant.numeric.integer");
  scope("def area(w: int, h=1) -> float:", "->", "keyword.operator.arrow");
  scope("def area(w: int, h=1) -> float:", "float", "support.type", "!meta.function");
  scope("def f(a: dict[str, int] = {}, b: int?):", "b", "variable.parameter");
  scope("def f[T](x: T): return x", "return", "keyword.control.flow", "!meta.function");
  scope("def f(\n    a: int,\n    b: str):", "b", "variable.parameter");
  scope("def f(a): pass\nx = 1", "x", "variable.other", "!meta.function");
  scope("    def جمع(self, س: int):", "جمع", "entity.name.function");
  scope("    def جمع(self, س: int):", "س", "variable.parameter");
  scope("عدد = 5", "عدد", "variable.other");
  scope("struct Vec2:", "struct", "storage.type.class");
  scope("struct Vec2:", "Vec2", "entity.name.type.class");
  scope("enum Color: Red, Green", "Green", "entity.name.type");
  scope("struct = 5", "struct", "variable.other");
  scope("type Grid = list[list[int]]", "type", "storage.type.alias");
  scope("print(type(x))", "type", "support.function.builtin");
  scope("match e:", "match", "keyword.control.match");
  scope("match = 3", "match", "variable.other");
  scope("x = match(a)", "match", "entity.name.function.call");
  scope("    case Expr.Num(v): return v", "case", "keyword.control.case");
  scope("    case Expr.Num(v): return v", "Num", "entity.name.function.member");
  scope("test \"adds\":", "test", "keyword.control.test");
  scope("extern \"sqlite3.h\" link \"sqlite3\" def v() -> cstr", "extern", "storage.modifier.extern");
  scope("extern \"sqlite3.h\" link \"sqlite3\" def v() -> cstr", "link", "storage.modifier.link");
  scope("extern \"sqlite3.h\" link \"sqlite3\" def v() -> cstr", "v", "entity.name.function");
  scope("extern def f(a: ptr) -> int threadsafe changes a", "threadsafe", "storage.modifier.threadsafe");
  scope("extern def f(a: ptr) -> int threadsafe changes a", "changes", "storage.modifier.changes");
  scope("extern def f(a: ptr) threadsafe", "threadsafe", "storage.modifier.threadsafe");
  scope("parallel for i in range(n):", "parallel", "keyword.control.parallel");
  scope("xs = parallel [f(x) for x in ys]", "parallel", "keyword.control.parallel");
  scope("parallel = 1", "parallel", "variable.other");
  scope("t = spawn work(1)", "spawn", "keyword.control.spawn");
  scope("@staticmethod", "staticmethod", "entity.name.function.decorator");
  scope("from geometry.plane import area as size", "geometry.plane", "entity.name.namespace");
  scope("from geometry.plane import area as size", "as", "keyword.control.flow");
  scope("import math", "math", "entity.name.namespace");
  scope("x = 1_000 + 0xFF_ff + 0b10 + 0o17 + 1e-9 + 3.14 + .5 + 2.", "1_000", "constant.numeric.integer");
  scope("x = 1_000 + 0xFF_ff + 0b10 + 0o17 + 1e-9 + 3.14 + .5 + 2.", "0xFF_ff", "constant.numeric.hex");
  scope("x = 1_000 + 0xFF_ff + 0b10 + 0o17 + 1e-9 + 3.14 + .5 + 2.", "1e-9", "constant.numeric.float");
  scope("x = 1_000 + 0xFF_ff + 0b10 + 0o17 + 1e-9 + 3.14 + .5 + 2.", ".5", "constant.numeric.float");
  scope("x = 1_000 + 0xFF_ff + 0b10 + 0o17 + 1e-9 + 3.14 + .5 + 2.", "2.", "constant.numeric.float");
  scope("a1 = b2", "b2", "variable.other");
  scope("x = 5  # note TODO", "TODO", "comment.line", "keyword.codetag");
  scope("x = \"a # b\"", "a # b", "string.quoted", "!comment");
  scope("x = 'it\\'s' + y", "\\'", "constant.character.escape");
  scope("x = 'it\\'s' + y", "y", "variable.other", "!string");
  scope("x = r\"\\d\" + y", "y", "variable.other", "!string");
  scope("x = \"open\ny = 1", "y", "variable.other", "!string");
  scope("s = \"\"\"a\n\"b\" # c\n\"\"\" + z", "z", "variable.other", "!string");
  scope("s = f\"a {name!r:>{w}} b {{c}} {x + 1}\"", "name", "variable.other", "string.interpolated", "meta.embedded");
  scope("s = f\"a {name!r:>{w}} b {{c}} {x + 1}\"", "!r", "storage.type.conversion");
  scope("s = f\"a {name!r:>{w}} b {{c}} {x + 1}\"", ">", "constant.other.format");
  scope("s = f\"a {name!r:>{w}} b {{c}} {x + 1}\"", "w", "variable.other", "constant.other.format");
  scope("s = f\"a {name!r:>{w}} b {{c}} {x + 1}\"", "{{", "constant.character.escape");
  scope("s = f\"a {name!r:>{w}} b {{c}} {x + 1}\"", "c", "string.interpolated", "!meta.embedded");
  scope("s = f\"a {name!r:>{w}} b {{c}} {x + 1}\"", "1", "constant.numeric.integer");
  scope("s = f\"{d['k']} {f(a, {'x': 1}['x'])} {v=}\" + q", "k", "string.quoted.single", "meta.embedded");
  scope("f\"{v=}\"", "=", "keyword.operator.debug");
  scope("s = f\"{d['k']} {f(a, {'x': 1}['x'])} {v=}\" + q", "q", "variable.other", "!string");
  scope("s = f\"{d[\"k\"]}\" + q", "q", "variable.other", "!string");
  scope("s = f\"{x if y else z}\"", "if", "keyword.control.flow");
  scope("s = f\"{x", "x", "meta.embedded");
  scope("s = f\"{x\ny = 1", "y", "variable.other", "!string");
  scope("s = f\"\"\"{\n  x}\n\"\"\"\ny", "y", "variable.other", "!string");
  scope("print(self.name.upper(), len(x))", "self", "variable.language.self");
  scope("print(self.name.upper(), len(x))", "name", "variable.other.property");
  scope("print(self.name.upper(), len(x))", "upper", "entity.name.function.member");
  scope("print(self.name.upper(), len(x))", "len", "support.function.builtin");
  scope("d = Dog(\"Rex\")", "Dog", "entity.name.type.class");
  scope("n: Node? = None", "?", "keyword.operator.optional");
  scope("v = a?.b ?? c!", "?.", "punctuation.accessor");
  scope("v = a?.b ?? c!", "??", "keyword.operator.optional");
  scope("v = a?.b ?? c!", "!", "keyword.operator.optional");
  scope("ok = a != b and not c", "!=", "keyword.operator.comparison");
  scope("ok = a != b and not c", "and", "keyword.operator.logical");
  scope("x +%= 2 ** 3", "+%=", "keyword.operator.assignment");
  scope("information = important", "important", "variable.other", "!keyword");
  scope("f = lambda a, b=1: a", "lambda", "storage.type.function.lambda");

  // Whole files: every line must be tokenised quickly, and no string may swallow the rest of a file.
  const all = [];
  const walk = (d) => fs.existsSync(d) && fs.readdirSync(d, { withFileTypes: true }).forEach((e) => (e.isDirectory() ? walk(path.join(d, e.name)) : e.name.endsWith(".cyp") && all.push(path.join(d, e.name))));
  ["std", "tests/lang", "examples", "bench"].forEach((d) => walk(path.join(ROOT, d)));
  let lines = 0;
  const t0 = Date.now();
  const open = [], illegal = [];
  for (const f of all) {
    const text = fs.readFileSync(f, "utf8").trimEnd() + "\nend_of_file";
    const t = tokens(text);
    lines += t.length;
    if (!t[t.length - 1].some((x) => x.text === "end_of_file" && x.scopes.length === 2)) open.push(path.relative(ROOT, f));
    t.forEach((l, i) => l.forEach((x) => x.scopes.some((s) => s.startsWith("invalid")) && illegal.push(`${path.relative(ROOT, f)}:${i + 1} ${x.text}`)));
  }
  check(`${all.length} files, ${lines} lines in ${Date.now() - t0} ms, nothing left open`, open.length === 0, open);
  check("nothing marked as invalid in them", illegal.length === 0, illegal.slice(0, 10));
}

// ---------------------------------------------------------------------------------------- 3. the extension
function fakeVscode(document) {
  const providers = {}, commands = {}, events = {}, diagnostics = new Map(), executed = [], messages = [];
  const event = (name) => (f) => ((events[name] = events[name] || []).push(f), { dispose() {} });
  const cls = (...names) => class { constructor(...a) { names.forEach((n, i) => (this[n] = a[i])); } };
  class Position { constructor(l, c) { this.line = l; this.character = c; } }
  class Range { constructor(a, b, c, d) { this.start = new Position(a, b); this.end = new Position(c, d); } }
  class Uri {
    constructor(s) { this.s = s; }
    static parse(s) { return new Uri(s); }
    static file(p) { return new Uri(require("url").pathToFileURL(p).href); }
    toString() { return this.s; }
    get scheme() { return this.s.split(":")[0]; }
    get fsPath() { return require("url").fileURLToPath(this.s); }
  }
  class EventEmitter { constructor() { this.event = () => ({ dispose() {} }); } fire() {} }
  const register = (name) => (selector, provider) => ((providers[name] = provider), { dispose() {} });
  const languages = { createDiagnosticCollection: () => ({ set: (u, d) => diagnostics.set(u.toString(), d), delete: (u) => diagnostics.delete(u.toString()), clear: () => diagnostics.clear(), dispose() {} }) };
  for (const n of ["Hover", "Definition", "Reference", "DocumentHighlight", "DocumentSymbol", "CompletionItem", "SignatureHelp", "DocumentFormattingEdit", "InlayHints"]) languages[`register${n}Provider`] = register(n);
  const config = { path: CYPRA, inlayHints: true, runArguments: ["a b"] };
  const answers = [], opened = [];                                         // what the user picks in a message; pages opened in the browser
  const vscode = {
    languages, Position, Range, Uri, EventEmitter,
    Hover: cls("contents", "range"), Location: cls("uri", "range"), Diagnostic: cls("range", "message", "severity"), DiagnosticRelatedInformation: cls("location", "message"),
    DocumentSymbol: cls("name", "detail", "kind", "range", "selectionRange"), DocumentHighlight: cls("range"), CompletionItem: cls("label", "kind"), SignatureHelp: cls(),
    SignatureInformation: cls("label", "documentation"), ParameterInformation: cls("label"), TextEdit: cls("range", "newText"), InlayHint: cls("position", "label", "kind"),
    MarkdownString: cls("value"), Task: cls("definition", "scope", "name", "source", "execution", "problemMatchers"), ProcessExecution: cls("process", "args", "options"),
    DiagnosticSeverity: { Error: 0 }, InlayHintKind: { Type: 1 }, TaskScope: { Global: 1, Workspace: 2 }, TaskGroup: { Test: "test" }, TaskRevealKind: { Always: 1 },
    window: {
      createOutputChannel: () => ({ append: (t) => messages.push(t), appendLine: (t) => messages.push(t), dispose() {} }), activeTextEditor: { document },
      showErrorMessage: async (m, ...buttons) => (messages.push(m), buttons.includes(answers[0]) ? answers.shift() : undefined), showWarningMessage: async (m) => void messages.push(m),
    },
    workspace: {
      isTrusted: true, workspaceFolders: undefined, textDocuments: [document], getWorkspaceFolder: () => undefined, getConfiguration: () => ({ get: (k) => config[k] }),
      onDidOpenTextDocument: event("open"), onDidChangeTextDocument: event("change"), onDidSaveTextDocument: event("save"), onDidCloseTextDocument: event("close"),
      onDidChangeConfiguration: event("config"), onDidGrantWorkspaceTrust: event("trust"),
    },
    env: { openExternal: async (u) => void opened.push(u.toString()) },
    commands: { registerCommand: (n, f) => ((commands[n] = f), { dispose() {} }), executeCommand: async () => {} },
    tasks: { registerTaskProvider: () => ({ dispose() {} }), executeTask: async (t) => void executed.push(t) },
  };
  return { vscode, providers, commands, events, diagnostics, executed, messages, config, answers, opened };
}

async function extension(snippets) {
  if (!fs.existsSync(CYPRA)) {
    console.log(`skip the extension: ${CYPRA} was not found`);
    return;
  }
  if (!process.env.CYPRA_STD) process.env.CYPRA_STD = path.join(ROOT, "std");
  const dir = fs.mkdtempSync(path.join(os.tmpdir(), "cypra vscode "));
  const file = path.join(dir, "main.cyp");
  let text = "def add(a, b):\n    return a+b\nx = add(1, 2)\nprint(x, y)\n";
  fs.writeFileSync(file, text);
  const env = fakeVscode(undefined);
  const { vscode, providers, commands, events, diagnostics, executed, messages, config, answers, opened } = env;
  const document = { languageId: "cypra", uri: vscode.Uri.file(file), version: 1, isDirty: false, getText: () => text };
  vscode.workspace.textDocuments = [document];
  vscode.window.activeTextEditor.document = document;
  const real = Module._load;
  Module._load = (name, ...rest) => (name === "vscode" ? vscode : real(name, ...rest));
  const ext = require(path.join(EXT, "extension.js"));
  const context = { subscriptions: [] };
  ext.activate(context);
  const until = async (f, what) => {
    for (let i = 0; i < 1200; i++) {
      const r = f();
      if (r) return r;
      await new Promise((r) => setTimeout(r, 50));
    }
    throw new Error(`timeout: ${what}; ${messages.join("|")}`);
  };
  const key = document.uri.toString();
  const token = { isCancellationRequested: false };
  const d = await until(() => diagnostics.get(key), "diagnostics");
  check("a diagnostic arrives", d.length === 1 && d[0].message.includes("'y' is not defined") && d[0].range.start.line === 3 && d[0].range.start.character === 9, d);
  const h = await providers.Hover.provideHover(document, new vscode.Position(2, 5), token);
  check("hover", h && h.contents.value.includes("def add(a: int, b: int) -> int"), h);
  const def = await providers.Definition.provideDefinition(document, new vscode.Position(2, 5), token);
  check("definition", def && def.uri.toString().toLowerCase().replace("%3a", ":") === key.toLowerCase().replace("%3a", ":") && def.range.start.line === 0, def);
  const hints = await providers.InlayHints.provideInlayHints(document, new vscode.Range(0, 0, 9, 0), token);
  check("inlay hints", hints.some((x) => x.label === ": int" && x.position.line === 2), hints);
  const change = (range, t, now) => {
    text = now;
    document.version++;
    events.change.forEach((f) => f({ document, contentChanges: [{ range, text: t }] }));
  };
  change(new vscode.Range(3, 9, 3, 10), "x.", "def add(a, b):\n    return a+b\nx = add(1, 2)\nprint(x, x.)\n");
  const items = await providers.CompletionItem.provideCompletionItems(document, new vscode.Position(3, 11), token);
  check("completion", items && items.some((i) => i.label === "bit_length"), items && items.map((i) => i.label));
  change(new vscode.Range(3, 10, 3, 11), "", "def add(a, b):\n    return a+b\nx = add(1, 2)\nprint(x, x)\n");
  await until(() => diagnostics.get(key).length === 0, "the diagnostic goes away");
  check("the diagnostic goes away", true);
  const edits = await providers.DocumentFormattingEdit.provideDocumentFormattingEdits(document, {}, token);
  check("formatting", edits.length === 1 && edits[0].newText === "    return a + b\n", edits);
  const sig = await providers.SignatureHelp.provideSignatureHelp(document, new vscode.Position(2, 11), token);
  check("signature help", sig && sig.signatures[0].parameters.length === 2 && sig.activeParameter === 1, sig);
  const sym = await providers.DocumentSymbol.provideDocumentSymbols(document, token);
  check("symbols", sym.map((s) => s.name).join() === "add,x", sym);
  await commands["cypra.run"](document.uri);
  await commands["cypra.test"]();
  check("run and test", executed.length === 2 && executed[0].execution.args.join("|") === `run|${file}|a b` && executed[1].execution.args[0] === "test" && executed[0].execution.process === CYPRA, executed);
  // snippets must be formatted Cypra
  for (const [name, t] of snippets) {
    if (name === "Try" || name === "With open") continue; // use names that are not defined
    text = t;
    document.version++;
    events.change.forEach((f) => f({ document, contentChanges: [{ range: new vscode.Range(0, 0, 999, 0), text: t }] }));
    const e = await providers.DocumentFormattingEdit.provideDocumentFormattingEdits(document, {}, token);
    check(`snippet ${name}`, Array.isArray(e) && e.length === 0, e === undefined ? "does not parse: " + t : e);
  }
  diagnostics.clear();
  await commands["cypra.restart"]();
  await until(() => diagnostics.get(key), "diagnostics after a restart");
  check("restart", true);
  await ext.deactivate();
  config.path = path.join(dir, "nothing");
  answers.push("How to Install");
  await commands["cypra.restart"]();
  check("a missing program is reported", messages.some((m) => m.includes("Cannot start")), messages);
  check("the message shows the way to install it", opened.join() === "https://github.com/6bjjjj/cypra#install", opened);

  // Cypra was installed after VS Code was started: it is not in the PATH that VS Code knows, but where install.ps1 and install.sh put it
  const windows = process.platform === "win32", before = { ...process.env };
  for (const k of Object.keys(process.env)) if (/^(path|cypra_install_dir)$/i.test(k)) delete process.env[k];
  const inPath = path.join(dir, "in path"), home = path.join(dir, "home"), exe = windows ? "cypra.exe" : "cypra";
  const installed = windows ? path.join(home, "Programs", "Cypra") : path.join(home, ".local/bin");
  Object.assign(process.env, { PATH: [`${path.relative(process.cwd(), dir) || "."}`, inPath].join(path.delimiter), LOCALAPPDATA: home, HOME: home });
  const runs = async () => (await commands["cypra.run"](document.uri), executed.pop().execution.process);
  config.path = "cypra";
  executed.length = 0;
  fs.copyFileSync(CYPRA, path.join(dir, exe));                             // a relative folder in PATH and the opened folder do not count
  messages.length = 0;
  await commands["cypra.run"](document.uri);
  await commands["cypra.restart"]();
  check("nowhere: nothing is started", executed.length === 0 && messages.filter((m) => m.includes("Cannot start 'cypra'")).length === 2, [executed, messages]);
  fs.mkdirSync(installed, { recursive: true });
  fs.copyFileSync(CYPRA, path.join(installed, exe));
  check("found where the installer puts it", (await runs()) === path.join(installed, exe), await runs());
  diagnostics.clear();
  await commands["cypra.restart"]();
  await until(() => diagnostics.get(key), "diagnostics from the installed program");
  check("its language server starts", true);
  await ext.deactivate();
  fs.mkdirSync(inPath);
  fs.copyFileSync(CYPRA, path.join(inPath, exe));
  check("PATH comes first", (await runs()) === path.join(inPath, exe), await runs());
  config.path = CYPRA;
  check("the setting comes before both", (await runs()) === CYPRA, await runs());
  for (const k of Object.keys(process.env)) if (!(k in before)) delete process.env[k];
  Object.assign(process.env, before);
  Module._load = real;
  fs.rmSync(dir, { recursive: true, force: true });
}

(async () => {
  const snippets = files();
  await grammar();
  await extension(snippets);
  console.log(`${failures} failure(s)`);
  process.exit(failures ? 1 : 0);
})().catch((e) => {
  console.log("FAIL " + e.stack);
  process.exit(1);
});
