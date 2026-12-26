// A small JSON-RPC client for `cypra lsp`: messages with a Content-Length header over the pipes of a child process.
// It does not depend on VS Code, so it can be tested with plain Node.
"use strict";
const { spawn } = require("child_process");
const { EventEmitter } = require("events");

/** Splits a byte stream into messages. */
class Reader {
  constructor(onMessage) {
    this.buffer = Buffer.alloc(0);
    this.onMessage = onMessage;
  }
  push(chunk) {
    this.buffer = Buffer.concat([this.buffer, chunk]);
    for (;;) {
      const end = this.buffer.indexOf("\r\n\r\n");
      if (end < 0) return;
      const m = /^content-length:\s*(\d+)/im.exec(this.buffer.toString("latin1", 0, end));
      if (!m) {
        this.buffer = this.buffer.subarray(end + 4);
        continue;
      }
      const start = end + 4, stop = start + Number(m[1]);
      if (this.buffer.length < stop) return;
      const text = this.buffer.toString("utf8", start, stop);
      this.buffer = this.buffer.subarray(stop);
      let message;
      try {
        message = JSON.parse(text);
      } catch {
        continue;
      }
      this.onMessage(message);
    }
  }
}

/**
 * Events: "notification" (method, params), "log" (text), "exit" (code, expected).
 */
class Client extends EventEmitter {
  constructor(command, args, options) {
    super();
    this.command = command;
    this.args = args;
    this.options = options || {};
    this.pending = new Map();
    this.nextId = 1;
    this.process = undefined;
    this.stopping = false;
  }

  /** Starts the server and resolves with its capabilities. */
  start(params) {
    return new Promise((resolve, reject) => {
      const p = spawn(this.command, this.args, { ...this.options, stdio: "pipe", windowsHide: true });
      this.process = p;
      p.on("error", (e) => {
        this.finish(null);
        reject(e);
      });
      p.on("exit", (code) => this.finish(code));
      // Writing to a server that has just died must not become an unhandled error.
      p.stdin.on("error", () => {});
      p.stderr.on("data", (d) => this.emit("log", d.toString("utf8")));
      const reader = new Reader((m) => this.receive(m));
      p.stdout.on("data", (d) => reader.push(d));
      this.request("initialize", params).then((r) => {
        this.notify("initialized", {});
        resolve(r.capabilities);
      }, reject);
    });
  }

  finish(code) {
    if (!this.process) return;
    this.process = undefined;
    for (const { reject } of this.pending.values()) reject(new Error("the Cypra language server stopped"));
    this.pending.clear();
    this.emit("exit", code, this.stopping);
  }

  get running() {
    return this.process !== undefined;
  }

  send(message) {
    if (!this.process) return;
    const body = Buffer.from(JSON.stringify({ jsonrpc: "2.0", ...message }), "utf8");
    this.process.stdin.write(Buffer.concat([Buffer.from(`Content-Length: ${body.length}\r\n\r\n`, "ascii"), body]));
  }

  notify(method, params) {
    this.send({ method, params });
  }

  request(method, params) {
    if (!this.process) return Promise.reject(new Error("the Cypra language server is not running"));
    const id = this.nextId++;
    return new Promise((resolve, reject) => {
      this.pending.set(id, { resolve, reject });
      this.send({ id, method, params });
    });
  }

  receive(m) {
    if (m.id !== undefined && m.method === undefined) {
      const p = this.pending.get(m.id);
      this.pending.delete(m.id);
      if (!p) return;
      if (m.error) p.reject(new Error(m.error.message));
      else p.resolve(m.result);
    } else if (m.id !== undefined) {
      this.send({ id: m.id, error: { code: -32601, message: "not supported" } });
    } else {
      this.emit("notification", m.method, m.params);
    }
  }

  async stop() {
    if (!this.process) return;
    this.stopping = true;
    const p = this.process;
    const gone = new Promise((resolve) => p.once("exit", resolve));
    const late = new Promise((resolve) => setTimeout(resolve, 2000));
    try {
      await Promise.race([this.request("shutdown", null), late]);
      this.notify("exit", null);
    } catch {
      // it stopped by itself
    }
    await Promise.race([gone, late]);
    if (this.process) p.kill();
  }
}

module.exports = { Client, Reader };
