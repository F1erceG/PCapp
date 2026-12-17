@echo off
rem Double-click to build PC-Tuner-portable.zip next to the app folder.
powershell.exe -NoProfile -ExecutionPolicy Bypass -File "%~dp0Make portable zip.ps1"
pause
