@echo off
rem Build ResinLapse on Windows. Finds Python 3.10+, offers to install it if it is
rem missing, then hands over to build.py. Double-click it or run:  build.bat
rem NOTE: written on Linux and not yet run on Windows.
setlocal EnableExtensions
cd /d "%~dp0"

set "PY_VERSION=3.13.11"
set "PY_DIR=Python313"
set "CHECK=import sys, venv; sys.exit(0 if sys.version_info >= (3, 10) else 1)"

call :find_python
if defined PYTHON goto build

echo Python 3.10 or newer was not found on this computer.
echo This will download Python %PY_VERSION% from python.org and install it for your user account.
set "REPLY="
set /p "REPLY=Install Python %PY_VERSION% now? [y/N] "
if /i not "%REPLY%"=="y" goto no_python

set "ARCH=amd64"
if /i "%PROCESSOR_ARCHITECTURE%"=="ARM64" set "ARCH=arm64"
set "INSTALLER=%TEMP%\python-%PY_VERSION%-%ARCH%.exe"
echo Downloading Python %PY_VERSION% ...
curl -fL -o "%INSTALLER%" "https://www.python.org/ftp/python/%PY_VERSION%/python-%PY_VERSION%-%ARCH%.exe"
if errorlevel 1 (
  echo Download failed.
  goto no_python
)
rem Only run an installer that Windows confirms is signed by the Python Software Foundation.
powershell -NoProfile -Command "$s = Get-AuthenticodeSignature -LiteralPath $env:INSTALLER; if ($s.Status -eq 'Valid' -and $s.SignerCertificate.Subject -like '*Python Software Foundation*') { exit 0 } else { exit 1 }"
if errorlevel 1 (
  echo The downloaded installer is not signed by the Python Software Foundation. Not running it.
  del "%INSTALLER%" >nul 2>&1
  goto no_python
)
echo Installing ...
"%INSTALLER%" /passive InstallAllUsers=0 PrependPath=1 Include_launcher=1
set "RESULT=%ERRORLEVEL%"
del "%INSTALLER%" >nul 2>&1
if not "%RESULT%"=="0" (
  echo The installer failed with code %RESULT%.
  goto no_python
)
call :find_python
if not defined PYTHON (
  echo Python was installed but cannot be found. Open a new window and run build.bat again.
  goto fail
)

:build
echo Using %PYTHON%
%PYTHON% build.py %*
set "RESULT=%ERRORLEVEL%"
echo.
pause
exit /b %RESULT%

:no_python
echo.
echo Python was not installed. Install Python 3.10+ from https://www.python.org/downloads/ and run this again.
:fail
echo.
pause
exit /b 1

rem Sets PYTHON to a working 3.10+ interpreter, or leaves it empty. Running the
rem check (instead of looking for python.exe) skips the Microsoft Store stub.
:find_python
set "PYTHON="
py -3 -c "%CHECK%" >nul 2>&1
if not errorlevel 1 (
  set "PYTHON=py -3"
  exit /b 0
)
python -c "%CHECK%" >nul 2>&1
if not errorlevel 1 (
  set "PYTHON=python"
  exit /b 0
)
if exist "%LocalAppData%\Programs\Python\%PY_DIR%\python.exe" (
  "%LocalAppData%\Programs\Python\%PY_DIR%\python.exe" -c "%CHECK%" >nul 2>&1
  if not errorlevel 1 set PYTHON="%LocalAppData%\Programs\Python\%PY_DIR%\python.exe"
)
exit /b 0
