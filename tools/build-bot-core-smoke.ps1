param(
    [string]$Godot = "$env:LOCALAPPDATA\Programs\Godot\4.8\Godot_v4.8-stable_win64_console.exe"
)

$ErrorActionPreference = 'Stop'
$project = Split-Path -Parent $PSScriptRoot
$source = Join-Path $PSScriptRoot 'bot-core-smoke'
$work = Join-Path $project '.godot/native'
$bindings = Join-Path $work 'godot-cpp'
$build = Join-Path $work 'smoke-build'
$api = Join-Path $work 'extension_api.json'
$revision = '7d69bf214ce5f4bd2a75ce9047f606bdd536e679'
$vswhere = "${env:ProgramFiles(x86)}\Microsoft Visual Studio\Installer\vswhere.exe"
$visualStudio = & $vswhere -latest -products '*' -requires Microsoft.VisualStudio.Component.VC.Tools.x86.x64 -version '[17.0,18.0)' -property installationPath
if (-not $visualStudio) { throw 'Visual Studio 2022 with C++ tools is required.' }
$cmake = Join-Path $visualStudio 'Common7/IDE/CommonExtensions/Microsoft/CMake/CMake/bin/cmake.exe'
if (-not (Test-Path -LiteralPath $cmake)) { $cmake = (Get-Command cmake.exe).Source }

$actualRevision = git -C $bindings rev-parse HEAD
if ($LASTEXITCODE -ne 0 -or $actualRevision -ne $revision) {
    throw "Expected godot-cpp at $revision in $bindings."
}
$version = & $Godot --version
if ($LASTEXITCODE -ne 0 -or $version -notmatch '^4\.8\.stable\.') {
    throw "Expected Godot 4.8 stable, got '$version'."
}

Push-Location $work
try {
    & $Godot --headless --dump-extension-api
    if ($LASTEXITCODE -ne 0 -or -not (Test-Path -LiteralPath $api)) { throw 'Godot API dump failed.' }
} finally {
    Pop-Location
}

& $cmake -S $source -B $build -G 'Visual Studio 17 2022' -A x64 -T 'version=14.44' `
    "-DCMAKE_GENERATOR_INSTANCE=$visualStudio" "-DGODOT_CPP_SOURCE=$bindings" "-DGODOTCPP_CUSTOM_API_FILE=$api"
if ($LASTEXITCODE -ne 0) { throw 'CMake configuration failed.' }
& $cmake --build $build --config RelWithDebInfo --target bot_core_smoke --parallel
if ($LASTEXITCODE -ne 0) { throw 'Smoke extension build failed.' }

Copy-Item -LiteralPath (Join-Path $source 'smoke.gdextension.in') `
    -Destination (Join-Path $source 'bin/bot_core_smoke.gdextension') -Force
