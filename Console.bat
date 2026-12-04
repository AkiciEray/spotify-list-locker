@echo off
chcp 65001 >nul
title Spotify List Locker - Console
cd /d "%~dp0"
echo Starting Spotify List Locker with a visible console...
echo Error messages will appear in this window.
echo.
powershell.exe -NoProfile -ExecutionPolicy Bypass -Sta -File "%~dp0SpotifyListLockerApp.ps1"
echo.
echo The app has closed.
pause
