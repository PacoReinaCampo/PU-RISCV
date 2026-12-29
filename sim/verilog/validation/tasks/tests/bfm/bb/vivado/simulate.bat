@echo off
cd /d "%~dp0"
make simulate %*
exit /b %errorlevel%
