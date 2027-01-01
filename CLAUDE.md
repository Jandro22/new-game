# New Game

Godot 4.8, GDScript, 3D game. See `docs/design.md` for design decisions.

## Battle scale
- Target 500+ soldiers per fight. Build the new bot simulation core in C++ as a Godot GDExtension.
- The campaign realism pass is active by request. Keep the bot-core performance and behaviour gates open until measured and accepted.
- Keep unrelated gameplay features frozen while validating the three simulation detail levels.
- The core owns soldier state, neighbour search, decisions and movement without scene nodes. Identical seeds and inputs must give identical results. Preserve nerve, squad orders and ballistics with regression tests as they move over.

## Commands
- Full check (format, lint, load all scripts/scenes, check layouts, all tests): `powershell -ExecutionPolicy Bypass -File tools/check.ps1`. Slow: see Testing and pace before running it.
- Screenshot the running game: `powershell -ExecutionPolicy Bypass -File tools/screenshot.ps1 [-Scene res://scenes/x.tscn]`, then read the printed `layout.json` first (node paths and pixel rects); open the PNG only when looks matter. Opens a window briefly.
- Godot: `%LOCALAPPDATA%\Programs\Godot\4.8\godot.cmd`

## Image sizes (visual tokens; use multiples of 28)
- Silhouette, prop, layout or clipping check: 560×336 (240)
- Daily Godot / Blender check: 896×504 (576). Default choice.
- 3D depth: 2×2 sheet of front/side/top/iso, 896×896 (1024) or 1120×672 (960)
- Small fonts, dense HUD, pixel alignment: 1344×756 (1296)
- 1080p (2691) or 4K (4784): final polish or dense detail only
- `screenshot.ps1` saves at 1152×648, so resize the PNG before reading it; `layout.json` rects stay in 1152×648 pixels.

Before any visual debugging or critique, read `docs/visual-checks.md`.

## Testing and pace
- Before calling work done, run only the tests affected by your change (plus `gdformat` and `gdlint` on changed code), once: `& "$env:LOCALAPPDATA\Programs\Godot\4.8\godot.cmd" --headless --path . -s res://addons/gdUnit4/bin/GdUnitCmdTool.gd -a res://tests/test_x.gd --ignoreHeadlessMode`
- Don't run the full check unless there is a strong reason, such as a change to something widely shared. Say why first, and say which tests you skipped otherwise.
- Don't benchmark, compare old and new, or re-run passing tests unless asked.
- Prioritize iteration speed and quality equally and precisely at all times.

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
