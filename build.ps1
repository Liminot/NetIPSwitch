#requires -Version 5.1
<#
    NetIPSwitch 一键出包脚本（构建机需安装 PowerShell 7 或 5.1 + Inno Setup 6）。

    步骤：
      1. 幂等确保 NetIPSwitch.ps1 / installer.iss 为 UTF-8 带 BOM；
      2. 准备简体中文语言文件 ChineseSimplified.isl（从 vendor 复制并补 BOM）；
      3. 查找 ISCC.exe（标准路径 + 注册表 Inno Setup 6_is1 的 InstallLocation）；
      4. 调 ISCC 编译 installer.iss，传入 Wireshark 安装包文件名 define；
      5. 把 vendor 的 Wireshark 安装包复制到 dist，与 setup 组成双文件交付集。

    用法：
      pwsh -NoProfile -ExecutionPolicy Bypass -File build.ps1
      pwsh ... -File build.ps1 -WiresharkInstaller Wireshark-4.6.10-x64.exe
      pwsh ... -File build.ps1 -SkipWiresharkCopy   # 只出 setup，不复制 Wireshark
#>
[CmdletBinding()]
param(
    [string]$WiresharkInstaller,
    [switch]$SkipWiresharkCopy
)

$ErrorActionPreference = 'Stop'
$root   = $PSScriptRoot
$vendor = Join-Path $root 'vendor'
$dist   = Join-Path $root 'dist'

function Ensure-Utf8Bom {
    param([string]$Path)
    if (-not (Test-Path -LiteralPath $Path)) { throw "文件不存在：$Path" }
    $bytes = [System.IO.File]::ReadAllBytes($Path)
    if ($bytes.Length -ge 3 -and $bytes[0] -eq 0xEF -and $bytes[1] -eq 0xBB -and $bytes[2] -eq 0xBF) {
        Write-Host "  BOM 已存在：$Path"
        return
    }
    $out = New-Object byte[] ($bytes.Length + 3)
    $out[0] = 0xEF; $out[1] = 0xBB; $out[2] = 0xBF
    [Array]::Copy($bytes, 0, $out, 3, $bytes.Length)
    [System.IO.File]::WriteAllBytes($Path, $out)
    Write-Host "  已补 BOM：$Path"
}

function Find-ISCC {
    $candidates = @()
    if (${env:ProgramFiles(x86)}) { $candidates += (Join-Path ${env:ProgramFiles(x86)} 'Inno Setup 6\ISCC.exe') }
    if ($env:ProgramFiles)        { $candidates += (Join-Path $env:ProgramFiles 'Inno Setup 6\ISCC.exe') }
    if ($env:LOCALAPPDATA)        { $candidates += (Join-Path $env:LOCALAPPDATA 'Programs\Inno Setup 6\ISCC.exe') }
    foreach ($c in $candidates) { if (Test-Path -LiteralPath $c) { return $c } }

    $regKeys = @(
        'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Uninstall\Inno Setup 6_is1',
        'HKLM:\SOFTWARE\WOW6432Node\Microsoft\Windows\CurrentVersion\Uninstall\Inno Setup 6_is1',
        'HKCU:\SOFTWARE\Microsoft\Windows\CurrentVersion\Uninstall\Inno Setup 6_is1'
    )
    foreach ($rk in $regKeys) {
        if (Test-Path $rk) {
            $loc = (Get-ItemProperty -LiteralPath $rk -ErrorAction SilentlyContinue).InstallLocation
            if ($loc) {
                $p = Join-Path $loc 'ISCC.exe'
                if (Test-Path -LiteralPath $p) { return $p }
            }
        }
    }
    $cmd = Get-Command ISCC.exe -ErrorAction SilentlyContinue
    if ($cmd -and $cmd.Source) { return $cmd.Source }
    return $null
}

Write-Host '== NetIPSwitch 出包 ==' -ForegroundColor Cyan

# 1. BOM
Write-Host '[1/5] 检查 UTF-8 BOM ...'
Ensure-Utf8Bom -Path (Join-Path $root 'NetIPSwitch.ps1')
Ensure-Utf8Bom -Path (Join-Path $root 'installer.iss')

