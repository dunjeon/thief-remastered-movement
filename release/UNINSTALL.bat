@echo off
rem Thief Movement - uninstaller for Thief: The Dark Project Remastered
cd /d "%~dp0"
powershell -NoProfile -ExecutionPolicy Bypass -File "%~dp0installer\install.ps1" uninstall %*
echo.
pause
