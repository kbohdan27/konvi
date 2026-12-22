@echo off
rem Fallback start if Konvi.exe does not open
start "" powershell -NoProfile -ExecutionPolicy Bypass -STA -WindowStyle Hidden -File "%~dp0convert.ps1" %*
