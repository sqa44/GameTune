@echo off
rem Lance GameTune.exe s'il a été compilé, sinon directement depuis les sources (fenêtre via Edge/Chrome)
if exist "%~dp0GameTune.exe" (start "" "%~dp0GameTune.exe") else (start "" powershell.exe -NoProfile -ExecutionPolicy Bypass -WindowStyle Hidden -File "%~dp0src\server.ps1")
