@echo off
setlocal
cd /d "%~dp0desktop"
where npm >nul 2>&1
if errorlevel 1 (
  echo Install Node.js LTS for Windows first: https://nodejs.org/
  pause
  exit /b 1
)
if not exist node_modules\electron\dist\electron.exe (
  call npm install
  if errorlevel 1 (
    pause
    exit /b 1
  )
)
call npm start
if errorlevel 1 pause
