// The Cypra extension: starts `cypra lsp` and connects its answers to VS Code. No dependencies.
"use strict";
const fs = require("fs");
const os = require("os");
const path = require("path");
const vscode = require("vscode");
const { Client } = require("./client");

const LANGUAGE = "cypra";
const PAGE = "https://github.com/6bjjjj/cypra#install";
/** Files the server can analyse. */
const SELECTOR = [
  { language: LANGUAGE, scheme: "file" },
  { language: LANGUAGE, scheme: "untitled" },
];

let client;
let log;
let diagnostics;
let restarts = [];
/** True while the server is up and has the open documents. */
let ready = false;

const setting = (name) => vscode.workspace.getConfiguration("cypra").get(name);

const isFile = (f) => {
  try {
    return fs.statSync(f).isFile();
  } catch {
    return false;
  }
};

/**
 * The cypra program: what the setting says, else the one in PATH, else the one where the installers put it. VS Code knows only the PATH from
 * the time when it was started. Undefined when there is none: a bare name would also be looked up in the opened folder on Windows.
 */
function program() {
  const chosen = setting("path") || "cypra";
  if (path.basename(chosen) !== chosen) return chosen;
  const windows = process.platform === "win32";
  const name = windows && !path.extname(chosen) ? chosen + ".exe" : chosen;
  const folders = (process.env.PATH || process.env.Path || "").split(path.delimiter).map((d) => d.replace(/^"|"$/g, "")).filter((d) => path.isAbsolute(d));
  if (chosen === "cypra") {
    if (process.env.CYPRA_INSTALL_DIR) folders.push(process.env.CYPRA_INSTALL_DIR);
    if (!windows) folders.push(path.join(os.homedir(), ".local/bin"));
    else if (process.env.LOCALAPPDATA) folders.push(path.join(process.env.LOCALAPPDATA, "Programs", "Cypra"));
  }
  return folders.map((d) => path.join(d, name)).find(isFile);
}

async function missing() {
  const text = `Cannot start '${program() || setting("path") || "cypra"}'. Install Cypra and choose Try Again, or set 'cypra.path' to the cypra program.`;
  const pick = await vscode.window.showErrorMessage(text, "How to Install", "Try Again", "Open Settings");
  if (pick === "How to Install") vscode.env.openExternal(vscode.Uri.parse(PAGE));
  if (pick === "Try Again") restart();
  if (pick === "Open Settings") vscode.commands.executeCommand("workbench.action.openSettings", "cypra.path");
}

function activate(context) {
  log = vscode.window.createOutputChannel("Cypra");
  diagnostics = vscode.languages.createDiagnosticCollection("cypra");
  const add = (...d) => context.subscriptions.push(...d);
  add(log, diagnostics);
  add(
    vscode.commands.registerCommand("cypra.run", (uri) => task("run", uri)),
    vscode.commands.registerCommand("cypra.test", (uri) => task("test", uri)),
    vscode.commands.registerCommand("cypra.restart", restart),
    vscode.tasks.registerTaskProvider("cypra", { provideTasks, resolveTask }),
    { dispose: () => client && client.stop() }
  );
  synchronise(add);
  provide(add);
  add(
    vscode.workspace.onDidChangeConfiguration((e) => {
      if (e.affectsConfiguration("cypra.path")) restart();
      if (e.affectsConfiguration("cypra.inlayHints")) hintsChanged.fire();
    })
  );
  if (vscode.workspace.isTrusted !== false) start();
  else add(vscode.workspace.onDidGrantWorkspaceTrust(start));
}

function deactivate() {
  ready = false;
  return client ? client.stop() : undefined;
}

// ------------------------------------------------------------------------------------------ the server

async function start() {
  const command = program();
  if (!command) return missing();
  const c = new Client(command, ["lsp"], { cwd: folder() });
  client = c;
  c.on("log", (t) => log.append(t));
  c.on("notification", (method, params) => {
    if (method === "textDocument/publishDiagnostics" && c === client) publish(params);
  });
  c.on("exit", (code, expected) => {
    if (c !== client) return;
    ready = false;
    if (expected || code === null) return;
    log.appendLine(`cypra lsp stopped with status ${code}`);
    const now = Date.now();
    restarts = restarts.filter((t) => now - t < 180000);
    if (restarts.length < 4) {
      restarts.push(now);
      start();
    } else {
      vscode.window.showErrorMessage("The Cypra language server keeps stopping. See the Cypra output for details.", "Restart").then((a) => a && restart());
    }
  });
  const root = vscode.workspace.workspaceFolders && vscode.workspace.workspaceFolders[0];
  try {
    await c.start({ processId: process.pid, rootUri: root ? root.uri.toString() : null, capabilities: {} });
  } catch (e) {
    if (c !== client) return;
    if (e.code === "ENOENT") return missing();
    log.appendLine(String(e));
    return;
  }
  ready = true;
  vscode.workspace.textDocuments.forEach(opened);
}

