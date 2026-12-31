// Stdio <-> TCP bridge: starts a headless Godot editor and pipes LSP bytes to it.
import { spawn } from "node:child_process";
import { existsSync } from "node:fs";
import net from "node:net";
import { dirname, join } from "node:path";

const godot =
  process.env.GODOT_EDITOR_PATH ??
  join(process.env.LOCALAPPDATA ?? "", "Programs/Godot/4.8/Godot_v4.8-stable_win64.exe");

function findProject(dir) {
  while (!existsSync(join(dir, "project.godot"))) {
    if (dirname(dir) === dir) return null;
    dir = dirname(dir);
  }
  return dir;
}

const freePort = () =>
  new Promise((resolve) => {
    const server = net.createServer().listen(0, "127.0.0.1", () => {
      const { port } = server.address();
      server.close(() => resolve(port));
    });
  });

const connect = (port, deadline) =>
  new Promise((resolve, reject) => {
    const attempt = () => {
      const socket = net.connect(port, "127.0.0.1");
      socket.once("connect", () => resolve(socket));
      socket.once("error", (error) => {
        if (Date.now() > deadline) reject(error);
        else setTimeout(attempt, 250);
      });
    };
    attempt();
  });

const fail = (message) => {
  process.stderr.write(`gdscript-lsp: ${message}\n`);
  process.exit(1);
};

const root = findProject(process.cwd());
if (!root) fail(`no project.godot at or above ${process.cwd()}`);
if (!existsSync(godot)) fail(`Godot not found at ${godot}; set GODOT_EDITOR_PATH`);

process.stdin.pause(); // Requests wait in the pipe until Godot is listening.
const port = await freePort();
const editor = spawn(godot, ["--headless", "--editor", "--path", root, "--lsp-port", String(port)], {
  stdio: "ignore",
  windowsHide: true,
});
process.on("exit", () => editor.kill());
for (const signal of ["SIGINT", "SIGTERM"]) process.on(signal, () => process.exit(0));
editor.on("error", (error) => fail(error.message));
editor.on("exit", (code) => fail(`Godot exited with code ${code}`));
process.stdin.on("end", () => process.exit(0));

const socket = await connect(port, Date.now() + 60000).catch((e) => fail(e.message));
socket.on("close", () => process.exit(0));
process.stdin.pipe(socket);
socket.pipe(process.stdout);
