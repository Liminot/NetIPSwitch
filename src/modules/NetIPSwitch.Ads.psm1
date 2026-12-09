function Get-NetIPSwitchAdsCapability {
    $module = Get-Module -ListAvailable -Name 'TcXaeMgmt' | Sort-Object Version -Descending | Select-Object -First 1
    if (-not $module) {
        return [pscustomobject]@{
            Available = $false
            Version = $null
            SupportsSelfSigned = $false
            Message = L 'ads.module_missing'
        }
    }
    Import-Module $module.Path -Force -DisableNameChecking -ErrorAction Stop
    $command = Get-Command -Name 'Add-AdsRoute' -Module 'TcXaeMgmt' -ErrorAction Stop
    return [pscustomobject]@{
        Available = $true
        Version = $module.Version
        SupportsSelfSigned = $command.Parameters.ContainsKey('SelfSigned')
        Message = L 'ads.module_ready' @($module.Version)
    }
}

function Add-NetIPSwitchStaticAdsRoute {
    param(
        [Parameter(Mandatory = $true)][string]$ControllerIP,
        [Parameter(Mandatory = $true)][System.Management.Automation.PSCredential]$Credential,
        [bool]$SelfSigned = $true
    )
    if (-not (Test-ValidIP $ControllerIP)) { throw (L 'ads.invalid_ip') }
    $capability = Get-NetIPSwitchAdsCapability
    if (-not $capability.Available) { throw $capability.Message }
    if ($SelfSigned -and -not $capability.SupportsSelfSigned) {
        throw (L 'ads.unsupported_selfsigned')
    }

    $parameters = @{
        Address = @($ControllerIP)
        Credential = $Credential
        RemotePersistance = 'Static'
        PassThru = $true
        Quiet = $true
        Confirm = $false
        ErrorAction = 'Stop'
    }
    if ($SelfSigned) { $parameters.SelfSigned = $true }
    $route = Add-AdsRoute @parameters
    if (-not $route) { throw (L 'ads.no_route_returned') }

    $verification = @($route | Test-AdsRoute -ErrorAction Stop)
    $verified = $verification.Count -gt 0
    foreach ($item in $verification) {
        if ($item -is [bool]) {
            if (-not $item) { $verified = $false }
        } elseif ($item.PSObject.Properties.Name -contains 'Success') {
            if (-not [bool]$item.Success) { $verified = $false }
        }
    }
    $first = @($route)[0]
    return [pscustomobject]@{
        Name = [string]$first.Name
        NetId = [string]$first.NetId
        Address = [string]$first.Address
        SelfSigned = $SelfSigned
        RemotePersistance = 'Static'
        RouteVerified = $verified
        Verification = $verification
    }
}

Export-ModuleMember -Function 'Get-NetIPSwitchAdsCapability', 'Add-NetIPSwitchStaticAdsRoute'
