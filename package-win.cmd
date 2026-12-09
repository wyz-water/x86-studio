@echo off
setlocal
cd /d "%~dp0desktop"
where npm >nul 2>&1
if errorlevel 1 (
  echo Windows Node.js and npm are required to build the portable package.
  pause
  exit /b 1
)
if not exist node_modules\electron\dist\electron.exe (
  call npm install
  if errorlevel 1 goto fail
)
call npm run pack:win
if errorlevel 1 goto fail
echo Open desktop\dist\x86-studio-win-x64 and double-click x86 Studio.exe.
pause
exit /b 0
:fail
echo Packaging failed. See the error above.
pause
exit /b 1
