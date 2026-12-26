@echo off
setlocal
if "%~1"=="" (
  echo Choose one target: hds.cmd hp ^| emu ^| web ^| google ^| beta
  exit /b 2
)
powershell.exe -NoProfile -ExecutionPolicy Bypass -File "%~dp0tool\hds_run.ps1" %*
exit /b %ERRORLEVEL%
