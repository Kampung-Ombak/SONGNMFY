@echo off
title SONGNMFY
cd /d "%~dp0"
echo ======================================
echo          SONGNMFY - LOCAL APP
echo ======================================
echo.
echo Starting local server...
start "" http://127.0.0.1:8000/songnmfy/
powershell -NoProfile -ExecutionPolicy Bypass -File "%~dp0START-SONGNMFY.ps1"
pause
