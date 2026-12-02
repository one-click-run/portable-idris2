const fs = require("node:fs");
const path = require("node:path");
const { pathToFileURL } = require("node:url");
const { spawn, spawnSync } = require("node:child_process");

const [executable, workingDirectory, documentPath] = process.argv.slice(2);
if (!executable || !workingDirectory || !documentPath) {
  throw new Error("Usage: node test-lsp-hover.js <launcher.exe|idris2-lsp> <working-directory> <Main.idr>");
}

const throughPath = executable === "idris2-lsp";
if (throughPath && process.platform !== "win32") {
  throw new Error("The bare idris2-lsp command test requires Windows.");
}
const command = throughPath ? path.join(process.env.SystemRoot, "System32", "cmd.exe") : executable;
const args = throughPath ? ["/d", "/c", "idris2-lsp"] : [];
const child = spawn(command, args, {
  cwd: workingDirectory,
  shell: false,
  windowsHide: true,
  stdio: ["pipe", "pipe", "pipe"],
});
let buffer = Buffer.alloc(0);
let stderr = "";
let failure;
let exited = false;
const pending = new Map();
const closed = new Promise(resolve => {
  child.once("close", (code, signal) => {
    exited = true;
    fail(new Error(`LSP process exited: ${code}/${signal}.\nstderr: ${stderr}`));
    resolve({ code, signal });
  });
});

function fail(error) {
  failure ??= error;
  for (const request of pending.values()) {
    clearTimeout(request.timer);
    request.reject(failure);
  }
  pending.clear();
}

function send(message) {
  const body = Buffer.from(JSON.stringify(message), "utf8");
  child.stdin.write(`Content-Length: ${body.length}\r\n\r\n`);
  child.stdin.write(body);
}

function waitFor(id, timeoutMs = 30000) {
  if (failure) return Promise.reject(failure);
  return new Promise((resolve, reject) => {
    const timer = setTimeout(() => {
      pending.delete(id);
      reject(new Error(`Timed out waiting for LSP response ${id}.\nstderr: ${stderr}`));
    }, timeoutMs);
    pending.set(id, { timer, resolve, reject });
  });
}

function waitForClose(timeoutMs = 10000) {
  return new Promise((resolve, reject) => {
    const timer = setTimeout(() => reject(new Error(`LSP process did not exit.\nstderr: ${stderr}`)), timeoutMs);
    closed.then(result => {
      clearTimeout(timer);
      resolve(result);
    });
  });
}

async function cleanUp() {
  for (const request of pending.values()) clearTimeout(request.timer);
  pending.clear();
  if (exited) return;
  if (process.platform === "win32" && child.pid !== undefined) {
    const taskkill = path.join(process.env.SystemRoot, "System32", "taskkill.exe");
    const result = spawnSync(taskkill, ["/PID", String(child.pid), "/T", "/F"], {
      windowsHide: true,
      encoding: "utf8",
      timeout: 10000,
    });
    if (result.error) throw result.error;
    if (result.status !== 0 && child.exitCode === null) {
      throw new Error(`Could not terminate the LSP process tree: ${result.stdout}\n${result.stderr}`);
    }
  } else {
    child.kill("SIGKILL");
  }
  await waitForClose();
}

function parseMessages() {
  for (;;) {
    const headerEnd = buffer.indexOf("\r\n\r\n");
    if (headerEnd < 0) return;
    const header = buffer.subarray(0, headerEnd).toString("ascii");
    const match = /^Content-Length:\s*(\d+)$/im.exec(header);
    if (!match) throw new Error(`Invalid LSP header: ${header}`);
    const length = Number(match[1]);
    const bodyStart = headerEnd + 4;
    if (buffer.length < bodyStart + length) return;
    const message = JSON.parse(buffer.subarray(bodyStart, bodyStart + length).toString("utf8"));
    buffer = buffer.subarray(bodyStart + length);
    if (message.id !== undefined && pending.has(message.id)) {
      const request = pending.get(message.id);
      pending.delete(message.id);
      clearTimeout(request.timer);
      request.resolve(message);
    }
  }
}

child.stdout.on("data", chunk => {
  try {
    buffer = Buffer.concat([buffer, chunk]);
    parseMessages();
  } catch (error) {
    fail(error);
  }
});
child.stderr.on("data", chunk => (stderr = (stderr + chunk.toString("utf8")).slice(-16384)));
child.on("error", fail);
child.stdin.on("error", fail);

(async () => {
  const rootUri = pathToFileURL(path.resolve(workingDirectory)).href;
  const uri = pathToFileURL(path.resolve(documentPath)).href;
  const text = fs.readFileSync(documentPath, "utf8");

  const initialize = waitFor(1);
  send({ jsonrpc: "2.0", id: 1, method: "initialize", params: {
    processId: process.pid,
    rootUri,
    capabilities: { textDocument: { hover: { contentFormat: ["markdown", "plaintext"] } } },
  }});
  const initialized = await initialize;
  if (initialized.error || !initialized.result?.capabilities?.hoverProvider) {
    throw new Error(`LSP initialize failed: ${JSON.stringify(initialized)}`);
  }

  send({ jsonrpc: "2.0", method: "initialized", params: {} });
  send({ jsonrpc: "2.0", method: "textDocument/didOpen", params: {
    textDocument: { uri, languageId: "idris", version: 1, text },
  }});

  const hoverResponse = waitFor(2);
  send({ jsonrpc: "2.0", id: 2, method: "textDocument/hover", params: {
    textDocument: { uri },
    position: { line: 2, character: 1 },
  }});
  const hover = await hoverResponse;
  const rendered = JSON.stringify(hover.result);
  if (hover.error || !hover.result || !/IO/.test(rendered)) {
    throw new Error(`Expected a type hover containing IO, received: ${JSON.stringify(hover)}\nstderr: ${stderr}`);
  }
  console.log(`Idris 2 hover OK: ${rendered}`);

  const shutdownResponse = waitFor(3);
  send({ jsonrpc: "2.0", id: 3, method: "shutdown", params: null });
  const shutdown = await shutdownResponse;
  if (shutdown.error || shutdown.result !== null) {
    throw new Error(`LSP shutdown failed: ${JSON.stringify(shutdown)}`);
  }
  send({ jsonrpc: "2.0", method: "exit", params: null });
  child.stdin.end();
  const result = await waitForClose();
  if (result.code !== 0 || result.signal !== null) {
    throw new Error(`LSP process failed: ${result.code}/${result.signal}.\nstderr: ${stderr}`);
  }
  console.log("Idris 2 LSP shutdown OK: exit 0");
})().finally(cleanUp).catch(error => {
  console.error(error);
  process.exitCode = 1;
});
