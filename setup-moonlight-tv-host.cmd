@echo off
setlocal
set "ROOT=%~dp0"
set "PS=%SystemRoot%\System32\WindowsPowerShell\v1.0\powershell.exe"
set "ARGS=%*"
if /I "%1"=="--verify-only" set "ARGS=-VerifyOnly"

net session >nul 2>&1
if not "%1"=="--verify-only" if errorlevel 1 (
  "%PS%" -NoProfile -ExecutionPolicy Bypass -Command "Start-Process -FilePath '%~f0' -ArgumentList '%*' -Verb RunAs"
  exit /b 0
)

"%PS%" -NoProfile -ExecutionPolicy Bypass -File "%ROOT%scripts\Install-SamsungTizenMoonlightHost.ps1" %ARGS%
exit /b %ERRORLEVEL%
