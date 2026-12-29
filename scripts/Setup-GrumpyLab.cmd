@echo off
setlocal
pushd "%~dp0" || exit /b 1
py -3 -I -B pairing\bootstrap.py %*
set "RC=%errorlevel%"
popd
if "%~1"=="" pause
exit /b %RC%
