# Campaign bot core

The checked-in Windows x64 DLL lets a fresh clone open the campaign after Godot imports the project. The campaign reports a missing native extension at startup. Standalone skirmishes can select the script path for paired measurements.

To rebuild with the installed Godot 4.8, MSVC 14.44, Visual Studio 2022, CMake and Python, run this from the repository root.

```powershell
powershell -ExecutionPolicy Bypass -File tools/build-bot-core.ps1
```

Use `-FetchBindings` on that command if the pinned godot-cpp checkout is absent. The build script generates bindings from the installed engine. CMake outputs the DLL to this folder's `bin/` and puts symbols and intermediate files under `.godot/native/`. For a clean checkout, open the project in the editor once or run the import command below.

```powershell
$godot = "$env:LOCALAPPDATA\Programs\Godot\4.8\godot.cmd"
& $godot --headless --path . --import
& $godot --headless --path . -s res://tools/check_bot_core.gd
& $godot --path . --resolution 1152x648 --fixed-fps 60 -d -s res://tools/profile_bot_core.gd -- 256
& $godot --headless --path . --fixed-fps 60 -s res://tools/compare_bot_core.gd
```

The checked-in DLL targets Windows x64. Building and packaging for other platforms requires the corresponding CMake toolchain and library entry.