async function restart() {
  const old = client;
  client = undefined;
  ready = false;
  restarts = [];
  diagnostics.clear();
  if (old) await old.stop();
  await start();
}

function folder() {
  const f = vscode.workspace.workspaceFolders;
  return f && f[0] && f[0].uri.scheme === "file" ? f[0].uri.fsPath : undefined;
}

// ------------------------------------------------------------------------------------------ documents

const ours = (d) => d.languageId === LANGUAGE && (d.uri.scheme === "file" || d.uri.scheme === "untitled");
const identifier = (d) => ({ uri: d.uri.toString() });

function opened(d) {
  if (!ready || !ours(d)) return;
  client.notify("textDocument/didOpen", { textDocument: { ...identifier(d), languageId: LANGUAGE, version: d.version, text: d.getText() } });
}

function synchronise(add) {
  add(
    vscode.workspace.onDidOpenTextDocument(opened),
    vscode.workspace.onDidChangeTextDocument((e) => {
      if (!ready || !ours(e.document) || e.contentChanges.length === 0) return;
      const contentChanges = e.contentChanges.map((c) => ({ range: toRange(c.range), text: c.text }));
      client.notify("textDocument/didChange", { textDocument: { ...identifier(e.document), version: e.document.version }, contentChanges });
    }),
    vscode.workspace.onDidSaveTextDocument((d) => {
      if (ready && ours(d)) client.notify("textDocument/didSave", { textDocument: identifier(d) });
    }),
    vscode.workspace.onDidCloseTextDocument((d) => {
      if (!ready || !ours(d)) return;
      client.notify("textDocument/didClose", { textDocument: identifier(d) });
      diagnostics.delete(d.uri);
    })
  );
}

// ------------------------------------------------------------------------------------------ conversions

const toPosition = (p) => ({ line: p.line, character: p.character });
const toRange = (r) => ({ start: toPosition(r.start), end: toPosition(r.end) });
const range = (r) => new vscode.Range(r.start.line, r.start.character, r.end.line, r.end.character);
const location = (l) => new vscode.Location(vscode.Uri.parse(l.uri), range(l.range));
const at = (d, p) => ({ textDocument: identifier(d), position: toPosition(p) });

function markdown(text) {
  const m = new vscode.MarkdownString(text);
  m.isTrusted = false;
  return m;
}

function publish(params) {
  const uri = vscode.Uri.parse(params.uri);
  diagnostics.set(
    uri,
    params.diagnostics.map((d) => {
      const x = new vscode.Diagnostic(range(d.range), d.message, vscode.DiagnosticSeverity.Error);
      x.source = "cypra";
      if (d.relatedInformation && d.relatedInformation.length) {
        x.relatedInformation = d.relatedInformation.map((r) => new vscode.DiagnosticRelatedInformation(location(r.location), r.message));
      }
      return x;
    })
  );
}

function symbol(s) {
  const x = new vscode.DocumentSymbol(s.name, s.detail || "", s.kind - 1, range(s.range), range(s.selectionRange));
  x.children = (s.children || []).map(symbol);
  return x;
}

// ------------------------------------------------------------------------------------------ language features

const hintsChanged = new vscode.EventEmitter();

/** Asks the server; undefined when it is not there, fails, or the user has moved on. */
async function ask(method, params, token) {
  if (!ready) return undefined;
  try {
    const r = await client.request(method, params);
    return token && token.isCancellationRequested ? undefined : r === null ? undefined : r;
  } catch (e) {
    log.appendLine(`${method}: ${e.message}`);
    return undefined;
  }
}

