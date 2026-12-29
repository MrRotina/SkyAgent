@echo off
setlocal EnableExtensions DisableDelayedExpansion
rem Use an existing MSVC Developer Command Prompt only. Never install or elevate.
if not defined TEMP goto unavailable
if not defined VCToolsInstallDir goto unavailable
if not defined VSCMD_ARG_HOST_ARCH goto unavailable
if not defined VSCMD_ARG_TGT_ARCH goto unavailable
set "compiler=%VCToolsInstallDir%bin\Host%VSCMD_ARG_HOST_ARCH%\%VSCMD_ARG_TGT_ARCH%\cl.exe"
if not exist "%compiler%" goto unavailable
if not exist "%~dp0Fixture.cpp" goto unavailable
set "scratch=%TEMP%\SkyAgentM6-%RANDOM%-%RANDOM%"
mkdir "%scratch%" 2>nul || goto unavailable
pushd "%scratch%" || goto unavailable
set "CL="
set "_CL_="
set "LINK="
set "_LINK_="
set "rc=1"
"%compiler%" /nologo /std:c++17 /EHsc /W4 /D_WIN32_WINNT=0x0A00 "%~dp0Fixture.cpp" /FeFixture.exe user32.lib gdi32.lib 1>&2
if errorlevel 1 goto finish
".\Fixture.exe" 1>&2
if errorlevel 1 goto finish
".\Fixture.exe" --prompt
if errorlevel 1 goto finish
set "rc=0"
:finish
if exist Fixture.obj del /q Fixture.obj
if exist Fixture.exe del /q Fixture.exe
popd
rmdir "%scratch%" 2>nul || echo Temporary build directory remains. 1>&2
if not "%rc%"=="0" echo Synthetic fixture failed. Discard this run. 1>&2
exit /b %rc%
:unavailable
echo Require an existing MSVC Developer Command Prompt, Windows SDK and writable TEMP. 1>&2
exit /b 2
