@echo off
cd /d "%~dp0"
net session >nul 2>&1
if %errorlevel% neq 0 (
  powershell -NoProfile -Command "try { Start-Process -FilePath '%~f0' -Verb RunAs -ErrorAction Stop; exit 0 } catch { exit 1 }"
  if not errorlevel 1 exit /b
  echo Running without Administrator - some disk details may be missing.
)
echo.
echo  Reading laptop data, please wait 10-30 seconds...
echo.
powershell -NoProfile -ExecutionPolicy Bypass -File "%~dp0collect.ps1"
start "" "%~dp0report.html"
