@echo off
setlocal
pushd "%~dp0" || exit /b 1
where py >nul 2>nul
if errorlevel 1 (
  echo Requires Python 3.9+ and py / Requer Python 3.9+ e py
  if "%~1"=="" pause
  exit /b 1
)
if /I "%~1"=="--check" (
  py -3 -I -B collector.py --check
) else (
  py -3 -I -B collector.py --setup
)
set "RC=%errorlevel%"
popd
if "%~1"=="" pause
exit /b %RC%
