@echo off
setlocal
cd /d "%~dp0"
if not exist "ipatool.exe" (
  echo ipatool.exe not found in %~dp0
  pause
  exit /b 1
)
start "" powershell.exe -NoProfile -ExecutionPolicy Bypass -WindowStyle Hidden -File "%~dp0OldAppDownloader.ps1"
endlocal
