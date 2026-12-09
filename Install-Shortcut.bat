@echo off
rem Portable: shortcut points to this folder (USB or any path). Keep ASCII only.
setlocal
set "APPDIR=%~dp0"
if "%APPDIR:~-1%"=="\" set "APPDIR=%APPDIR:~0,-1%"

powershell.exe -NoProfile -ExecutionPolicy Bypass -Command "$appdir=$env:APPDIR; if(-not $appdir){$appdir='%APPDIR%'}; $ps1=Join-Path $appdir 'NetIPSwitch.ps1'; if(-not (Test-Path -LiteralPath $ps1)){Write-Host ('Not found: '+$ps1); exit 1}; $d=[Environment]::GetFolderPath('Desktop'); $pwsh=@((Join-Path $env:ProgramFiles 'PowerShell\7\pwsh.exe'),(Join-Path $env:LOCALAPPDATA 'Microsoft\WindowsApps\pwsh.exe')) | Where-Object { Test-Path -LiteralPath $_ } | Select-Object -First 1; if(-not $pwsh){ $c=Get-Command pwsh.exe -ErrorAction SilentlyContinue; if($c){$pwsh=$c.Source} }; $target=if($pwsh){$pwsh}else{'C:\Windows\System32\WindowsPowerShell\v1.0\powershell.exe'}; $w=New-Object -ComObject WScript.Shell; $lnk=Join-Path $d 'NetIPSwitch.lnk'; $s=$w.CreateShortcut($lnk); $s.TargetPath=$target; $s.Arguments=('-NoProfile -ExecutionPolicy Bypass -File \"'+$ps1+'\"'); $s.WorkingDirectory=$appdir; $s.IconLocation='C:\Windows\System32\netshell.dll,0'; $s.Description='IPv4 Quick Switch'; $s.Save(); Write-Host ('Shortcut created: '+$lnk); Write-Host ('Target: '+$target); Write-Host ('Script: '+$ps1)"

echo.
echo Shortcut created. Rename it on the Desktop if you like.
pause
