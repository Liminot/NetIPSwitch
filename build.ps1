#requires -Version 5.1
[CmdletBinding()]
param([string]$WiresharkInstaller)

$ErrorActionPreference = 'Stop'
$root = $PSScriptRoot
$vendor = Join-Path $root 'vendor'
$dist = Join-Path $root 'dist'

function Find-ISCC {
    $local = Join-Path $root 'tools\InnoSetup6\ISCC.exe'
    if (Test-Path -LiteralPath $local) { return $local }
    $candidates = @()
    if (${env:ProgramFiles(x86)}) { $candidates += Join-Path ${env:ProgramFiles(x86)} 'Inno Setup 6\ISCC.exe' }
    if ($env:ProgramFiles) { $candidates += Join-Path $env:ProgramFiles 'Inno Setup 6\ISCC.exe' }
    if ($env:LOCALAPPDATA) { $candidates += Join-Path $env:LOCALAPPDATA 'Programs\Inno Setup 6\ISCC.exe' }
    foreach ($candidate in $candidates) {
        if (Test-Path -LiteralPath $candidate) { return $candidate }
    }
    $command = Get-Command ISCC.exe -ErrorAction SilentlyContinue
    if ($command -and $command.Source) { return $command.Source }
    throw '未找到 ISCC.exe；请安装 Inno Setup 6 或准备 tools\InnoSetup6。'
}

function Assert-Utf8Bom {
    param([string]$Path)
    $bytes = [System.IO.File]::ReadAllBytes($Path)
    if ($bytes.Length -lt 3 -or $bytes[0] -ne 0xEF -or $bytes[1] -ne 0xBB -or $bytes[2] -ne 0xBF) {
        throw "PowerShell 5.1 兼容要求 UTF-8 BOM：$Path"
    }
}

Write-Host '== NetIPSwitch 2.1.0 单文件出包 ==' -ForegroundColor Cyan
Write-Host '[1/5] 检查源码语法与编码…'
$sourceFiles = @(Get-ChildItem -LiteralPath (Join-Path $root 'src') -Recurse -File | Where-Object { $_.Extension -in @('.ps1', '.psm1') })
$sourceFiles += Get-Item -LiteralPath (Join-Path $root 'tests\SelfTest.ps1')
foreach ($file in $sourceFiles) {
    Assert-Utf8Bom $file.FullName
    $tokens = $null
    $errors = $null
    [Management.Automation.Language.Parser]::ParseFile($file.FullName, [ref]$tokens, [ref]$errors) | Out-Null
    if ($errors.Count -gt 0) {
        throw ('语法错误：{0}：{1}' -f $file.FullName, (($errors | ForEach-Object { $_.Message }) -join '; '))
    }
}
Assert-Utf8Bom (Join-Path $root 'installer.iss')

Write-Host '[2/5] 检查中文语言文件…'
$language = Join-Path $vendor 'ChineseSimplified.isl'
if (-not (Test-Path -LiteralPath $language)) { throw "缺少 $language" }

Write-Host '[3/5] 验证 Wireshark 官方安装包…'
$name = $WiresharkInstaller
if (-not $name) {
    $latest = Get-ChildItem -LiteralPath $vendor -Filter 'Wireshark-*-x64.exe' -File -ErrorAction SilentlyContinue |
        Sort-Object LastWriteTime -Descending | Select-Object -First 1
    if ($latest) { $name = $latest.Name }
}
if (-not $name) { throw 'vendor 中未找到 Wireshark-*-x64.exe。' }
$wireshark = Join-Path $vendor $name
if (-not (Test-Path -LiteralPath $wireshark)) { throw "找不到 $wireshark" }
$signature = Get-AuthenticodeSignature -LiteralPath $wireshark
if ($signature.Status -ne 'Valid' -or $signature.SignerCertificate.Subject -notmatch 'Wireshark Foundation') {
    throw "Wireshark 签名验证失败：$($signature.Status)；$($signature.SignerCertificate.Subject)"
}
Write-Host "  $name；签名有效"
$adsDll = Join-Path $vendor 'TcXaeMgmt\7.0.270\net462\TwinCAT.Management.dll'
if (-not (Test-Path -LiteralPath $adsDll)) { throw "缺少 TcXaeMgmt 私有模块：$adsDll" }
$adsSignature = Get-AuthenticodeSignature -LiteralPath $adsDll
if ($adsSignature.Status -ne 'Valid') { throw "TcXaeMgmt 签名验证失败：$($adsSignature.Status)" }
Write-Host '  TcXaeMgmt 7.0.270；签名有效'

Write-Host '[4/5] 编译图标启动器与一体化安装包…'
$csc = Join-Path $env:WINDIR 'Microsoft.NET\Framework64\v4.0.30319\csc.exe'
if (-not (Test-Path -LiteralPath $csc)) { throw '未找到 Windows .NET Framework C# 编译器。' }
$buildDir = Join-Path $root 'build'
New-Item -ItemType Directory -Path $buildDir -Force | Out-Null
$launcher = Join-Path $buildDir 'NetIPSwitch.exe'
$icon = Join-Path $root 'assets\NetIPSwitch.ico'
& $csc /nologo /target:winexe /platform:x64 /codepage:65001 /reference:System.Windows.Forms.dll "/win32icon:$icon" "/out:$launcher" (Join-Path $root 'src\Launcher.cs')
if ($LASTEXITCODE -ne 0 -or -not (Test-Path -LiteralPath $launcher)) { throw "启动器编译失败，退出码 $LASTEXITCODE" }
$iscc = Find-ISCC
& $iscc "/DWiresharkInstaller=$name" (Join-Path $root 'installer.iss')
if ($LASTEXITCODE -ne 0) { throw "ISCC 编译失败，退出码 $LASTEXITCODE" }

Write-Host '[5/5] 验证唯一交付文件…'
$setup = Join-Path $dist 'NetIPSwitch-Setup-2.1.0.exe'
if (-not (Test-Path -LiteralPath $setup)) { throw "编译完成但未找到 $setup" }
$item = Get-Item -LiteralPath $setup
Write-Host ('  {0}  ({1:N0} bytes)' -f $item.FullName, $item.Length) -ForegroundColor Green
Write-Host '分发时只发送此 Setup.exe，无需附带 Wireshark。'
