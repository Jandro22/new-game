# Bot core GDExtension smoke test

The Windows x64 debug-template extension registers the smoke probe and the first-stage `BotNeighbourGrid` used by skirmishes. The build uses Visual Studio 2022 with MSVC 14.44, CMake, Python and Godot 4.8 stable. Skirmishes fall back to script candidate scans when the extension is absent.

Put a checkout of [godot-cpp at 7d69bf2](https://github.com/godotengine/godot-cpp/commit/7d69bf214ce5f4bd2a75ce9047f606bdd536e679) in `.godot/native/godot-cpp`. Run the following from the project root.

```powershell
powershell -ExecutionPolicy Bypass -File tools/build-bot-core-smoke.ps1
$godot = "$env:LOCALAPPDATA\Programs\Godot\4.8\godot.cmd"
& $godot --headless --path . --import
& $godot --headless --path . -s res://tools/bot-core-smoke/smoke.gd
& $godot --path . -s res://tools/bot-core-smoke/smoke.gd -- --game
```

The build dumps the API from the installed engine and generates a small subset of bindings for the probe. It places the DLL and extension descriptor in the ignored `bin/` folder. The import registers the descriptor for game and headless launches. Each test checks that Godot can instantiate the extension class and call `answer()`. The game test first loads the configured main scene.
