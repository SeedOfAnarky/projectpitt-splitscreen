@echo off
REM Restores the original game data saved before the mod was installed.
setlocal
set "PS=%~dp0ProjectPITT-SplitScreen-Mod\Uninstall-SplitScreen.ps1"
if not exist "%PS%" (
  echo.
  echo Could not find ProjectPITT-SplitScreen-Mod\Uninstall-SplitScreen.ps1
  echo.
  pause
  exit /b 1
)
powershell -NoProfile -ExecutionPolicy Bypass -File "%PS%"
echo.
pause
