@echo off
cd /d "%~dp0"
if not exist ".godot\global_script_class_cache.cfg" call setup.cmd
start "" "tools\godot\Godot_v4.7.2-stable_win64.exe" --path .
