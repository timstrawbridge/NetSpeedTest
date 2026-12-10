@echo off
setlocal
set SCRIPT=%~dp0lan-speedtest.ps1
if /I "%~1"=="server" (
  powershell.exe -NoProfile -ExecutionPolicy Bypass -File "%SCRIPT%" -Mode server
  exit /b %errorlevel%
)
if /I "%~1"=="client" (
  if "%~2"=="" (
    echo Usage: lan-speedtest.bat client SERVER_IP [duration_seconds] [streams]
    exit /b 1
  )
  set HOST=%~2
  set DUR=%~3
  set STR=%~4
  if "%DUR%"=="" set DUR=15
  if "%STR%"=="" set STR=4
  powershell.exe -NoProfile -ExecutionPolicy Bypass -File "%SCRIPT%" -Mode client -HostName "%HOST%" -Duration %DUR% -Streams %STR%
  exit /b %errorlevel%
)
echo LAN Speed Test
echo.
echo   lan-speedtest.bat server
echo   lan-speedtest.bat client SERVER_IP [duration_seconds] [streams]