# 2. 语言文件
Write-Host '[2/5] 准备 ChineseSimplified.isl ...'
$vendorIsl = Join-Path $vendor 'ChineseSimplified.isl'
$rootIsl   = Join-Path $root 'ChineseSimplified.isl'
if (Test-Path -LiteralPath $vendorIsl) {
    $b = [System.IO.File]::ReadAllBytes($vendorIsl)
    if (-not ($b.Length -ge 3 -and $b[0] -eq 0xEF -and $b[1] -eq 0xBB -and $b[2] -eq 0xBF)) {
        $bom = [byte[]](0xEF, 0xBB, 0xBF)
        $b = $bom + $b
    }
    [System.IO.File]::WriteAllBytes($rootIsl, $b)
    Write-Host "  已从 vendor 复制并补 BOM：$rootIsl"
} elseif (Test-Path -LiteralPath $rootIsl) {
    Ensure-Utf8Bom -Path $rootIsl
} else {
    throw "缺少 ChineseSimplified.isl（vendor 与项目根目录均未找到）。请先下载该语言文件到 vendor。"
}

# 3. 选择 Wireshark 安装包
Write-Host '[3/5] 选择 Wireshark 安装包 ...'
$wsName = $WiresharkInstaller
if (-not $wsName) {
    $ws = Get-ChildItem -LiteralPath $vendor -Filter 'Wireshark-*-x64.exe' -ErrorAction SilentlyContinue |
          Sort-Object LastWriteTime -Descending | Select-Object -First 1
    if ($ws) { $wsName = $ws.Name }
}
$wsSrc = $null
if ($wsName) {
    $wsSrc = Join-Path $vendor $wsName
    if (-not (Test-Path -LiteralPath $wsSrc)) { throw "vendor 中找不到 Wireshark 安装包：$wsSrc" }
    Write-Host "  使用：$wsName"
} else {
    $wsName = 'Wireshark-4.6.10-x64.exe'
    Write-Warning "vendor 中未找到 Wireshark-*-x64.exe。仍会编译 setup，但双文件交付集不完整；安装时若同目录无 Wireshark 安装包，完成页仅显示文字提示。"
}

# 4. 查找 ISCC 并编译
Write-Host '[4/5] 查找 ISCC.exe 并编译 installer.iss ...'
$iscc = Find-ISCC
if (-not $iscc) {
    $inno = Get-ChildItem -LiteralPath $vendor -Filter 'innosetup-*.exe' -ErrorAction SilentlyContinue |
            Sort-Object LastWriteTime -Descending | Select-Object -First 1
    $hint = if ($inno) { $inno.FullName } else { 'vendor\innosetup-6.7.4.exe' }
    throw "未找到 ISCC.exe。请先手动运行 $hint 安装 Inno Setup 6，然后重新执行 build.ps1。"
}
Write-Host "  ISCC：$iscc"
$issPath = Join-Path $root 'installer.iss'
& $iscc "/DWiresharkInstaller=$wsName" $issPath
if ($LASTEXITCODE -ne 0) { throw "ISCC 编译失败，退出码 $LASTEXITCODE" }
$setup = Join-Path $dist ("NetIPSwitch-Setup-1.0.0.exe")
if (-not (Test-Path -LiteralPath $setup)) { throw "编译完成但未找到输出：$setup" }
Write-Host "  已生成：$setup"

# 5. 复制 Wireshark 到 dist
Write-Host '[5/5] 组装双文件交付集 ...'
if ($SkipWiresharkCopy) {
    Write-Host '  已跳过 Wireshark 复制（-SkipWiresharkCopy）。'
} elseif ($wsSrc) {
    if (-not (Test-Path -LiteralPath $dist)) { New-Item -ItemType Directory -Path $dist | Out-Null }
    Copy-Item -LiteralPath $wsSrc -Destination (Join-Path $dist $wsName) -Force
    Write-Host "  已复制：$wsName -> dist"
} else {
    Write-Warning '  无 Wireshark 安装包可复制，dist 仅含 setup。'
}

Write-Host ''
Write-Host '== 完成。dist 内容： ==' -ForegroundColor Green
Get-ChildItem -LiteralPath $dist | ForEach-Object {
    Write-Host ('  {0}  ({1:N0} bytes)' -f $_.Name, $_.Length)
}
Write-Host '交付：把 dist 内的 NetIPSwitch-Setup-1.0.0.exe 与 Wireshark x64 安装包放在同一目录分发。'