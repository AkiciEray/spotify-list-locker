' Spotify List Locker - silent launcher
' Double-click this file to start the modern interface (SpotifyListLockerApp.ps1).
Option Explicit

Dim shell, fso, here, ps1, cmd
Set shell = CreateObject("WScript.Shell")
Set fso = CreateObject("Scripting.FileSystemObject")

here = fso.GetParentFolderName(WScript.ScriptFullName)
ps1 = here & "\SpotifyListLockerApp.ps1"

If Not fso.FileExists(ps1) Then
    MsgBox "SpotifyListLockerApp.ps1 was not found:" & vbCrLf & ps1, 16, "Spotify List Locker"
    WScript.Quit 1
End If

cmd = "powershell.exe -NoProfile -ExecutionPolicy Bypass -WindowStyle Hidden -Sta -File " & Chr(34) & ps1 & Chr(34)
shell.Run cmd, 0, False
