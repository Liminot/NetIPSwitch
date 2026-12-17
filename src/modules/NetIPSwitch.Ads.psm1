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

function Close-NetIPSwitchAdsResources {
    param($Timer, $Job)
    if ($Timer) {
        try { $Timer.Stop() } catch { }
        try { $Timer.Dispose() } catch { }
    }
    if ($Job) {
        try { Stop-Job -Job $Job -ErrorAction SilentlyContinue } catch { }
        try { Remove-Job -Job $Job -Force -ErrorAction SilentlyContinue } catch { }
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

    $localRoutes = @(Get-AdsRoute -ErrorAction Stop)

    $discoveryAttempts = 0
    $lastDiscoveryError = $null
    $discovered = $null
    for ($attempt = 1; $attempt -le $MaxAttempts; $attempt++) {
        $discoveryAttempts = $attempt
        try {
            $target = @(Get-AdsRoute -All -Address $ControllerIP -Force -ErrorAction Stop |
                Where-Object { $_.Address -eq $ControllerIP } |
                Select-Object -First 1)
            if ($target.Count -gt 0) { $discovered = $target[0]; break }
        } catch {
            $lastDiscoveryError = $_.Exception
        }
        if ($attempt -lt $MaxAttempts) {
            & $Progress 'discovering' $attempt
            Start-Sleep -Milliseconds ($BaseDelayMs * $attempt)
        }
    }

    if ($discovered) {
        $name = [string]$discovered.Name
        $netId = [string]$discovered.NetId
        $address = [string]$discovered.Address
    } else {
        $localByAddress = @($localRoutes | Where-Object { [string]$_.Address -eq $ControllerIP })
        if ($localByAddress.Count -eq 0) {
            if ($lastDiscoveryError) { throw $lastDiscoveryError }
            throw (L 'ads.discovery_failed' @($ControllerIP))
        }
        if ($localByAddress.Count -gt 1) {
            $firstLocal = $localByAddress[0]
            throw (L 'ads.route_conflict' @([string]$firstLocal.Name, [string]$firstLocal.NetId, [string]$firstLocal.Address, [string]$firstLocal.Name, [string]$firstLocal.NetId, [string]$firstLocal.Address))
        }
        $name = [string]$localByAddress[0].Name
        $netId = [string]$localByAddress[0].NetId
        $address = [string]$localByAddress[0].Address
    }

    $exactMatches = @($localRoutes | Where-Object {
        [string]$_.Name -eq $name -and [string]$_.Address -eq $address -and [string]$_.NetId -eq $netId
    })
    $partialMatches = @($localRoutes | Where-Object {
        $nameMatch = [string]$_.Name -eq $name
        $addressMatch = [string]$_.Address -eq $address
        $netIdMatch = [string]$_.NetId -eq $netId
        ($nameMatch -or $addressMatch -or $netIdMatch) -and -not ($nameMatch -and $addressMatch -and $netIdMatch)
    })
    if ($exactMatches.Count -gt 1 -or $partialMatches.Count -gt 0) {
        $conflictRoute = $(if ($exactMatches.Count -gt 0) { $exactMatches[0] } else { $partialMatches[0] })
        throw (L 'ads.route_conflict' @($name, $netId, $address, [string]$conflictRoute.Name, [string]$conflictRoute.NetId, [string]$conflictRoute.Address))
    }

    $routeCreated = $false
    $routeReused = $false
    if ($exactMatches.Count -eq 1) {
        $existing = $exactMatches[0]
        $existingSecure = [bool]$existing.IsSecure
        if ($existingSecure -ne [bool]$SelfSigned) {
            throw (L 'ads.security_conflict' @($name, $netId, $address, $SelfSigned, [string]$existing.Security, $existingSecure))
        }
        $route = $existing
        $routeReused = $true
    } else {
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
        & $Progress 'adding' 1
        Add-AdsRoute @parameters | Out-Null
        $registeredRoutes = @(Get-AdsRoute -ErrorAction Stop)
        $registeredByName = @($registeredRoutes | Where-Object { [string]$_.Name -eq $name })
        if ($registeredByName.Count -eq 0) { throw (L 'ads.no_route_returned') }
        if ($registeredByName.Count -gt 1) {
            $firstRegistered = $registeredByName[0]
            throw (L 'ads.route_conflict' @($name, $netId, $address, [string]$firstRegistered.Name, [string]$firstRegistered.NetId, [string]$firstRegistered.Address))
        }
        $registered = $registeredByName[0]
        if ([string]$registered.Address -ne $address -or [string]$registered.NetId -ne $netId) {
            throw (L 'ads.route_conflict' @($name, $netId, $address, [string]$registered.Name, [string]$registered.NetId, [string]$registered.Address))
        }
        $registeredSecure = [bool]$registered.IsSecure
        if ($registeredSecure -ne [bool]$SelfSigned) {
            throw (L 'ads.security_conflict' @($name, $netId, $address, $SelfSigned, [string]$registered.Security, $registeredSecure))
        }
        $route = $registered
        $routeCreated = $true
    }

    $verificationResults = @()
    $verificationError = $null
    $verificationAttempts = 0
    $verified = $false
    for ($attempt = 1; $attempt -le $MaxAttempts; $attempt++) {
        $verificationAttempts = $attempt
        $quiet = @()
        $attemptVerified = $false
        try {
            $quiet = @($route | Test-AdsRoute -Quiet -ErrorAction Stop)
            $attemptVerified = ($quiet.Count -gt 0)
            foreach ($item in $quiet) {
                if ($item -ne $true) { $attemptVerified = $false }
            }
            $verificationResults += [pscustomobject]@{ Attempt = $attempt; Result = ($quiet -join ','); Success = $attemptVerified }
        } catch {
            $verificationError = $_.Exception
            $verificationResults += [pscustomobject]@{ Attempt = $attempt; Result = 'Exception'; Success = $false; Error = $_.Exception.Message }
        }
        if ($attemptVerified) {
            $verified = $true
            break
        }
        if ($attempt -lt $MaxAttempts) {
            & $Progress 'verifying' $attempt
            Start-Sleep -Milliseconds ($BaseDelayMs * $attempt)
        }
    }

    $first = @($route)[0]
    $verification = [pscustomobject]@{
        Attempts = $verificationAttempts
        Results = $verificationResults
        Error = $(if ($verificationError) { $verificationError.ToString() } else { '' })
    }
    return [pscustomobject]@{
        State = $(if ($verified) { 'Verified' } else { 'VerificationFailed' })
        RouteCreated = $routeCreated
        RouteVerified = $verified
        RouteReused = $routeReused
        Name = [string]$first.Name
        NetId = [string]$first.NetId
        Address = [string]$first.Address
        SelfSigned = [bool]$first.IsSecure
        IsSecure = [bool]$first.IsSecure
        Security = [string]$first.Security
        RemotePersistance = 'Static'
        Verification = $verification
        VerificationAttempts = $verificationAttempts
        DiscoveryAttempts = $discoveryAttempts
        Attempts = $verificationAttempts
    }
}

Export-ModuleMember -Function 'Get-NetIPSwitchAdsCapability', 'Add-NetIPSwitchStaticAdsRoute', 'Close-NetIPSwitchAdsResources'
