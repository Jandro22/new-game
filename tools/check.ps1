# Full verification: format, lint, load every script/scene, run tests.
$root = Split-Path $PSScriptRoot
$godot = if ($env:GODOT_EDITOR_PATH) { $env:GODOT_EDITOR_PATH -replace '_win64\.exe$', '_win64_console.exe' } else { "$env:LOCALAPPDATA\Programs\Godot\4.8\Godot_v4.8-stable_win64_console.exe" }
$failed = @()
Push-Location $root
try {
    $dirs = 'scripts', 'tests', 'tools'
    gdformat --check $dirs; if ($LASTEXITCODE) { $failed += 'format' }
    gdlint $dirs; if ($LASTEXITCODE) { $failed += 'lint' }

    $import = & $godot --headless --path . --import 2>&1 | Out-String
    if ($LASTEXITCODE) { $import; $failed += 'import' }

    $load = & $godot --headless --path . -s res://tools/check_scripts.gd 2>&1 | Out-String
    if ($LASTEXITCODE -or $load -match 'SCRIPT ERROR|Parse Error') { $load; $failed += 'scripts' }

    $native = & $godot --headless --path . -s res://tools/check_bot_core.gd 2>&1 | Out-String
    if ($LASTEXITCODE -or $native -match 'SCRIPT ERROR|Parse Error') { $native; $failed += 'bot core' }

    $layouts = & $godot --headless --path . -s res://tools/check_layout.gd 2>&1 | Out-String
    if ($LASTEXITCODE -or $layouts -match 'SCRIPT ERROR') { $layouts; $failed += 'layouts' }

    $test = & $godot --headless --path . -s res://addons/gdUnit4/bin/GdUnitCmdTool.gd -a res://tests --ignoreHeadlessMode 2>&1 | Out-String
    if ($LASTEXITCODE) { $test; $failed += 'tests' } else { $test -split "`n" | Where-Object { $_ -match 'Overall Summary' } }
} finally { Pop-Location }
if ($failed) { "CHECK FAILED: $($failed -join ', ')"; exit 1 }
'CHECK OK'
