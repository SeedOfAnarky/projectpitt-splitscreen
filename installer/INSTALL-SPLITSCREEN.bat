@echo off
REM Installs the Project P.I.T.T local split-screen co-op mod.
REM Run this from your Project P.I.T.T folder, next to projectpitt.exe.
setlocal
set "PS=%~dp0ProjectPITT-SplitScreen-Mod\Install-SplitScreen.ps1"
if not exist "%PS%" (
  echo.
  echo Could not find ProjectPITT-SplitScreen-Mod\Install-SplitScreen.ps1
  echo.
  echo Extract the whole ZIP into your Project P.I.T.T folder, keeping the
  echo ProjectPITT-SplitScreen-Mod folder next to this file.
  echo.
  pause
  exit /b 1
)
powershell -NoProfile -ExecutionPolicy Bypass -File "%PS%"
echo.
pause
