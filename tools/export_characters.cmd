@echo off
rem Re-export all wardrobe-ready Blender sources into the game.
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
"%BLENDER%" -b "art\characters\man1_boot_fitting.blend" --python-exit-code 1 -P tools\blender\export_fitted_explorer.py
if errorlevel 1 exit /b 1
for %%f in (art\characters\*_hats.blend) do (
  call :export "%%f" "%%~nf"
  if errorlevel 1 exit /b 1
)
echo.
echo Importing into Godot...
tools\godot\Godot_v4.7.2-stable_win64_console.exe --headless --path . --import
if errorlevel 1 exit /b 1
echo.
echo Done. Run play.cmd to see the result.
pause
exit /b 0

:export
set "body=%~2"
set "body=%body:~0,-5%"
"%BLENDER%" -b "%~1" --python-exit-code 1 -P tools\blender\export_glb.py -- "assets\characters\%body%.glb"
exit /b %errorlevel%
