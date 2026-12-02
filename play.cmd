@echo off
setlocal
cd /d "%~dp0"
set "REVISION="
set "IMPORTED_REVISION="
for /f %%i in ('git rev-parse HEAD 2^>nul') do set "REVISION=%%i"
if exist ".godot\launch-revision.txt" set /p IMPORTED_REVISION=<".godot\launch-revision.txt"
if not exist ".godot\global_script_class_cache.cfg" goto import
if defined REVISION if not "%REVISION%"=="%IMPORTED_REVISION%" goto import
goto launch

:import
powershell -NoProfile -ExecutionPolicy Bypass -File tools\setup.ps1
if errorlevel 1 exit /b 1
if defined REVISION >".godot\launch-revision.txt" echo %REVISION%

:launch
start "" "tools\godot\Godot_v4.7.2-stable_win64.exe" --path . -- %*
