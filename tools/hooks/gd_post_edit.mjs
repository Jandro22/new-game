// PostToolUse hook: format and lint the GDScript file Claude just edited.
import { spawnSync } from "node:child_process";
import { readFileSync } from "node:fs";

const file = JSON.parse(readFileSync(0, "utf8")).tool_input?.file_path ?? "";
if (!file.endsWith(".gd") || /[\\/]addons[\\/]/.test(file)) process.exit(0);

for (const tool of ["gdformat", "gdlint"]) {
  const run = spawnSync(tool, [file], { encoding: "utf8" });
  if (run.status !== 0) {
    process.stderr.write(`${tool}: ${run.error?.message ?? run.stdout + run.stderr}`);
    process.exit(2);
  }
}