function provide(add) {
  const l = vscode.languages;
  add(
    l.registerHoverProvider(SELECTOR, {
      async provideHover(d, p, t) {
        const r = await ask("textDocument/hover", at(d, p), t);
        return r && new vscode.Hover(markdown(r.contents.value), r.range && range(r.range));
      },
    }),
    l.registerDefinitionProvider(SELECTOR, {
      async provideDefinition(d, p, t) {
        const r = await ask("textDocument/definition", at(d, p), t);
        return r && location(r);
      },
    }),
    l.registerReferenceProvider(SELECTOR, {
      async provideReferences(d, p, context, t) {
        const r = await ask("textDocument/references", { ...at(d, p), context: { includeDeclaration: context.includeDeclaration } }, t);
        return r && r.map(location);
      },
    }),
    l.registerDocumentHighlightProvider(SELECTOR, {
      async provideDocumentHighlights(d, p, t) {
        const r = await ask("textDocument/documentHighlight", at(d, p), t);
        return r && r.map((h) => new vscode.DocumentHighlight(range(h.range)));
      },
    }),
    l.registerDocumentSymbolProvider(SELECTOR, {
      async provideDocumentSymbols(d, t) {
        const r = await ask("textDocument/documentSymbol", { textDocument: identifier(d) }, t);
        return r && r.map(symbol);
      },
    }),
    l.registerCompletionItemProvider(
      SELECTOR,
      {
        async provideCompletionItems(d, p, t) {
          const r = await ask("textDocument/completion", at(d, p), t);
          return (
            r &&
            (Array.isArray(r) ? r : r.items).map((i) => {
              const x = new vscode.CompletionItem(i.label, i.kind - 1);
              x.detail = i.detail;
              if (i.documentation) x.documentation = markdown(i.documentation.value);
              return x;
            })
          );
        },
      },
      "."
    ),
    l.registerSignatureHelpProvider(
      SELECTOR,
      {
        async provideSignatureHelp(d, p, t) {
          const r = await ask("textDocument/signatureHelp", at(d, p), t);
          if (!r) return undefined;
          const h = new vscode.SignatureHelp();
          h.signatures = r.signatures.map((s) => {
            const i = new vscode.SignatureInformation(s.label, s.documentation && markdown(s.documentation.value));
            i.parameters = s.parameters.map((q) => new vscode.ParameterInformation(q.label));
            return i;
          });
          h.activeSignature = r.activeSignature;
          h.activeParameter = r.activeParameter;
          return h;
        },
      },
      "(",
      ","
    ),
    l.registerDocumentFormattingEditProvider(SELECTOR, {
      async provideDocumentFormattingEdits(d, options, t) {
        const r = await ask("textDocument/formatting", { textDocument: identifier(d), options }, t);
        return r && r.map((e) => new vscode.TextEdit(range(e.range), e.newText));
      },
    }),
    l.registerInlayHintsProvider(SELECTOR, {
      onDidChangeInlayHints: hintsChanged.event,
      async provideInlayHints(d, r, t) {
        if (!setting("inlayHints")) return [];
        const hints = await ask("textDocument/inlayHint", { textDocument: identifier(d), range: toRange(r) }, t);
        return hints && hints.map((h) => new vscode.InlayHint(new vscode.Position(h.position.line, h.position.character), h.label, vscode.InlayHintKind.Type));
      },
    })
  );
}

// ------------------------------------------------------------------------------------------ run and test

/** A task runs in the terminal panel; the program is started directly, so no shell has to quote its path. */
function makeTask(definition, scope) {
  const { command, file } = definition;
  const args = [command, file, ...(command === "run" ? setting("runArguments") || [] : [])];
  const t = new vscode.Task(definition, scope, `${command} ${path.basename(file)}`, "cypra", new vscode.ProcessExecution(program(), args, { cwd: path.dirname(file) }), "$cypra");
  t.presentationOptions = { reveal: vscode.TaskRevealKind.Always, clear: true, focus: command === "run" };
  if (command === "test") t.group = vscode.TaskGroup.Test;
  return t;
}

async function task(command, uri) {
  const editor = vscode.window.activeTextEditor;
  const target = uri instanceof vscode.Uri ? uri : editor && editor.document.uri;
  if (!target || target.scheme !== "file") {
    vscode.window.showWarningMessage("Save the file first, then Cypra can run it.");
    return;
  }
  if (!program()) return missing();
  const open = vscode.workspace.textDocuments.find((d) => d.uri.toString() === target.toString());
  if (open && open.isDirty && !(await open.save())) return;
  const scope = vscode.workspace.getWorkspaceFolder(target) || vscode.TaskScope.Global;
  await vscode.tasks.executeTask(makeTask({ type: "cypra", command, file: target.fsPath }, scope));
}

function provideTasks() {
  const e = vscode.window.activeTextEditor;
  if (!e || !ours(e.document) || e.document.uri.scheme !== "file" || !program()) return [];
  const scope = vscode.workspace.getWorkspaceFolder(e.document.uri) || vscode.TaskScope.Global;
  return ["run", "test", "check"].map((command) => makeTask({ type: "cypra", command, file: e.document.uri.fsPath }, scope));
}

function resolveTask(t) {
  const d = t.definition;
  return d.command && d.file && program() ? makeTask(d, t.scope || vscode.TaskScope.Workspace) : undefined;
}

module.exports = { activate, deactivate };
