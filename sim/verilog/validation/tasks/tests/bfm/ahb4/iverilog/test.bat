@echo off
cd /d "%~dp0"
make test %*
exit /b %errorlevel%
