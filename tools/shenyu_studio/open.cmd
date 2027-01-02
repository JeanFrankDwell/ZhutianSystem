@echo off
setlocal
pushd "%~dp0"
if exist "dist\index.html" goto preview
if exist "node_modules\three\package.json" goto compile
call npm.cmd ci --ignore-scripts --no-fund --no-audit
if errorlevel 1 goto fail
:compile
call npm.cmd run build
if errorlevel 1 goto fail
:preview
set "TARGET=%CD%\dist\index.html"
set "BROWSER="
if exist "%ProgramFiles%\Google\Chrome\Application\chrome.exe" set "BROWSER=%ProgramFiles%\Google\Chrome\Application\chrome.exe"
if not defined BROWSER if exist "%ProgramFiles(x86)%\Google\Chrome\Application\chrome.exe" set "BROWSER=%ProgramFiles(x86)%\Google\Chrome\Application\chrome.exe"
if not defined BROWSER if exist "%LocalAppData%\Google\Chrome\Application\chrome.exe" set "BROWSER=%LocalAppData%\Google\Chrome\Application\chrome.exe"
if not defined BROWSER if exist "%ProgramFiles(x86)%\Microsoft\Edge\Application\msedge.exe" set "BROWSER=%ProgramFiles(x86)%\Microsoft\Edge\Application\msedge.exe"
if not defined BROWSER if exist "%ProgramFiles%\Microsoft\Edge\Application\msedge.exe" set "BROWSER=%ProgramFiles%\Microsoft\Edge\Application\msedge.exe"
if not defined BROWSER if exist "%LocalAppData%\Microsoft\Edge\Application\msedge.exe" set "BROWSER=%LocalAppData%\Microsoft\Edge\Application\msedge.exe"
if defined BROWSER (
	start "" "%BROWSER%" --new-window "%TARGET%"
) else (
	echo Chrome or Edge was not found in the standard install locations.
	echo Open this file manually in a WebGL2-capable browser:
	echo %TARGET%
	pause
	popd
	exit /b 1
)
popd
exit /b 0
:fail
echo Please check Node.js, npm and the build log above.
popd
pause
exit /b 1
