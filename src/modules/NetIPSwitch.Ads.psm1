function Resolve-NetIPSwitchAdsModulePath {
    param([string]$AppDir = '', [string]$ModulePath = '')
    if ($ModulePath) {
        if (-not (Test-Path -LiteralPath $ModulePath -PathType Leaf)) { throw "模块文件不存在：$ModulePath" }
        return $ModulePath
    }
    if ($AppDir) {
        foreach ($relativePath in @('modules\TcXaeMgmt\7.0.270\TcXaeMgmt.psd1', 'vendor\TcXaeMgmt\7.0.270\TcXaeMgmt.psd1')) {
            $privateModule = Join-Path $AppDir $relativePath
            if (Test-Path -LiteralPath $privateModule -PathType Leaf) { return $privateModule }
        }
    }
    $module = Get-Module -ListAvailable -Name 'TcXaeMgmt' | Sort-Object Version -Descending | Select-Object -First 1
    if ($module) { return $module.Path }
    return ''
}

function Get-NetIPSwitchAdsCapability {
    param([string]$AppDir = '', [string]$ModulePath = '')
    $path = Resolve-NetIPSwitchAdsModulePath -AppDir $AppDir -ModulePath $ModulePath
    if (-not $path) {
        return [pscustomobject]@{
            Available = $false
            ModuleAvailable = $false
            RouterAvailable = $false
            Version = $null
            SupportsSelfSigned = $false
            ModulePath = ''
            Message = L 'ads.module_missing'
        }
    }
    if ($PSVersionTable.PSEdition -eq 'Desktop' -and $path -like '*7.0.270\TcXaeMgmt.psd1') {
        foreach ($dependency in @('System.Buffers.dll', 'TwinCAT.Management.dll')) {
            $signedAssembly = Join-Path (Split-Path -Parent $path) ('net462\' + $dependency)
            if (Test-Path -LiteralPath $signedAssembly) {
                [void][Reflection.Assembly]::UnsafeLoadFrom($signedAssembly)
            }
        }
    }
    Import-Module $path -Force -DisableNameChecking -ErrorAction Stop
    $command = Get-Command -Name 'Add-AdsRoute' -Module 'TcXaeMgmt' -ErrorAction Stop
    $loaded = Get-Module -Name 'TcXaeMgmt' | Select-Object -First 1
    $router = Get-Service -Name 'TcSysSrv' -ErrorAction SilentlyContinue
    $routerAvailable = ($router -and $router.Status -eq 'Running')
    if (-not $routerAvailable) {
        $routerProcess = Get-Process -Name 'TcSysSrv', 'TcpIpRouter' -ErrorAction SilentlyContinue
        $routerAvailable = [bool]$routerProcess
    }
    return [pscustomobject]@{
        Available = [bool]$routerAvailable
        ModuleAvailable = $true
        RouterAvailable = [bool]$routerAvailable
        Version = $loaded.Version
        SupportsSelfSigned = $command.Parameters.ContainsKey('SelfSigned')
        ModulePath = $path
        Message = $(if ($routerAvailable) { L 'ads.module_ready' @($loaded.Version) } else { L 'ads.router_missing' })
    }
}

function Add-NetIPSwitchStaticAdsRoute {
    param(
        [Parameter(Mandatory = $true)][string]$ControllerIP,
        [Parameter(Mandatory = $true)][System.Management.Automation.PSCredential]$Credential,
        [bool]$SelfSigned = $false,
        [string]$AppDir = '',
        [string]$ModulePath = '',
        [scriptblock]$Progress = {},
        [int]$MaxAttempts = 3,
        [int]$BaseDelayMs = 1000
    )
    if (-not (Test-ValidIP $ControllerIP)) { throw (L 'ads.invalid_ip') }
    $capability = Get-NetIPSwitchAdsCapability -AppDir $AppDir -ModulePath $ModulePath
    if (-not $capability.Available) { throw $capability.Message }
    if ($SelfSigned -and -not $capability.SupportsSelfSigned) {
        throw (L 'ads.unsupported_selfsigned')
    }

    $lastError = $null
    for ($attempt = 1; $attempt -le $MaxAttempts; $attempt++) {
        try {
            $target = @(Get-AdsRoute -All -Address $ControllerIP -Force -ErrorAction Stop |
                Where-Object { $_.Address -eq $ControllerIP } |
                Select-Object -First 1)
            if ($target.Count -eq 0) { throw (L 'ads.discovery_failed' @($ControllerIP)) }
            $name = [string]$target[0].Name
            $netId = [string]$target[0].NetId
            $address = [string]$target[0].Address

            $existing = @(Get-AdsRoute -Name $name -ErrorAction SilentlyContinue |
                Where-Object { $_.Address -eq $address } |
                Select-Object -First 1)
            if ($existing.Count -eq 0) {
                $parameters = @{
                    Name = $name
                    NetId = $netId
                    IPOrHostName = $address
                    Credential = $Credential
                    Quiet = $true
                    Confirm = $false
                    ErrorAction = 'Stop'
                }
                if ($SelfSigned) { $parameters.SelfSigned = $true }
                & $Progress 'adding' $attempt
                Add-AdsRoute @parameters | Out-Null
            }
            & $Progress 'verifying' $attempt
            $route = @(Get-AdsRoute -Name $name -ErrorAction Stop | Select-Object -First 1)
            if ($route.Count -eq 0) { throw (L 'ads.no_route_returned') }
            $verification = @($route | Test-AdsRoute -ErrorAction Stop)
            $verified = $verification.Count -gt 0
            foreach ($item in $verification) {
                if ($item -is [bool]) {
                    if (-not $item) { $verified = $false }
                } elseif ($item.PSObject.Properties.Name -contains 'Success') {
                    if (-not [bool]$item.Success) { $verified = $false }
                }
            }
            if (-not $verified) { throw (L 'ads.verify_failed') }
            $first = @($route)[0]
            return [pscustomobject]@{
                Name = [string]$first.Name
                NetId = [string]$first.NetId
                Address = [string]$first.Address
                SelfSigned = $SelfSigned
                RemotePersistance = 'Static'
                RouteVerified = $true
                Verification = $verification
                Attempts = $attempt
            }
        } catch {
            $lastError = $_.Exception
            if ($attempt -lt $MaxAttempts) {
                & $Progress 'retrying' $attempt
                Start-Sleep -Milliseconds ($BaseDelayMs * $attempt)
            }
        }
    }
    throw $lastError
}

Export-ModuleMember -Function 'Get-NetIPSwitchAdsCapability', 'Add-NetIPSwitchStaticAdsRoute'
