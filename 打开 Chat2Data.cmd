@echo off
powershell.exe -NoProfile -ExecutionPolicy Bypass -File "%~dp0Open-Chat2Data.ps1"
if errorlevel 1 pause
