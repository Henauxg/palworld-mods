@echo off
powershell -NoProfile -ExecutionPolicy Bypass -File "%~dp0stash\tools\deploy.ps1"
powershell -NoProfile -ExecutionPolicy Bypass -File "%~dp0travel\tools\deploy.ps1"
pause
