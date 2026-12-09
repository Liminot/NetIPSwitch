' NetIPSwitch hidden launcher.
' Runs NetIPSwitch.bat in the same folder with window style 0 (hidden),
' so no console window flashes before the UAC prompt / GUI appears.
' The .bat keeps its pwsh7-first / powershell-5.1-fallback logic.
' Keep this file ASCII-only (Windows Script Host reads it as ANSI).
Option Explicit

Dim fso, sh, appDir, batPath
Set fso = CreateObject("Scripting.FileSystemObject")
Set sh  = CreateObject("WScript.Shell")

appDir  = fso.GetParentFolderName(WScript.ScriptFullName)
batPath = fso.BuildPath(appDir, "NetIPSwitch.bat")

If fso.FileExists(batPath) Then
    sh.CurrentDirectory = appDir
    ' 0 = hidden window, False = do not wait for the process to finish
    sh.Run """" & batPath & """", 0, False
Else
    MsgBox "NetIPSwitch.bat was not found in:" & vbCrLf & appDir & vbCrLf & vbCrLf & _
           "Please reinstall NetIPSwitch.", vbCritical, "NetIPSwitch"
End If