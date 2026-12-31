# New Game

Godot 4.8, GDScript. Game design not decided yet; record it in `docs/design.md` once it is.

## Commands
- Verify (format, lint, load all scripts/scenes, tests): `powershell -ExecutionPolicy Bypass -File tools/check.ps1`. Run before calling work done.
- Screenshot the running game: `powershell -ExecutionPolicy Bypass -File tools/screenshot.ps1 [-Scene res://scenes/x.tscn]`, then read the printed PNG. Opens a window briefly.
- Godot: `%LOCALAPPDATA%\Programs\Godot\4.8\godot.cmd`

## Layout
`scenes/` `scripts/` `assets/` `tests/` (gdUnit4, `test_*.gd`) `tools/`. `addons/` is third party: don't edit.

## Code
- Static types everywhere (`untyped_declaration` is an error).
- Connect signals in code, typed. Keep game logic in plain classes where possible so it can be tested without a scene.
- Commit after each working change. Commit the `.uid` files Godot creates.

## Looking things up
- Symbols and errors: use the LSP tool before reading whole files.
- Engine API: grep `docs/api/` (XML for this exact Godot version), e.g. `docs/api/doc/classes/Node.xml`. Read the matching method, not the whole file. If missing: `godot.cmd --headless --doctool docs/api`.
- godot-ai MCP tools work only while the Godot editor is open.
