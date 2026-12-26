// The page of examples/apps/chess without a browser: its script runs here with a small stand-in for the DOM, against the real service.
// Every test opens a page of its own, clicks and drags like a player and looks at what the page shows. Usage: node chess_page_test.mjs [filter]
// The program that is tested: the environment variable CYPRA, or build/bin/cypra.exe.
import { spawn, execFileSync } from "node:child_process";
import { readFileSync, mkdtempSync, rmSync } from "node:fs";
import { tmpdir } from "node:os";
import { fileURLToPath } from "node:url";
import { join } from "node:path";
import http from "node:http";
import vm from "node:vm";
import assert from "node:assert/strict";

const ROOT = fileURLToPath(new URL("../..", import.meta.url));
const html = readFileSync(process.env.PAGE || join(ROOT, "examples/apps/chess/index.html"), "utf8");
const sleep = ms => new Promise(done => setTimeout(done, ms));
const SPEED = 10;                           // the timers of the page run this much faster

// ---------------------------------------------------------------- the stand-in for the DOM

class Text { constructor(text) { this.data = String(text); } get textContent() { return this.data; } }
class Element {
  constructor(tag, doc) {
    Object.assign(this, { tag, doc, childNodes: [], parentElement: null, attributes: new Map(), listeners: [], scrollTop: 0, clientHeight: 200, offsetTop: 0, offsetHeight: 20 });
    this.style = { setProperty(k, v) { this[k] = v; } };
    this.dataset = new Proxy({}, { get: (_, k) => this.getAttribute("data-" + String(k)) ?? undefined, set: (_, k, v) => (this.setAttribute("data-" + k, v), true) });
    const names = () => (this.getAttribute("class") || "").split(/\s+/).filter(Boolean), put = list => this.setAttribute("class", list.join(" "));
    this.classList = {
      contains: n => names().includes(n), add: n => { if (!names().includes(n)) put([...names(), n]); }, remove: n => put(names().filter(x => x !== n)),
      toggle: (n, on = !names().includes(n)) => { on ? this.classList.add(n) : this.classList.remove(n); return on; },
    };
  }
  get children() { return this.childNodes.filter(n => n instanceof Element); }
  get firstChild() { return this.childNodes[0] ?? null; }
  get firstElementChild() { return this.children[0] ?? null; }
  get lastElementChild() { return this.children.at(-1) ?? null; }
  get isConnected() { return this === this.doc.documentElement || (this.parentElement?.isConnected ?? false); }
  getAttribute(k) { return this.attributes.get(k) ?? null; }
  setAttribute(k, v) { this.attributes.set(k, String(v)); if (k === "value") this._value = String(v); }
  hasAttribute(k) { return this.attributes.has(k); }
  removeAttribute(k) { this.attributes.delete(k); }
  get className() { return this.getAttribute("class") ?? ""; } set className(v) { this.setAttribute("class", v); }
  get id() { return this.getAttribute("id") ?? ""; }
  get tabIndex() { return Number(this.getAttribute("tabindex") ?? -1); } set tabIndex(v) { this.setAttribute("tabindex", v); }
  get value() { return this._value ?? ""; } set value(v) { this._value = String(v); }
  get content() { return this.getAttribute("content"); } set content(v) { this.setAttribute("content", v); }
  get textContent() { return this.childNodes.map(n => n.textContent).join(""); }
  set textContent(v) { this.replaceChildren(...(String(v) ? [String(v)] : [])); }
  append(...nodes) {
    for (const n of nodes) {
      if (n instanceof Element) { n.remove(); n.parentElement = this; }
      this.childNodes.push(n instanceof Element || n instanceof Text ? n : new Text(n));
    }
  }
  replaceChildren(...nodes) { for (const c of this.children) c.remove(); this.childNodes = []; this.append(...nodes); }
  remove() {
    if (this.contains(this.doc.activeElement)) this.doc.activeElement = this.doc.body;             // as in a browser: the focus is lost
    if (this.parentElement) this.parentElement.childNodes = this.parentElement.childNodes.filter(n => n !== this);
    this.parentElement = null;
  }
  contains(e) { for (; e; e = e.parentElement) if (e === this) return true; return false; }
  matches(selector) {
    return selector.split(",").some(s => {
      const m = /^([\w-]*)((?:#[\w-]+|\.[\w-]+|\[[^\]]+\])*)$/.exec(s.trim());
      if (!m) throw new Error("the stand-in does not know the selector " + s);
      return (!m[1] || m[1] === this.tag) && [...m[2].matchAll(/#([\w-]+)|\.([\w-]+)|\[([\w-]+)(?:="([^"]*)")?\]/g)].every(([, id, name, key, value]) =>
        id ? this.id === id : name ? this.classList.contains(name) : value === undefined ? this.hasAttribute(key) : this.getAttribute(key) === value);
    });
  }
  closest(selector) { for (let e = this; e; e = e.parentElement) if (e.matches(selector)) return e; return null; }
  *all() { for (const c of this.children) { yield c; yield* c.all(); } }
  querySelectorAll(selector) {
    const [first, ...rest] = selector.split(" ");
    return rest.length && !selector.includes(",") ? this.querySelectorAll(first).flatMap(e => e.querySelectorAll(rest.join(" "))) : [...this.all()].filter(e => e.matches(selector));
  }
  querySelector(selector) { for (const e of this.all()) if (e.matches(selector)) return e; return null; }
  addEventListener(type, handler) { this.listeners.push([type, handler]); }
  removeEventListener(type, handler) { this.listeners = this.listeners.filter(l => l[0] !== type || l[1] !== handler); }
  get disabled() { return this.hasAttribute("disabled"); } set disabled(v) { v ? this.setAttribute("disabled", "") : this.removeAttribute("disabled"); }
  get hidden() { return this.hasAttribute("hidden"); } set hidden(v) { v ? this.setAttribute("hidden", "") : this.removeAttribute("hidden"); }
  focus() { if (this.isConnected && !this.disabled) { this.doc.activeElement = this; fire(this, "focusin"); } }
  select() { this.doc.activeElement = this; }
  // The board is 480 points wide, at (100, 100); a dialog lies at (200, 200).
  getBoundingClientRect() { const [left, top, width, height] = this.id === "cells" ? [100, 100, 480, 480] : [200, 200, 300, 300]; return { left, top, x: left, y: top, width, height, right: left + width, bottom: top + height }; }
  setPointerCapture() { }
  get open() { return this.hasAttribute("open"); }
  showModal() { if (this.open) throw new Error("InvalidStateError: the dialog is open"); this.setAttribute("open", ""); this.doc.modal.push(this); }
  close() { if (!this.open) return; this.removeAttribute("open"); this.doc.modal = this.doc.modal.filter(d => d !== this); fire(this, "close", {}, false); }
}
function fire(target, type, more = {}, bubbles = true) {
  const e = { type, target, detail: 0, button: 0, pointerId: 1, timeStamp: performance.now(), stopped: false, prevented: false, preventDefault() { this.prevented = true; }, stopPropagation() { this.stopped = true; }, ...more };
  for (let at = target; at && !e.stopped; at = bubbles ? at.parentElement ?? (at === target.doc?.documentElement ? target.doc : null) : null)
    for (const [t, handler] of [...at.listeners]) if (t === type) { e.currentTarget = at; handler.call(at, e); }
  return e;
}
function parse(source, doc) {
  const root = doc.documentElement, stack = [root];
  for (const [, comment, close, open, attributes, end, text] of source.matchAll(/(<!--[\s\S]*?-->|<!doctype[^>]*>)|<\/(\w+)>|<(\w+)((?:\s+[\w:-]+(?:="[^"]*")?)*)\s*(\/?)>|([^<]+)/gi)) {
    if (comment) continue;
    if (close) { while (stack.length > 1 && stack.pop().tag !== close.toLowerCase()); continue; }
    if (text) { if (text.trim()) stack.at(-1).append(new Text(text.replace(/\s+/g, " "))); continue; }
    const e = open === "html" ? root : new Element(open.toLowerCase(), doc);
    for (const [, k, v] of attributes.matchAll(/([\w:-]+)(?:="([^"]*)")?/g)) e.setAttribute(k, v ?? "");
    if (e === root) continue;
    stack.at(-1).append(e);
    if (!end && !["meta", "link", "input", "br"].includes(e.tag)) stack.push(e);
  }
}

// ---------------------------------------------------------------- a page

const scripts = [...html.matchAll(/<script id="(\w+)">([\s\S]*?)<\/script>/g)].map(m => [m[1], m[2]]);
const markup = html.replace(/<(script|style)[\s\S]*?<\/\1>/g, "");
const pages = [];

class Page {
  // storage: what the browser remembers; copy: false when it does not allow writing to the clipboard
  constructor({ storage = {}, level = 1, dark = false, clipboard = true, hold = "", answer = null } = {}) {
    this.storage = new Map(Object.entries({ "cypra-chess.level": String(level), ...storage }));
    this.requests = []; this.gates = []; this.down = false; this.copied = null; this.errors = []; this.timers = new Set(); this.answer = answer;
    if (hold) this.hold(hold);
    const doc = this.doc = { listeners: [], modal: [], visibilityState: "visible", activeElement: null };
    doc.documentElement = new Element("html", doc);
    parse(markup, doc);
    Object.assign(doc, {
      body: doc.documentElement.querySelector("body"), doc,
      getElementById: id => { for (const e of doc.documentElement.all()) if (e.id === id) return e; return null; },
      createElement: tag => new Element(tag, doc), createElementNS: (_, tag) => new Element(tag, doc),
      querySelector: s => doc.documentElement.querySelector(s), querySelectorAll: s => doc.documentElement.querySelectorAll(s),
      addEventListener(type, handler) { doc.listeners.push([type, handler]); },
      execCommand: () => { if (clipboard !== "old") return false; this.copied = doc.activeElement.value; return true; },
    });
    doc.activeElement = doc.body;
    const window = {
      document: doc, console, performance, URL, AbortController, DOMException, fetch: (path, o) => this.fetch(path, o),
      localStorage: { getItem: k => this.storage.get(k) ?? null, setItem: (k, v) => { this.storage.set(k, String(v)); }, removeItem: k => { this.storage.delete(k); } },
      setTimeout: (f, ms) => { const t = setTimeout(() => { this.timers.delete(t); try { f(); } catch (e) { this.errors.push(e); } }, ms / SPEED); this.timers.add(t); return t; },
      clearTimeout: t => { clearTimeout(t); this.timers.delete(t); },
      matchMedia: () => ({ matches: dark, addEventListener() { } }),
      navigator: { clipboard: clipboard === true ? { writeText: async t => { this.copied = t; } } : undefined }, addEventListener() { },
    };
    window.window = window;
    this.context = vm.createContext(window);
    for (const [name, source] of scripts) vm.runInContext(source, this.context, { filename: name + ".js" });
    pages.push(this);
  }
  get(expression) { return vm.runInContext(expression, this.context); }
  $(id) { return this.doc.getElementById(id); }
  text(id) { return this.$(id).textContent; }

  // ---------- the network: requests go to the real service, and a test can hold them back
  async fetch(path, { body, signal }) {
    const q = JSON.parse(body), request = { path, q, aborted: false, sent: performance.now() };
    if (q.ms) q.ms = Math.min(q.ms, 40);
    this.requests.push(request);
    const stopped = new Promise((_, no) => { const stop = () => { request.aborted = true; no(new DOMException("aborted", "AbortError")); }; if (signal?.aborted) stop(); else signal?.addEventListener("abort", stop); });
    stopped.catch(() => { });
    const answer = async () => {
      for (const g of this.gates) if (path === g.path && !g.open) { g.waiting++; await g.promise; g.waiting--; }
      if (this.down) throw new TypeError("fetch failed");
      return this.answer?.(path, q) ?? post(path, q);
    };
    const { status, text } = await Promise.race([answer(), stopped]);
    return { ok: status === 200, status, json: () => Promise.race([(async () => JSON.parse(text))(), stopped]) };
  }
  hold(path) { const g = { path, open: false, waiting: 0 }; g.promise = new Promise(r => g.release = () => { g.open = true; r(); }); this.gates.push(g); return g; }

  // ---------- the player
  async until(expression, what = String(expression), ms = 8000) {
    const end = Date.now() + ms;
    while (!(typeof expression === "string" ? this.get(expression) : expression())) {
      if (Date.now() > end) throw new Error(`waited in vain for ${what}; mode ${this.get("mode")}, ${this.text("headline")}, moves ${this.get("game.moves.join(' ')")}`);
      await sleep(3);
    }
  }
  ready() { return this.until("mode === 'play'"); }
  cell(square) { return this.$("cells").querySelectorAll(".cell").find(c => c.getAttribute("aria-label").startsWith(square)); }
  point(square) { const p = this.$("cells").querySelectorAll(".cell").indexOf(this.cell(square)); return { clientX: 130 + p % 8 * 60, clientY: 130 + (p >> 3) * 60 }; }
  pointer(type, at, more = {}) { return fire(this.$("cells"), "pointer" + type, { ...(typeof at === "string" ? this.point(at) : at), ...more }); }
  tap(square) { const at = this.point(square); this.pointer("down", at); this.pointer("up", at); fire(this.cell(square), "click", { detail: 1, ...at }); }
  drag(from, to) { this.pointer("down", from); this.pointer("move", to); this.pointer("up", to); }
  // A mouse click on an element: behind an open dialog it hits the dialog instead.
  click(e, detail = 1) {
    if (typeof e === "string") e = this.$(e);
    const top = this.doc.modal.at(-1);
    if (top && !top.contains(e)) e = top;
    const at = e === top ? { clientX: 5, clientY: 5 } : { clientX: 300, clientY: 300 };
    if (e.disabled) return;
    fire(e, "pointerdown", { detail, ...at });
    if (e.isConnected) fire(e, "click", { detail, ...at });
  }
  key(key, more = {}) { return fire(this.doc.activeElement, "keydown", { key, ctrlKey: false, altKey: false, metaKey: false, shiftKey: false, repeat: false, ...more }); }
  side(s) { this.click(this.$("newgame").querySelector(`[data-side="${s}"]`)); }
  async newGame(side, fen = "") { this.click("new"); if (fen) { this.$("fen").value = fen; } this.side(side); await this.until(() => !this.$("newgame").open, "the dialog to close"); }
  get moves() { return Array.from(this.get("game.moves")); }
  get listed() { return this.$("list").querySelectorAll("button").map(b => b.textContent); }
  get saved() { return JSON.parse(this.storage.get("cypra-chess.game")); }
  // Where every drawn piece is, as the player sees it, against what the page believes
  board() {
    const seen = Array(64).fill(""), flipped = this.get("game.flipped");
    for (const e of this.$("pieces").children) {
      if (e.classList.contains("gone")) continue;
      const m = /^translate\((-?[\d.]+)%, (-?[\d.]+)%\)$/.exec(e.style.transform);
      assert.ok(m, "a piece hangs in the air: " + e.style.transform);
      const p = m[2] / 100 * 8 + m[1] / 100, kind = e.children[0].getAttribute("href").slice(1);
      seen[flipped ? 63 - p : p] += e.classList.contains("w") ? kind.toUpperCase() : kind;
    }
    return seen;
  }
  check() {
    assert.deepEqual(this.errors, []);
    assert.deepEqual(this.board(), Array.from(this.get("positions[shown()].board")), "the drawn pieces are not those of the game");
    assert.equal(this.get("positions.length"), this.moves.length + 1);
    assert.equal(this.listed.length, this.moves.length);
    english(this.doc.documentElement);
  }
}

// The page is in English and runs from left to right: no letters of a script that runs the other way, no invisible marks for the direction,
// neither in what is shown nor in what a screen reader reads.
function english(root) {
  assert.equal(root.getAttribute("lang"), "en"); assert.equal(root.getAttribute("dir"), "ltr");
  const other = /[\u0590-\u08ff\u200e\u200f\u202a-\u202e\u2066-\u2069\ufb1d-\ufdff\ufe70-\ufefc]/;
  for (const e of [root, ...root.all()]) {
    for (const n of e.childNodes) if (n instanceof Text) assert.ok(!other.test(n.data), "not English: " + n.data);
    for (const [k, v] of e.attributes) assert.ok(!other.test(v), `not English: ${k}="${v}"`);
  }
}

// ---------------------------------------------------------------- the service

const agent = new http.Agent({ keepAlive: true });
let port = 0;
function post(path, q) {
  return new Promise((ok, bad) => {
    const body = Buffer.from(JSON.stringify(q));
    const r = http.request({ host: "127.0.0.1", port, path, method: "POST", agent, headers: { "Content-Type": "application/json", "Content-Length": body.length } }, a => {
      let text = ""; a.setEncoding("utf8"); a.on("data", d => text += d); a.on("end", () => ok({ status: a.statusCode, text })); a.on("error", bad);
    });
    r.on("error", bad); r.end(body);
  });
}
const state = async (start, moves) => JSON.parse((await post("/api/state", { start, moves })).text);

// ---------------------------------------------------------------- the tests

const PROMOTE = "8/P6k/8/8/8/8/p6P/7K w - - 0 1";
const tests = {
  async "a move by two clicks, by dragging and with the keyboard"() {
    const p = new Page(); await p.ready(); p.check();
    p.tap("e2"); assert.ok(p.cell("e4").classList.contains("goal")); p.tap("e4"); await p.ready(); assert.equal(p.moves[0], "e2e4");
    assert.equal(p.moves.length, 2); p.check();
    const m = p.get("info.legal.find(m => !m[4])"); p.drag(m.slice(0, 2), m.slice(2, 4)); await p.until("game.moves.length >= 4 && mode === 'play'");
    assert.equal(p.moves[2], m); p.check();
    const k = p.get("info.legal.find(m => !m[4])"); p.cell(k.slice(0, 2)).focus(); p.key("Enter"); p.cell(k.slice(2, 4)).focus(); p.key("Enter");
    await p.until("game.moves.length >= 6 && mode === 'play'"); assert.equal(p.moves[4], k); p.check();
  },
  async "clicks while the engine thinks change nothing"() {
    const p = new Page(); await p.ready(); const g = p.hold("/api/think"); p.tap("e2"); p.tap("e4"); await p.until("mode === 'think'");
    for (const s of ["e7", "e5", "d2", "d4", "e4", "e5"]) p.tap(s);
    p.drag("g1", "f3"); p.cell("d2").focus(); p.key("Enter"); assert.deepEqual(p.moves, ["e2e4"]); p.check();
    g.release(); await p.ready(); assert.equal(p.moves.length, 2); p.check();
  },
  async "undo while the engine thinks: the late answer is dropped"() {
    const p = new Page(); await p.ready(); const g = p.hold("/api/think"); p.tap("e2"); p.tap("e4"); await p.until("mode === 'think'");
    p.click("undo"); p.click("undo"); g.release(); await p.ready(); await sleep(80); assert.deepEqual(p.moves, []);
    assert.equal(p.get("info.turn"), "w"); assert.equal(p.saved.moves.length, 0); p.check();
    p.tap("d2"); p.tap("d4"); await p.ready(); assert.equal(p.moves[0], "d2d4"); assert.equal(p.moves.length, 2); p.check();
  },
  async "two new games at once: the last one counts, and it is announced once"() {
    const p = new Page(); await p.ready(); const g = p.hold("/api/state");
    p.newGame("b"); await p.until(() => g.waiting > 0); p.newGame("w"); g.release(); await p.ready(); await sleep(80);
    assert.equal(p.get("game.human"), "w"); assert.deepEqual(p.moves, []); p.check();
    const h = p.hold("/api/think"); await p.newGame("b"); await p.until("mode === 'think'"); await p.newGame("b"); h.release(); await p.ready();
    await sleep(80); assert.equal(p.moves.length, 1); p.check();
  },
  async "a double click on 'new game' leaves the dialog open"() {
    const p = new Page(); await p.ready(); p.click("new", 1); p.click("new", 2); assert.ok(p.$("newgame").open);
    p.click("new", 1); assert.ok(!p.$("newgame").open, "a click beside the dialog closes it");
  },
  async "selecting text in the dialog and letting go outside does not close it"() {
    const p = new Page(); await p.ready(); p.click("load"); assert.equal(p.doc.activeElement, p.$("fen"));
    fire(p.$("fen"), "pointerdown", { clientX: 300, clientY: 300 }); fire(p.$("newgame"), "click", { detail: 1, clientX: 5, clientY: 5 });
    assert.ok(p.$("newgame").open);
  },
  async "closing the dialog while a position is checked cancels it"() {
    const p = new Page(); await p.ready(); p.tap("e2"); p.tap("e4"); await p.ready(); const before = p.moves; p.click("new");
    p.$("fen").value = PROMOTE; const g = p.hold("/api/state"); p.side("w");
    await p.until(() => g.waiting > 0); p.click(p.$("newgame").querySelector("[data-close]")); g.release(); await sleep(60);
    assert.deepEqual(p.moves, before); assert.equal(p.get("game.start"), ""); p.check();
  },
  async "two colours chosen while a position is checked: one game, the last colour"() {
    const p = new Page(); await p.ready(); p.click("new"); p.$("fen").value = PROMOTE; const g = p.hold("/api/state"); p.side("b"); p.side("w");
    await p.until(() => g.waiting > 1); const n = p.requests.length; g.release();
    await p.until("game.start !== '' && mode === 'play'"); assert.equal(p.get("game.human"), "w");
    assert.equal(p.requests.slice(n).filter(r => r.path === "/api/state").length, 1); p.check();
  },
  async "flip and look back during a drag"() {
    const p = new Page(); await p.ready(); p.tap("e2"); p.tap("e4"); await p.ready();
    p.pointer("down", "g1"); p.pointer("move", "f3"); p.click("flip"); p.check(); const m = { clientX: 300, clientY: 300 }; p.pointer("move", m);
    p.pointer("up", m); p.check(); assert.equal(p.moves.length, 2);
    p.click("flip"); p.pointer("down", "e4"); p.pointer("move", "e5"); p.key("ArrowLeft"); p.key("ArrowLeft"); p.check(); p.pointer("move", "e6");
    p.pointer("up", "e6"); p.check(); assert.equal(p.moves.length, 2);
    p.click("last"); p.pointer("down", "g1"); p.pointer("move", "g3"); p.click("undo"); await p.ready(); p.pointer("move", "f3");
    p.pointer("up", "f3"); assert.deepEqual(p.moves, []); p.check();
  },
  async "a hint that arrives during a drag leaves the piece in the hand"() {
    const p = new Page(); await p.ready(); const g = p.hold("/api/think"); p.click("hint"); p.pointer("down", "g1"); p.pointer("move", "g2");
    g.release(); await p.ready();
    assert.match(p.get("drag.element.style.transform"), /px/); p.pointer("up", "f3"); await p.ready(); assert.equal(p.moves[0], "g1f3"); p.check();
  },
  async "a pointer that is lost does not block the board"() {
    const p = new Page(); await p.ready(); p.pointer("down", "e2"); p.pointer("move", "e3");
    fire(p.$("cells"), "lostpointercapture", { pointerId: 1 }); p.check(); p.pointer("down", "d2", { pointerId: 2 });
    p.pointer("up", "d2", { pointerId: 2 }); p.tap("d4"); await p.ready(); assert.equal(p.moves[0], "d2d4"); p.check();
  },
  async "promotion by clicks: a slow tap does not choose"() {
    const p = new Page(); await p.ready(); await p.newGame("w", PROMOTE); await p.ready();
    p.tap("a7"); p.pointer("down", "a8"); const buttons = p.$("board").querySelectorAll(".promo button"); assert.equal(buttons.length, 4);
    fire(buttons[0], "click", { detail: 1, timeStamp: performance.now() + 400 }); assert.deepEqual(p.moves, []);
    assert.ok(p.$("board").querySelector(".promo"));
    p.click(buttons[1]); await p.until("game.moves.length > 0"); assert.equal(p.moves[0], "a7a8n"); assert.ok(!p.$("board").querySelector(".promo"));
    await p.until("mode === 'play' || mode === 'over'"); p.check();
  },
  async "promotion by dragging, taken back in every way"() {
    const p = new Page(); await p.ready(); await p.newGame("w", PROMOTE); await p.ready(); const promo = () => p.$("board").querySelector(".promo");
    p.drag("a7", "a8"); assert.ok(promo()); p.key("Escape"); assert.ok(!promo()); p.check();
    assert.equal(p.doc.activeElement.getAttribute("role"), "gridcell");
    p.drag("a7", "a8"); assert.ok(promo()); p.tap("h5"); assert.ok(!promo()); p.check();
    p.drag("a7", "a8"); p.click("flip"); assert.ok(!promo(), "flip closes it"); p.check(); p.click("flip");
    p.drag("a7", "a8"); p.click("hint"); assert.ok(!promo(), "a hint closes it"); await p.ready(); p.check();
    p.drag("a7", "a8"); assert.ok(promo()); p.click(promo().children[3]); await p.until("game.moves.length > 0"); assert.equal(p.moves[0], "a7a8b");
    await p.until("mode === 'play' || mode === 'over'"); p.check();
    p.click("undo"); await p.ready(); assert.deepEqual(p.moves, []); p.check();
  },
  async "promotion with the keyboard, playing black"() {
    const p = new Page(); await p.ready(); await p.newGame("b", PROMOTE.replace(" w ", " b ")); await p.ready();
    p.cell("a2").focus(); p.key("Enter"); p.cell("a1").focus(); p.key("Enter"); const box = p.$("board").querySelector(".promo");
    assert.equal(p.doc.activeElement.getAttribute("aria-label"), "queen");
    p.key("ArrowDown"); assert.equal(p.doc.activeElement, box.children[1]); assert.equal(p.doc.activeElement.getAttribute("aria-label"), "knight");
    fire(p.doc.activeElement, "click"); await p.until("game.moves.length > 0"); assert.match(p.moves[0], /^a2a1n$/);
    assert.equal(p.doc.activeElement.getAttribute("role"), "gridcell"); await p.until("mode === 'play' || mode === 'over'"); p.check();
  },
  async "looking back closes the choice of a promotion"() {
    const p = new Page(); await p.ready(); await p.newGame("w", "7k/8/P7/8/8/8/7P/7K w - - 0 1"); await p.ready(); p.tap("a6"); p.tap("a7");
    await p.ready();
    p.tap("a7"); p.tap("a8"); assert.ok(p.$("board").querySelector(".promo")); p.click("first"); assert.ok(!p.$("board").querySelector(".promo"));
    p.check();
  },
  async "playing black: the engine begins, undo keeps its first move"() {
    const p = new Page(); await p.ready(); await p.newGame("b"); await p.ready(); assert.equal(p.moves.length, 1);
    assert.equal(p.get("game.flipped"), true); assert.equal(p.$("undo").getAttribute("aria-disabled"), "true"); p.click("undo"); await sleep(20);
    assert.equal(p.moves.length, 1);
    assert.match(p.$("cells").querySelectorAll(".cell")[0].getAttribute("aria-label"), /^h1/);
    p.tap("e7"); p.tap("e6"); await p.ready(); assert.equal(p.moves.length, 3); p.click("undo"); await p.ready(); assert.equal(p.moves.length, 1);
    p.check();
  },
  async "reload at any moment"() {
    let storage = {};
    const reload = p => { storage = Object.fromEntries(p.storage); p.down = true; return new Page({ storage }); };
    let p = new Page({ hold: "/api/state" }); await p.until(() => p.gates[0].waiting > 0); p = reload(p); await p.ready();  // before the first answer
    p.tap("e2"); p = reload(p); await p.ready(); assert.deepEqual(p.moves, []);  // with a chosen piece
    p.pointer("down", "e2"); p.pointer("move", "e4"); p = reload(p); await p.ready(); p.check();  // during a drag
    const g1 = p.hold("/api/state"); p.tap("e2"); p.tap("e4"); await p.until(() => g1.waiting > 0); p = reload(p); await p.ready();
    assert.equal(p.moves.length, 2); p.check();  // after a move
    const g2 = p.hold("/api/think"); p.tap("g1"); p.tap("f3"); await p.until("mode === 'think'"); p = reload(p); assert.equal(p.listed.length, 3);
    assert.equal(p.listed[2], "Nf3"); assert.ok(p.$("empty").hidden); await p.ready(); assert.equal(p.moves.length, 4);
    p.check();  // while the engine thinks
    p.click("undo"); p = reload(p); await p.ready(); assert.equal(p.moves.length, 2); p.click("flip"); p = reload(p); await p.ready();
    assert.equal(p.get("game.flipped"), true); p.check();
  },
  async "damaged memory of the browser"() {
    const good = { start: "", moves: ["e2e4", "e7e5"], san: ["e4", "e5"], human: "w", flipped: false, evals: [], date: "2026.12.24" };
    const start = "rnbqkbnr/pppppppp/8/8/8/8/PPPPPPPP/RNBQKBNR w KQkq - 0 1";
    const games = ["", "x", "null", "[]", "{}", "5", '"text"', "{\"start\":", ...[{ start: 5 }, { start: "x w" }, { start: "<img src=x onerror=alert(1)>/8 w - - 0 1" }, { start: start.replace("PPPP", "PP<P") }, { start: "8/8/8/8/8/8/8/8 w - - 0 1" }, { start: start.replace("rnbqkbnr", "rnbqkbnr1") },
      { moves: "e2e4" }, { moves: ["e2e4", "zz"] }, { moves: ["e2e4", "e2e4"] }, { moves: ["e2e5"] }, { moves: ["a5a6"] }, { moves: [null] }, { moves: Array(3000).fill("g1f3") }, { human: "x" }, { human: null }].map(x => JSON.stringify({ ...good, ...x }))];
    for (const text of games) {
      const p = new Page({ storage: { "cypra-chess.game": text } }); await p.ready(); assert.deepEqual(p.moves, [], text.slice(0, 200));
      assert.equal(p.get("game.start"), ""); p.check();
    }
    for (const x of [{ evals: "x" }, { evals: [1, { cp: "9" }, { cp: 1e999, mate: 0 }] }, { evals: Array(50).fill({ cp: 10, mate: 0 }) }, { san: 5 }, { san: ["<b>", "\u202e"] }, { san: ["e4"] }, { san: undefined }, { date: "<script>" }, { flipped: "yes" }]) {
      const p = new Page({ storage: { "cypra-chess.game": JSON.stringify({ ...good, ...x }), "cypra-chess.level": "-7", "cypra-chess.ms": "NaN", "cypra-chess.theme": "pink", "cypra-chess.sound": "{}" } });
      p.check(); await p.ready(); assert.deepEqual(p.moves, good.moves); assert.deepEqual(p.listed, ["e4", "e5"]);
      assert.ok(p.get("game.evals.length") <= 3); p.check();
      assert.equal(p.doc.documentElement.dataset.theme, "light"); assert.equal(p.get("settings.level"), 1); assert.equal(p.get("settings.ms"), 1000);
    }
    const p = new Page(); p.storage.get = () => { throw new Error("no storage"); }; p.storage.set = p.storage.get; await p.ready(); p.tap("e2");
    p.tap("e4"); await p.ready(); assert.equal(p.moves.length, 2);  // a private window
  },
  async "the server is not reachable"() {
    const p = new Page({ level: 1 }); await p.ready(); p.tap("e2"); p.tap("e4"); await p.ready(); p.down = true; p.tap("d2"); p.tap("d4");
    await p.until("mode === 'offline'"); assert.equal(p.moves.length, 3); p.check(); assert.match(p.text("said"), /connection .* is lost/);
    p.tap("a2"); p.click("hint"); p.click("prev"); p.click("next"); p.click("flip"); p.click("flip"); p.check();
    p.click("copyfen"); await p.until(() => /server/.test(p.text("copyfen")), "a word about the server"); p.click("copypgn");
    await p.until(() => p.copied); assert.match(p.copied, /1\. e4 \S+ 2\. d4 \*/);
    p.click("new"); p.$("fen").value = PROMOTE; p.side("w"); await p.until(() => p.text("fenwrong") !== "");
    assert.match(p.text("fenwrong"), /server does not answer/); p.click(p.$("newgame").querySelector("[data-close]"));
    const q = new Page({ storage: Object.fromEntries(p.storage) }); q.down = true; await q.until("mode === 'offline'");
    assert.equal(q.listed.length, 3); q.click("prev"); assert.ok(!/undefined/.test(q.text("headline")), q.text("headline")); q.click("last");
    q.check();
    q.down = false; q.click(q.$("detail").querySelector("button")); await q.ready(); assert.equal(q.moves.length, 4); q.check();
    p.down = false; fire(p.doc.body, "visibilitychange"); await p.ready(); assert.equal(p.moves.length, 4); p.check();  // the phone wakes up
  },
  async "a server that never answers, or answers nonsense"() {
    const p = new Page(); await p.ready(); const g = p.hold("/api/think"); p.tap("e2"); p.tap("e4"); await p.until("mode === 'think'");
    await p.until("mode === 'offline'", "the end of the patience", 5000); g.release(); p.click(p.$("detail").querySelector("button"));
    await p.ready(); assert.equal(p.moves.length, 2); p.check();
    for (const a of [{ status: 500, text: '{"error": "x"}' }, { status: 500, text: "" }, { status: 200, text: "<html>" }, { status: 400, text: '{"error": "x"}' }, { status: 200, text: "null" }]) {
      const q = new Page({ answer: () => a }); await q.until("mode === 'offline'"); await sleep(30);
      assert.ok(q.requests.length < 4, "asks again and again"); q.check();
    }
  },
  async "text from a FEN never becomes part of the page"() {
    assert.ok(!/innerHTML|outerHTML|insertAdjacentHTML|document\.write|\beval\(|new Function/.test(html));
    const p = new Page(); await p.ready();
    for (const fen of ["<img src=x onerror=alert(1)>", '"><script>alert(1)</script>', "8/8/8/8/8/8/8/8 w - - 0 1", "k7/8/8/8/8/8/8/K7 w - - 0", "\u202e" + PROMOTE + " x"]) {
      p.click("load"); p.$("fen").value = fen; p.side("w"); await p.until(() => p.text("fenwrong") !== "");
      assert.equal(p.$("fen").getAttribute("aria-invalid"), "true"); assert.ok(p.$("newgame").open);
      p.click(p.$("newgame").querySelector("[data-close]")); assert.equal(p.get("game.start"), "");
      assert.equal(p.doc.querySelectorAll("img").length + p.doc.querySelectorAll("script").length, 0);
    }
    p.click("load"); p.$("fen").value = "7k/5Q2/8/8/8/8/8/K7 b - - 0 1"; p.side("b"); await p.until(() => p.text("fenwrong") !== "");
    assert.match(p.text("fenwrong"), /game is over/); p.click(p.$("newgame").querySelector("[data-close]"));  // stalemate
    await p.newGame("w", "\u200f " + PROMOTE.replaceAll(" ", " \u00a0") + "\u200e\n"); await p.ready(); assert.equal(p.get("game.start"), PROMOTE);
    p.check();
    await p.newGame("w", "rnbqkbnr/pppppppp/8/8/8/8/PPPPPPPP/RNBQKBNR w KQkq -"); await p.ready(); assert.equal(p.get("game.start"), ""); p.check();
    p.click("load"); p.$("fen").value = PROMOTE; p.$("fen").focus(); p.key("Enter");
    await p.until(() => p.doc.activeElement.getAttribute("data-side") !== null, "the Enter key to check the position");
  },
  async "the end of a game: once, with the right words, and only when it is news"() {
    const mate = "6k1/5ppp/8/8/8/8/5PPP/R5K1 w - - 0 1", p = new Page(); await p.ready(); await p.newGame("w", mate); await p.ready(); p.tap("a1");
    p.tap("a8"); await p.until("mode === 'over'"); await p.until(() => p.$("ending").open, "the dialog");
    assert.equal(p.text("endtitle"), "You beat Cypra"); assert.match(p.text("endreason"), /Checkmate/); assert.match(p.text("said"), /You beat/); p.check();
    p.click(p.$("ending").querySelector("[data-close]")); await sleep(100); assert.ok(!p.$("ending").open);
    const q = new Page({ storage: Object.fromEntries(p.storage) }); await q.until("mode === 'over'"); await sleep(100);
    assert.ok(!q.$("ending").open, "after a reload it is no news"); q.click("undo"); await q.ready(); await sleep(100);
    assert.ok(!q.$("ending").open); q.check();
    q.tap("a1"); q.tap("a8"); await q.until("mode === 'over'"); q.click("undo"); await sleep(120);
    assert.ok(!q.$("ending").open, "taken back before the dialog"); await q.ready(); q.check();
    // the engine ends the game after the server was away
    const r = new Page({ level: 10 }); await r.ready(); await r.newGame("b", "r5k1/8/8/8/8/8/5PPP/6K1 w - - 0 1"); await r.ready();
    r.click("copyfen"); await r.until(() => r.copied); assert.ok(r.copied.split(" ").length === 6);
    const s = new Page({ level: 10 }); await s.ready(); await s.newGame("w", "r5k1/8/8/8/8/6P1/5P1P/7K w - - 0 1"); await s.ready();
    const g = s.hold("/api/think"); s.tap("h2"); s.tap("h4"); s.down = true; g.release(); await s.until("mode === 'offline'"); s.down = false;
    s.click(s.$("detail").querySelector("button")); await s.until("mode === 'over' || mode === 'play'");
    if (s.get("mode") === "over") await s.until(() => s.$("ending").open, "the dialog after a retry"); s.check();
  },
  async "what a screen reader hears"() {
    const p = new Page(); await p.ready(); assert.equal(p.cell("e2").getAttribute("aria-label"), "e2, white pawn");
    assert.equal(p.cell("d8").getAttribute("aria-label"), "d8, black queen"); assert.equal(p.cell("e4").getAttribute("aria-label"), "e4");
    p.tap("e2"); assert.equal(p.cell("e2").getAttribute("aria-selected"), "true");
    assert.match(p.cell("e4").getAttribute("aria-label"), /possible move/); p.tap("e4"); await p.ready();
    assert.match(p.text("said"), /^Cypra played: ((pawn|knight|bishop|rook|queen|king) from [a-h][1-8] to [a-h][1-8]|(king|queen)side castling)/);
    p.click("hint"); await p.until("hint !== null"); assert.match(p.text("said"), /^Cypra suggests: /);
    assert.match(p.$("level").getAttribute("aria-valuetext"), /beginner/); p.click("undo"); assert.match(p.text("said"), /taken back/);
    for (const e of p.doc.documentElement.all()) {
      if (e.tag === "button" || e.tag === "input" || e.tag === "select") assert.ok(e.getAttribute("aria-label") || e.textContent.trim() || p.doc.querySelectorAll("label").some(l => l.getAttribute("for") === e.id), "without a name: " + e.id);
      if (e.getAttribute("role") === "img") assert.ok(e.getAttribute("aria-label"), "picture without a name: " + e.id);
    }
    assert.equal(p.$("cells").querySelectorAll(".cell").filter(c => c.tabIndex === 0).length, 1);
    const q = new Page(); await q.ready(); await q.newGame("w", "4k3/p7/8/8/7b/8/P7/4K3 w - - 0 1"); await q.ready();
    assert.match(q.cell("e1").getAttribute("aria-label"), /white king, check/);
  },
  async "the focus is not lost"() {
    const p = new Page(); await p.ready(); p.tap("e2"); p.tap("e4"); await p.ready();
    p.$("hint").focus(); p.click("hint"); assert.equal(p.doc.activeElement, p.$("hint")); await p.ready();
    assert.equal(p.doc.activeElement, p.$("hint"));
    p.$("prev").focus(); p.click("prev"); p.click("prev"); p.click("prev"); assert.equal(p.doc.activeElement, p.$("prev"));
    assert.equal(p.$("prev").getAttribute("aria-disabled"), "true"); assert.ok(!p.$("prev").disabled);
    const back = p.$("detail").querySelector("button"); back.focus(); p.click(back); assert.notEqual(p.doc.activeElement, p.doc.body);
    const first = p.$("list").querySelectorAll("button")[0]; first.focus(); p.tap("d2"); p.tap("d4"); await p.until("game.moves.length === 4");
    assert.equal(p.doc.activeElement, first, "the list of moves is not built anew");
    const old = new Page({ clipboard: "old" }); await old.ready(); old.$("copyfen").focus(); old.click("copyfen"); await old.until(() => old.copied);
    assert.equal(old.doc.activeElement, old.$("copyfen"));
  },
  async "keys: arrows, the way back of the browser, a key that repeats"() {
    const p = new Page(); await p.ready(); p.tap("e2"); p.tap("e4"); await p.ready(); p.cell("e4").focus(); p.key("ArrowUp");
    assert.match(p.doc.activeElement.getAttribute("aria-label"), /^e5/); p.key("Home");
    assert.match(p.doc.activeElement.getAttribute("aria-label"), /^a5/); p.key("End");
    assert.match(p.doc.activeElement.getAttribute("aria-label"), /^h5/); assert.equal(p.get("view"), null);
    assert.ok(!p.key("ArrowLeft", { altKey: true }).prevented, "Alt and the arrow is the way back"); p.cell("d2").focus(); p.key("Enter");
    p.key("Enter", { repeat: true }); assert.ok(p.cell("d2").classList.contains("sel"));
    p.doc.activeElement = p.doc.body; p.key("Escape"); assert.ok(!p.cell("d2").classList.contains("sel")); p.key("ArrowLeft");
    assert.equal(p.get("view"), 1); p.key("End"); assert.equal(p.get("view"), null); p.click("new"); p.doc.activeElement = p.doc.body;
    p.key("ArrowLeft"); assert.equal(p.get("view"), null, "the page behind a dialog rests");
  },
  async "the expected moves belong to the game"() {
    const p = new Page({ level: 10 }); await p.ready(); await p.newGame("w", "r3k2r/p1ppqpb1/bn2pnp1/3PN3/1p2P3/2N2Q1p/PPPBBPPP/R3K2R w KQkq - 0 1");
    await p.ready(); p.tap("e2"); p.tap("d3"); await p.ready(); const pv = Array.from(p.get("search.pv"));
    assert.equal(pv[0], p.listed[1]); if (pv.length > 1) assert.equal(p.$("line").querySelector("span").textContent, pv.slice(1, 7).join(" "));
    const other = p.get("info.legal.find((m, i) => !m[4] && info.legal_san[i] !== search.pv[1])"), g = p.hold("/api/think"); p.tap(other.slice(0, 2));
    p.tap(other.slice(2, 4)); await p.until("mode === 'think'"); assert.equal(p.text("line"), "", "the line was refuted by the move"); g.release();
    await p.ready(); p.check();
  },
  async "the level is changed while the engine thinks: a weak judgement stays out of the picture"() {
    const p = new Page({ level: 1 }); await p.ready(); const g = p.hold("/api/think"); p.tap("a2"); p.tap("a3"); await p.until("mode === 'think'");
    p.$("level").value = "10"; fire(p.$("level"), "input");
    p.answer = (path, q) => { if (path === "/api/think" && !p.seen) { p.seen = q; return post(path, q).then(r => ({ ...r, text: JSON.stringify({ ...JSON.parse(r.text), score: -777, depth: 1 }) })); } };
    g.release(); await p.ready(); assert.equal(p.seen.level, 1); assert.ok(!JSON.stringify(p.saved.evals).includes("777")); p.check();
  },
  async "the numbers of a game that black begins, and its PGN"() {
    const p = new Page(); await p.ready(); await p.newGame("b", "4k3/pppppppp/8/8/PPPPPPPP/8/8/4K3 b - - 0 7"); await p.ready(); p.tap("e7");
    p.tap("e5"); await p.ready(); const rows = p.$("list").children; assert.equal(rows[0].textContent.replace(/\s/g, ""), "7.e5");
    assert.match(rows[1].textContent, /^8\./); p.check();
    p.click("copypgn"); await p.until(() => p.copied); assert.match(p.copied, /\[FEN "4k3\/pppppppp\/8\/8\/PPPPPPPP\/8\/8\/4K3 b - - 0 7"\]/);
    assert.match(p.copied, /7\.\.\. e5 8\. /);
    p.click("prev"); p.copied = null; p.click("copyfen"); await p.until(() => p.copied);
    assert.equal(p.copied, (await state(p.get("game.start"), p.moves.slice(0, -1))).fen);
  },
  async "a monkey at the page: three players who press everything, with a slow and unreliable network"() {
    let seed = Number(process.env.SEED || 99);
    const random = n => { seed = seed * 48271 % 2147483647; return seed % n; }, square = () => "abcdefgh"[random(8)] + (1 + random(8));
    for (const start of ["", "", PROMOTE]) {
      const p = new Page({ level: 1 + random(3) });
      await p.ready();
      if (start) { await p.newGame("w", start); await p.ready(); }
      const reliable = p.fetch.bind(p);
      p.fetch = async (...a) => { await sleep(random(12)); if (random(25) === 0) throw new TypeError("a bad line"); return reliable(...a); };
      const legal = () => { const all = p.get("canMove() ? info.legal : []"); return all.length ? all[random(all.length)] : square() + square(); };
      for (let i = 0, held = false; i < 700; i++) {
        const m = legal(), promo = p.$("board").querySelector(".promo"), dialog = p.doc.modal.at(-1);
        switch (random(18)) {
          case 0: case 1: case 2: p.tap(m.slice(0, 2)); p.tap(m.slice(2, 4)); break;
          case 3: case 4: p.drag(m.slice(0, 2), m.slice(2, 4)); break;
          case 5: p.pointer("down", m.slice(0, 2)); held = true; break;
          case 6: p.pointer("move", square()); break;
          case 7: p.pointer("up", held ? square() : m.slice(2, 4)); held = false; break;
          case 8: p.click(["first", "prev", "next", "last"][random(4)]); break;
          case 9: if (random(3) === 0) p.click("undo"); break;
          case 10: p.click("flip"); break;
          case 11: p.click("hint"); break;
          case 12: if (promo) p.click(promo.children[random(4)]); break;
          case 13: p.key(["Escape", "ArrowLeft", "ArrowRight", "Home", "End", "Enter"][random(6)]); break;
          case 14: p.click(random(2) ? "new" : "load"); break;
          case 15: if (dialog) p.click(dialog.querySelector("[data-close]")); break;
          case 16: if (dialog && random(4) === 0) p.side("wbr"[random(3)]); break;
          case 17: { const again = p.$("detail").querySelector("button"); if (again) p.click(again); break; }
        }
        if (random(3) === 0) await sleep(random(15));
        assert.deepEqual(p.errors, []);
        const inHand = p.get("drag !== null && drag.moved") || p.$("board").querySelector(".promo");
        if (!inHand) assert.deepEqual(p.board(), Array.from(p.get("positions[shown()].board")), "step " + i);
      }
      p.fetch = reliable; p.pointer("cancel", "a1"); for (const d of [...p.doc.modal]) d.close();
      // a request from before may still be on its way over the bad line, and break after this
      for (let again = 0; again < 5; again++) {
        await p.until("mode === 'play' || mode === 'over' || mode === 'offline'");
        if (p.get("mode") !== "offline") break;
        p.click(p.$("detail").querySelector("button"));
      }
      await p.until("mode === 'play' || mode === 'over'"); p.key("Escape"); p.check();
      const s = await state(p.get("game.start"), p.moves); assert.equal(s.fen, p.get("info.fen")); assert.deepEqual(s.san, p.listed);
      assert.deepEqual(p.saved.moves, p.moves); assert.ok(p.requests.length > 50);
    }
  },
  async "random games: the board of the page is always the board of the server"() {
    let seed = 4711; const random = n => { seed = seed * 48271 % 2147483647; return seed % n; }, p = new Page();
    const starts = ["", "r3k2r/8/8/8/8/8/8/R3K2R b KQkq - 0 1", "7k/PPPP4/8/8/8/8/pppp4/7K w - - 0 1", "rnbqkbnr/ppp1p1pp/8/3pPp2/8/8/PPPP1PPP/RNBQKBNR w KQkq f6 0 3", "4k3/pppppppp/8/8/PPPPPPPP/8/8/4K3 b - - 0 1"], seen = { castle: 0, passant: 0, promotion: 0 };
    for (let g = 0; g < 15; g++) {
      const start = starts[g % starts.length], moves = [];
      for (let s = await state(start, moves); s.result === "*" && moves.length < 160; s = await state(start, moves)) {
        const i = random(s.legal.length), rare = s.legal.findIndex((m, i) => m[4] || s.legal_san[i].startsWith("O-O")), k = rare >= 0 && random(2) ? rare : i;
        moves.push(s.legal[k]);
        if (s.legal[k][4]) seen.promotion++; if (s.legal_san[k].startsWith("O-O")) seen.castle++;
      }
      const all = p.get("positionsOf")(start, moves);
      for (let n = 0; n <= moves.length; n += 1 + random(9)) {
        const s = await state(start, moves.slice(0, n));
        assert.deepEqual(Array.from(all[n].board), Array.from(p.get("boardOf")(s.fen)), moves.slice(0, n).join(" "));
        assert.equal(p.get("turnAt")(start, n), s.turn); assert.equal(32 >= all[n].taken.length, true);
      }
    }
    assert.ok(seen.castle > 0 && seen.promotion > 0);
  },
};

// ---------------------------------------------------------------- running them

const folder = mkdtempSync(join(tmpdir(), "chess-page-")), program = join(folder, "chess.exe"), wanted = process.argv[2] || "";
let service = null, failed = 0;
process.on("unhandledRejection", e => { console.log("FAIL an error that nobody caught:", e?.stack || e); failed++; });
try {
  if (process.env.CHESS) port = Number(process.env.CHESS);                                             // the port of a service that runs already
  else {
    execFileSync(process.env.CYPRA || join(ROOT, "build/bin/cypra.exe"), ["build", join(ROOT, "examples/apps/chess/main.cyp"), "-o", program], { stdio: ["ignore", "ignore", "inherit"], env: { ...process.env, CYPRA_STD: join(ROOT, "std") } });
    service = spawn(program, ["serve", "0"]);
    port = Number(await new Promise((ok, bad) => { let s = ""; service.stdout.on("data", d => { s += d; const m = s.match(/127\.0\.0\.1:(\d+)/); if (m) ok(m[1]); }); service.on("exit", c => bad(new Error("the service ended with " + c))); }));
  }
  for (const [name, test] of Object.entries(tests)) {
    if (!name.includes(wanted)) continue;
    try { await test(); for (const p of pages) assert.deepEqual(p.errors, []); console.log("ok  " + name); }
    catch (e) { failed++; console.log("FAIL " + name + "\n     " + String(e.stack || e).split("\n").slice(0, 5).join("\n     ")); }
    for (const p of pages.splice(0)) { p.down = true; for (const t of p.timers) clearTimeout(t); }
  }
} finally {
  agent.destroy();
  if (service && service.exitCode === null) await new Promise(done => { service.on("exit", done); service.kill(); });
  rmSync(folder, { recursive: true, force: true });
}
console.log(failed ? `${failed} failed` : "all tests of the page passed");
process.exit(failed ? 1 : 0);
