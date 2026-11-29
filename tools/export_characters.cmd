@echo off
rem Re-export the four characters (with hats) from Blender into the game.
rem Set BLENDER to your blender.exe if it is not in one of the usual places.
cd /d "%~dp0.."
if not defined BLENDER for %%p in (
  "D:\Games\Steam\steamapps\common\Blender\blender.exe"
  "C:\Program Files (x86)\Steam\steamapps\common\Blender\blender.exe"
  "C:\Program Files\Blender Foundation\Blender 5.3\blender.exe"
) do if exist %%p set "BLENDER=%%~p"
if not defined BLENDER (
  echo Blender not found. Run:  set BLENDER=C:\path\to\blender.exe
  pause
  exit /b 1
)
for %%i in (1 3 4 5) do (
  "%BLENDER%" -b art\characters\man%%i_hats.blend -P tools\blender\export_glb.py -- assets\characters\man%%i.glb
)
echo.
echo Importing into Godot...
tools\godot\Godot_v4.7.2-stable_win64_console.exe --headless --path . --import
echo.
echo Done. Run play.cmd to see the result.
pause
