# Runs the game for a few frames and saves them as PNGs in .screenshots/,
# plus layout.json: the on-screen rect of every visible node.
param([int]$Frames = 30, [string]$Scene = '', [int]$TimeoutSec = 60)
$root = Split-Path $PSScriptRoot
$godot = "$env:LOCALAPPDATA\Programs\Godot\4.8\Godot_v4.8-stable_win64.exe"
$out = Join-Path $root '.screenshots'
New-Item -ItemType Directory -Force $out | Out-Null
Remove-Item "$out\frame*", "$out\layout.json" -ErrorAction SilentlyContinue
$gargs = "--path `"$root`" --write-movie `"$out\frame.png`" --fixed-fps 30 --quit-after $Frames --log-file `"$out\godot.log`""
if ($Scene) { $gargs += " $Scene" }
$gargs += " -- `"--layout-out=$out\layout.json`" --layout-frame=$($Frames - 1)"
$run = Start-Process $godot -ArgumentList $gargs -PassThru
if (-not $run.WaitForExit($TimeoutSec * 1000)) {
    Stop-Process -Id $run.Id -Force
    "TIMED OUT after $TimeoutSec s; see $out\godot.log"
    exit 1
}
Get-Content "$out\godot.log" | Select-String 'ERROR|WARNING'
"Last frame: $((Get-ChildItem "$out\*.png" | Sort-Object Name | Select-Object -Last 1).FullName)"
"Layout: $out\layout.json"
