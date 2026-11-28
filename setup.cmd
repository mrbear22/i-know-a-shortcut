@echo off
rem First run after cloning: download Godot (official GitHub release) and import the project.
cd /d "%~dp0"
powershell -NoProfile -ExecutionPolicy Bypass -File tools\setup.ps1
if errorlevel 1 (
  echo.
  echo Setup failed.
  pause
  exit /b 1
)
echo.
echo Done. Run play.cmd
pause
