param([switch]$SelfTest)

$ErrorActionPreference = 'Stop'
$appDir = Split-Path -Parent $PSScriptRoot

if ($SelfTest) {
    & (Join-Path $appDir 'tests\SelfTest.ps1')
    exit $LASTEXITCODE
}

Import-Module (Join-Path $PSScriptRoot 'modules\NetIPSwitch.Common.psm1') -Force -DisableNameChecking
Initialize-NetIPSwitchLocalization -AppDir $appDir

$identity = [Security.Principal.WindowsIdentity]::GetCurrent()
$principal = New-Object Security.Principal.WindowsPrincipal -ArgumentList @($identity)
if (-not $principal.IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)) {
    try {
        $exeName = $(if ($PSVersionTable.PSEdition -eq 'Core') { 'pwsh.exe' } else { 'powershell.exe' })
        $exe = Join-Path $PSHOME $exeName
        $arguments = @('-NoProfile', '-ExecutionPolicy', 'Bypass', '-WindowStyle', 'Hidden', '-File', ('"{0}"' -f $PSCommandPath))
        Start-Process -FilePath $exe -Verb RunAs -ArgumentList $arguments | Out-Null
        exit 0
    } catch {
        Add-Type -AssemblyName System.Windows.Forms
        [System.Windows.Forms.MessageBox]::Show((L 'app.admin_cancelled'), (L 'app.title'),
            [System.Windows.Forms.MessageBoxButtons]::OK, [System.Windows.Forms.MessageBoxIcon]::Information) | Out-Null
        exit 1
    }
}

$state = $null
try {
    foreach ($name in @('Network', 'Discovery', 'Ads')) {
        Import-Module (Join-Path $PSScriptRoot ('modules\NetIPSwitch.' + $name + '.psm1')) -Force -DisableNameChecking
    }
    $state = Initialize-NetIPSwitchState -AppDir $appDir
    $config = Get-NetIPSwitchConfig -State $state
    Initialize-NetIPSwitchLocalization -AppDir $appDir -Language ([string]$config.language)
    $dependency = Get-NetIPSwitchDependencyStatus -Configured ([string]$config.tsharkPath)
    if ($dependency.TsharkPath -and $dependency.TsharkPath -ne $config.tsharkPath) {
        $config.tsharkPath = $dependency.TsharkPath
        Save-NetIPSwitchConfig -State $state -Config $config
    }
    Write-NetIPSwitchLog -State $state -Message ('程序启动；PowerShell ' + $PSVersionTable.PSVersion + '；' + $dependency.Message)
    . (Join-Path $PSScriptRoot 'ui\MainForm.ps1')
    Show-NetIPSwitchMainForm -State $state -Config $config
    exit 0
} catch {
    if ($state) { Write-NetIPSwitchLog -State $state -Level 'ERROR' -Message ('启动失败：' + $_.Exception.ToString()) }
    Add-Type -AssemblyName System.Windows.Forms
    $detail = $(if ($state) { [Environment]::NewLine + (L 'app.log_path' @($state.LogFile)) } else { '' })
    [System.Windows.Forms.MessageBox]::Show((L 'app.start_failed' @($_.Exception.Message)) + $detail, (L 'app.title'),
        [System.Windows.Forms.MessageBoxButtons]::OK, [System.Windows.Forms.MessageBoxIcon]::Error) | Out-Null
    exit 1
}
