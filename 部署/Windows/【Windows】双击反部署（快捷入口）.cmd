@echo off
rem ASCII source; select exactly one package carrying this action marker.
setlocal DisableDelayedExpansion
set "shortcut_target="
set "shortcut_count=0"
for /d %%D in ("%~dp0*.ps1") do (
  if exist "%%~fD\undeployment.entry" if exist "%%~fD\%%~nxD" if not exist "%%~fD\%%~nxD\" (
    set /a shortcut_count+=1 >nul
    set "shortcut_target=%%~fD\%%~nxD"
  )
)
if not "%shortcut_count%"=="1" goto shortcut_missing
set "shortcut_engine=%SystemRoot%\System32\WindowsPowerShell\v1.0\powershell.exe"
if defined PROCESSOR_ARCHITEW6432 if exist "%SystemRoot%\Sysnative\WindowsPowerShell\v1.0\powershell.exe" set "shortcut_engine=%SystemRoot%\Sysnative\WindowsPowerShell\v1.0\powershell.exe"
if not exist "%shortcut_engine%" goto shortcut_host_missing
"%shortcut_engine%" -NoLogo -NoProfile -ExecutionPolicy Bypass -File "%shortcut_target%" %*
set "shortcut_result=%errorlevel%"
if "%~1"=="" if not "%shortcut_result%"=="0" pause
endlocal & exit /b %shortcut_result%
:shortcut_missing
>&2 echo Expected exactly one matching marked PowerShell script package.
if "%~1"=="" pause
endlocal & exit /b 1
:shortcut_host_missing
>&2 echo Windows PowerShell was not found in the system directory.
if "%~1"=="" pause
endlocal & exit /b 1
