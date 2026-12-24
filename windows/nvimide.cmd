@echo off
rem nvimide            proyecto actual, o la lista de repos si no estas en uno
rem nvimide carpeta    abre esa carpeta
rem nvimide archivo    abre ese archivo con las carpetas de su proyecto
setlocal
set "NV=nvim"
where nvim >nul 2>nul || set "NV=%ProgramFiles%\Neovim\bin\nvim.exe"
if "%~1"=="" goto proyecto
if exist "%~1\" goto carpeta
:proyecto
"%NV%" +Ide %*
exit /b
:carpeta
"%NV%" %*
