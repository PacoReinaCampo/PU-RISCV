@echo off
cd /d "%~dp0"
make clean %*
exit /b %errorlevel%
