@echo off
rem Builds build\gun-locker.asi and build\dump_icons.exe.
rem usage: build.cmd <folder with vise.hpp, from the VISE SDK>
setlocal
for /f "usebackq delims=" %%i in (`"%ProgramFiles(x86)%\Microsoft Visual Studio\Installer\vswhere.exe" -latest -products * -property installationPath`) do call "%%i\VC\Auxiliary\Build\vcvars64.bat" >nul
set SDK=%~f1
cd /d "%~dp0"
if not exist build mkdir build
set FLAGS=/nologo /std:c++20 /O2 /EHsc /MT /permissive- /utf-8 /DNOMINMAX /DWIN32_LEAN_AND_MEAN /Fobuild\
rc /nologo /fo build\fonts.res plugin\fonts.rc || exit /b 1
cl %FLAGS% /W3 /c plugin\ttpf.cpp || exit /b 1
cl %FLAGS% /W4 /c plugin\game_icons.cpp || exit /b 1
cl %FLAGS% /W4 /LD /I "%SDK%" plugin\plugin.cpp build\game_icons.obj build\ttpf.obj build\fonts.res /Fe:build\gun-locker.asi /link user32.lib shell32.lib || exit /b 1
cl %FLAGS% /W4 tools\dump_icons.cpp build\game_icons.obj build\ttpf.obj /Fe:build\dump_icons.exe /link shell32.lib || exit /b 1
