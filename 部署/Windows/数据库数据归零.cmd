@echo off
rem Launch the academic database reset in the current console.
setlocal DisableDelayedExpansion
powershell.exe -NoLogo -NoProfile -ExecutionPolicy Bypass -File "%~dp0database-reset.ps1"
set "reset_result=%ERRORLEVEL%"
if not "%reset_result%"=="0" pause
endlocal & exit /b %reset_result%
