@echo off
rem ===========================================================================
rem  JustViewMD - one-click build script
rem
rem  Uses MSVC when a Visual Studio C++ toolchain is present and falls back to
rem  MinGW-w64 otherwise.
rem
rem  The version bumps itself: tools\bump-version.ps1 bumps the last number in
rem  CMakeLists.txt only when the sources that go into the executable changed
rem  since the last successful build, and CMake writes that number into the
rem  resource block, the window title, the update check and the executable's
rem  name.  Every copy of the number therefore comes from that one line, and what
rem  lands in dist\ is JustViewMD_v<version>.exe.
rem
rem  Usage:
rem    build.bat                   release build; bumps if sources changed
rem    build.bat --debug           debug build; never bumps
rem    build.bat --keep-version    rebuild the current version unchanged
rem    build.bat --version 2.0     set the version outright (nothing is bumped)
rem    build.bat --clean           remove the build tree first
rem ===========================================================================
setlocal EnableExtensions

set "ROOT=%~dp0"
set "BUILD_DIR=%ROOT%build"
set "DIST_DIR=%ROOT%dist"
set "BUILD_TYPE=Release"
set "GENERATOR="
set "TOOLCHAIN="
set "KEEP_VERSION=0"
set "SET_VERSION="

:parse_arguments
if "%~1"=="" goto arguments_done
if /i "%~1"=="--debug" (
    set "BUILD_TYPE=Debug"
    shift
    goto parse_arguments
)
if /i "%~1"=="--clean" (
    if exist "%BUILD_DIR%" (
        echo Removing the previous build tree...
        rd /s /q "%BUILD_DIR%"
    )
    shift
    goto parse_arguments
)
if /i "%~1"=="--keep-version" (
    set "KEEP_VERSION=1"
    shift
    goto parse_arguments
)
if /i "%~1"=="--version" (
    if "%~2"=="" (
        echo --version needs a number, for example --version 2.0
        exit /b 2
    )
    set "SET_VERSION=%~2"
    shift
    shift
    goto parse_arguments
)
echo Unknown option: %~1
exit /b 2
:arguments_done

rem ---------------------------------------------------------------------------
rem  The version, from the one place that holds it
rem
rem  auto is the default: the last digit moves only when src\, assets\ or
rem  CMakeLists.txt differ from the build that was last stamped.  A debug build
rem  never bumps, and --keep-version / --version say what to do outright.
rem ---------------------------------------------------------------------------
set "VERSION_MODE=auto"
if "%KEEP_VERSION%"=="1" set "VERSION_MODE=same"
if not "%SET_VERSION%"=="" set "VERSION_MODE=set"
if /i "%BUILD_TYPE%"=="Debug" if "%VERSION_MODE%"=="auto" set "VERSION_MODE=same"

set "VERSION_ARGS=-Mode %VERSION_MODE%"
if not "%SET_VERSION%"=="" set "VERSION_ARGS=%VERSION_ARGS% -Version %SET_VERSION%"

set "VERSION="
for /f "usebackq delims=" %%v in (`powershell -NoProfile -ExecutionPolicy Bypass -File "%ROOT%tools\bump-version.ps1" %VERSION_ARGS%`) do set "VERSION=%%v"
if not defined VERSION goto version_failed
rem Two numbers, or three for a project that carries a patch number.
echo %VERSION%| findstr /r "^[0-9][0-9]*\.[0-9][0-9]*$" >nul
if not errorlevel 1 goto version_ok
echo %VERSION%| findstr /r "^[0-9][0-9]*\.[0-9][0-9]*\.[0-9][0-9]*$" >nul
if errorlevel 1 goto version_failed
:version_ok
set "EXE_NAME=JustViewMD_v%VERSION%.exe"
echo Version %VERSION%  (%EXE_NAME%)

rem ---------------------------------------------------------------------------
rem  Find a compiler
rem ---------------------------------------------------------------------------
where cl.exe >nul 2>nul && goto use_msvc

set "VSWHERE=%ProgramFiles(x86)%\Microsoft Visual Studio\Installer\vswhere.exe"
if not exist "%VSWHERE%" goto try_mingw

