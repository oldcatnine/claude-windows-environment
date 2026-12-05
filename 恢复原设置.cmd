@echo off
powershell.exe -NoProfile -ExecutionPolicy RemoteSigned -File "%~dp0EnvironmentSwitch.ps1" -Action Restore
pause
