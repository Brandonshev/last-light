# Launches two game windows side by side for co-op testing.
# Override the editor path with the GODOT environment variable if needed.
$godot = if ($env:GODOT) { $env:GODOT } else { Join-Path $env:USERPROFILE 'Tools\Godot\Godot_v4.7.2-stable_win64.exe' }
$proj = $PSScriptRoot
Start-Process $godot -ArgumentList '--path', "`"$proj`"", '--resolution', '960x540', '--position', '40,80'
Start-Process $godot -ArgumentList '--path', "`"$proj`"", '--resolution', '960x540', '--position', '1020,80'
