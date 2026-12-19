@echo off
powershell.exe -NoProfile -ExecutionPolicy Bypass -File "%~dp0Select-Model.ps1" -Provider Qwen
if errorlevel 1 pause
