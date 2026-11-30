@echo off
setlocal DisableDelayedExpansion
set "ZHIXU_BOOTSTRAP=%~dp0Zhixu\Scripts\bootstrap.ps1"
set "ZHIXU_POWERSHELL=%SystemRoot%\Sysnative\WindowsPowerShell\v1.0\powershell.exe"
if not exist "%ZHIXU_POWERSHELL%" set "ZHIXU_POWERSHELL=%SystemRoot%\System32\WindowsPowerShell\v1.0\powershell.exe"
if not exist "%ZHIXU_POWERSHELL%" (
    >&2 echo Windows PowerShell 5.1 was not found: "%ZHIXU_POWERSHELL%"
    exit /b 1
)
if not exist "%ZHIXU_BOOTSTRAP%" (
    >&2 echo The bundled launcher was not found: "%ZHIXU_BOOTSTRAP%"
    exit /b 1
)
rem Process-only execution policy for this fixed, bundled bootstrap.
"%ZHIXU_POWERSHELL%" -NoLogo -NoProfile -ExecutionPolicy Bypass -File "%ZHIXU_BOOTSTRAP%" -Mode build
exit /b %errorlevel%
