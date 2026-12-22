@echo off
powershell -NoProfile -ExecutionPolicy Bypass -File "%~dp0scripts\Defense-Local.ps1" -Stop
pause
