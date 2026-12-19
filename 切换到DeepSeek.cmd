@echo off
powershell.exe -NoProfile -ExecutionPolicy Bypass -File "%~dp0Select-Model.ps1" -Provider DeepSeek
if errorlevel 1 pause
