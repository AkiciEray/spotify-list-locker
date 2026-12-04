@echo off
rem Stops Spotify List Locker (interface or legacy tray version).
powershell.exe -NoProfile -ExecutionPolicy Bypass -Command "Get-CimInstance Win32_Process | Where-Object { $_.Name -eq 'powershell.exe' -and $_.ProcessId -ne $PID -and ($_.CommandLine -like '*SpotifyListLockerApp.ps1*' -or $_.CommandLine -like '*SpotifyListLockerTray.ps1*') } | ForEach-Object { Stop-Process -Id $_.ProcessId -Force -ErrorAction SilentlyContinue }"
echo Spotify List Locker stopped.
ping -n 2 127.0.0.1 >nul