set "VSPATH="
for /f "usebackq tokens=*" %%i in (`"%VSWHERE%" -latest -products * -requires Microsoft.VisualStudio.Component.VC.Tools.x86.x64 -property installationPath`) do set "VSPATH=%%i"
if not defined VSPATH goto try_mingw
if not exist "%VSPATH%\VC\Auxiliary\Build\vcvars64.bat" goto try_mingw

echo Using MSVC from "%VSPATH%"
call "%VSPATH%\VC\Auxiliary\Build\vcvars64.bat" >nul
if errorlevel 1 goto try_mingw
goto use_msvc

:use_msvc
set "TOOLCHAIN=MSVC"
where ninja.exe >nul 2>nul && (set "GENERATOR=Ninja") || (set "GENERATOR=Visual Studio 17 2022" & set "EXTRA_ARGS=-A x64")
goto configure

:try_mingw
where g++.exe >nul 2>nul || goto no_toolchain
for /f "delims=" %%i in ('where g++.exe') do set "GXX=%%i" & goto mingw_found
:mingw_found
echo Using MinGW-w64 from "%GXX%"
set "TOOLCHAIN=MinGW"
where ninja.exe >nul 2>nul && (set "GENERATOR=Ninja") || (set "GENERATOR=MinGW Makefiles")
goto configure

rem ---------------------------------------------------------------------------
rem  Configure and build
rem ---------------------------------------------------------------------------
:configure
echo.
echo Configuring (%GENERATOR%, %BUILD_TYPE%)...
cmake -S "%ROOT%." -B "%BUILD_DIR%" -G "%GENERATOR%" %EXTRA_ARGS% -DCMAKE_BUILD_TYPE=%BUILD_TYPE%
if errorlevel 1 goto failed

echo.
echo Building...
cmake --build "%BUILD_DIR%" --config %BUILD_TYPE%
if errorlevel 1 goto failed

rem ---------------------------------------------------------------------------
rem  Collect dist\
rem
rem  Only the executable built just now is copied: the versioned name already
rem  says which release it is, and older builds have no business in dist\.
rem ---------------------------------------------------------------------------
set "BUILT_EXE=%BUILD_DIR%\bin\%EXE_NAME%"
if not exist "%BUILT_EXE%" set "BUILT_EXE=%BUILD_DIR%\bin\%BUILD_TYPE%\%EXE_NAME%"
if not exist "%BUILT_EXE%" goto exe_missing

if not exist "%DIST_DIR%" mkdir "%DIST_DIR%"
copy /Y "%BUILT_EXE%" "%DIST_DIR%\" >nul
if errorlevel 1 goto failed

rem The sources in this build now have a version: stamp them, so the next plain
rem build of the same sources does not bump again.  A failed build never reaches
rem this line, and the stamp lives at the project root so a clean keeps it.
powershell -NoProfile -ExecutionPolicy Bypass -File "%ROOT%tools\bump-version.ps1" -Mode stamp >nul
if errorlevel 1 (
    echo Could not write %ROOT%.version-stamp
    exit /b 1
)

echo.
echo ===========================================================================
echo  Build finished: %TOOLCHAIN%, %BUILD_TYPE%, version %VERSION%
echo ===========================================================================
for %%f in ("%DIST_DIR%\%EXE_NAME%") do echo  %%~ff  (%%~zf bytes)
echo  Single executable: the front end and the WebView2 loader are inside.
echo  Unpacked on first run under %%LOCALAPPDATA%%\JustViewMD\.
echo.
echo  Optional: "%DIST_DIR%\%EXE_NAME%" --register
echo            adds "Open with JustViewMD" to the Explorer context menu.
echo ===========================================================================
exit /b 0

:version_failed
echo.
echo The version could not be read from CMakeLists.txt.
echo Run tools\bump-version.ps1 -Mode same by hand to see what it reports.
exit /b 4

:exe_missing
echo.
echo The build finished but %EXE_NAME% was not found under "%BUILD_DIR%\bin".
exit /b 1

:no_toolchain
echo.
echo No C++ compiler was found.
echo.
echo Install one of these and run build.bat again:
echo   * Visual Studio 2022 Build Tools with the "Desktop development with C++" workload
echo     (winget install Microsoft.VisualStudio.2022.BuildTools)
echo   * MinGW-w64 (winget install BrechtSanders.WinLibs.POSIX.UCRT)
exit /b 3

:failed
echo.
echo Build failed. See the messages above.
exit /b 1
