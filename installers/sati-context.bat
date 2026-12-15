@echo off
setlocal
rem Drag a project folder onto this file, or double click and type its path.
set "INSTALLER=%~dp0sati-context.ps1"
set "PROJECT=%~1"

if defined PROJECT goto menu
echo Project folder:
set /p "PROJECT=> "
if not defined PROJECT goto end

:menu
set "PROJECT=%PROJECT:"=%"
echo.
echo Project: "%PROJECT%"
echo   1 = install    2 = update    3 = uninstall    Enter = quit
set "CHOICE="
set /p "CHOICE=> "
set "ACTION="
if "%CHOICE%"=="1" set "ACTION=install"
if "%CHOICE%"=="2" set "ACTION=update"
if "%CHOICE%"=="3" set "ACTION=uninstall"
if not defined ACTION goto end
powershell -NoProfile -ExecutionPolicy Bypass -File "%INSTALLER%" %ACTION% -ProjectPath "%PROJECT%"

:end
echo.
pause
