@echo off
setlocal
title Collect Autopilot HWID
echo Running Autopilot HWID collection... 
powershell -NoLogo -NoProfile -ExecutionPolicy Bypass -File "%~dp0Collect-AutopilotHWID.ps1"
echo.
echo Done! If any errors appeared above, snap a photo before closing.
pause
