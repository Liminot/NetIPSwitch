$script:NetSnap = $null

function Format-LinkSpeed {
    param($Bits)
    $value = 0.0
    if ($null -ne $Bits) { try { $value = [double]$Bits } catch { $value = 0 } }
    if ($value -le 0 -or $value -gt 1e15) { return '0 bps' }
    if ($value -ge 1e9) { return ('{0:0.##} Gbps' -f ($value / 1e9)) }
    if ($value -ge 1e6) { return ('{0:0.##} Mbps' -f ($value / 1e6)) }
    if ($value -ge 1e3) { return ('{0:0.##} Kbps' -f ($value / 1e3)) }
    return ([string][int]$value + ' bps')
}

function Get-AdapterRawFast {
    $namespace = 'root/StandardCimv2'
    $connections = @{}
    foreach ($adapter in @(Get-CimInstance Win32_NetworkAdapter -ErrorAction SilentlyContinue)) {
        if ($null -ne $adapter.InterfaceIndex) { $connections[[int]$adapter.InterfaceIndex] = $adapter }
    }
    $rows = @()
    foreach ($adapter in @(Get-CimInstance -Namespace $namespace -ClassName MSFT_NetAdapter -ErrorAction SilentlyContinue)) {
        if ($adapter.Virtual -or -not $adapter.HardwareInterface) { continue }
        $index = [int]$adapter.InterfaceIndex
        $windowsAdapter = $connections[$index]
        $name = $(if ($windowsAdapter -and $windowsAdapter.NetConnectionID) { [string]$windowsAdapter.NetConnectionID } else { [string]$adapter.InterfaceName })
        $mac = $(if ($windowsAdapter -and $windowsAdapter.MACAddress) { ([string]$windowsAdapter.MACAddress -replace ':', '-') } else { '' })
        $rows += [pscustomobject]@{
            ifIndex = $index
            Name = $name
            MacAddress = $mac
            InterfaceDescription = [string]$adapter.InterfaceDescription
            Status = $(if ([int]$adapter.MediaConnectState -eq 1) { 'Up' } else { 'Disconnected' })
            LinkSpeed = Format-LinkSpeed $adapter.Speed
        }
    }
    return $rows
}

function Get-AdapterRaw {
    param([bool]$IncludeVirtual)
    if (-not $IncludeVirtual) {
        try {
            $fast = @(Get-AdapterRawFast)
            if ($fast.Count -gt 0) { return $fast }
        } catch { }
    }
    if ($IncludeVirtual) {
        return @(Get-NetAdapter -ErrorAction SilentlyContinue | Where-Object { $_.Status -ne 'Not Present' })
    }
    return @(Get-NetAdapter -Physical -ErrorAction SilentlyContinue | Where-Object { $_.Status -ne 'Not Present' })
}

function Get-AdapterDisplayText {
    param($Adapter, $Config)
    $nick = ''
    $key = Normalize-Mac $Adapter.MacAddress
    if (-not $key -and $Adapter.Mac) { $key = Normalize-Mac $Adapter.Mac }
    if (-not $key -and $Adapter.MacAddress) { $key = Normalize-Mac $Adapter.MacAddress }
    if ($key -and $Config -and $Config.nicknames -and $Config.nicknames.ContainsKey($key)) { $nick = [string]$Config.nicknames[$key] }
    $label = $(if ($nick) { '[' + $nick + '] ' + [string]$Adapter.Name } else { [string]$Adapter.Name })
    $shortMac = ''
    if ($key -and $key.Length -ge 4) { $shortMac = $key.Substring($key.Length - 4) }
    return $label + ' ·…' + $shortMac + '· ' + $(if ($Adapter.Status -eq 'Up') { L 'status.connected' } else { L 'status.disconnected' })
}

function Get-AdapterList {
    param([bool]$IncludeVirtual, $Config)
    $all = @(Get-AdapterRaw -IncludeVirtual $IncludeVirtual)
    $output = @()
    foreach ($adapter in $all) {
        $output += [pscustomobject]@{
            Index = [int]$adapter.ifIndex
            Name = [string]$adapter.Name
            Mac = [string]$adapter.MacAddress
            Desc = [string]$adapter.InterfaceDescription
            Status = [string]$adapter.Status
            Speed = [string]$adapter.LinkSpeed
            Text = Get-AdapterDisplayText -Adapter $adapter -Config $Config
        }
    }
    return @($output | Sort-Object -Property @{ Expression = { if ($_.Status -eq 'Up') { 0 } else { 1 } } }, Index)
}

function Select-PreferredAdapter {
    param($Adapters, $Config)
    $byMac = $null
    if ($Config.lastMac) {
        $lastMac = Normalize-Mac $Config.lastMac
        $matches = @($Adapters | Where-Object { (Normalize-Mac $_.Mac) -eq $lastMac } | Select-Object -First 1)
        if ($matches.Count -gt 0) { $byMac = $matches[0] }
    }
    $rememberedWireless = $byMac -and $byMac.Desc -match 'Wi-?Fi|Wireless|WLAN|802\.11'
    if ($byMac -and $byMac.Status -eq 'Up' -and -not $rememberedWireless) {
        return @{ Item = $byMac; Reason = L 'network.remembered_up' @($byMac.Name) }
    }
    $up = @($Adapters | Where-Object { $_.Status -eq 'Up' -and $_.Desc -notmatch 'Wi-?Fi|Wireless|WLAN|802\.11' } | Select-Object -First 1)
    if ($up.Count -gt 0) {
        if ($byMac -and $byMac.Index -ne $up[0].Index) {
            $reason = $(if ($rememberedWireless) { L 'network.prefer_wired' @($up[0].Name) } else { L 'network.remembered_offline_use_wired' @($up[0].Name) })
            return @{ Item = $up[0]; Reason = $reason }
        }
        return @{ Item = $up[0]; Reason = L 'network.auto_wired' @($up[0].Name) }
    }
    if ($Config.preferDescription) {
        $keyword = [string]$Config.preferDescription
        $matches = @($Adapters | Where-Object { $_.Desc -like ('*' + $keyword + '*') } | Select-Object -First 1)
        if ($matches.Count -gt 0) { return @{ Item = $matches[0]; Reason = L 'network.description_match' @($matches[0].Name) } }
    }
    if ($byMac -and $byMac.Status -eq 'Up') {
        return @{ Item = $byMac; Reason = L 'network.fallback' @($byMac.Name) }
    }
    if ($byMac) { return @{ Item = $byMac; Reason = L 'network.remembered_offline' @($byMac.Name) } }
    $anyUp = @($Adapters | Where-Object { $_.Status -eq 'Up' } | Select-Object -First 1)
    if ($anyUp.Count -gt 0) { return @{ Item = $anyUp[0]; Reason = L 'network.fallback' @($anyUp[0].Name) } }
    $first = @($Adapters | Select-Object -First 1)
    if ($first.Count -gt 0) { return @{ Item = $first[0]; Reason = L 'network.first_adapter' @($first[0].Name) } }
    return $null
}

function New-AdapterInfoRecord {
    return [ordered]@{ IP = (L 'network.no_value'); Mask = ''; Gateway = ''; DNS = ''; Dhcp = (L 'network.unknown'); Desc = ''; Mac = ''; Speed = '' }
}

function Get-NetSnapshot {
    param([switch]$Force)
    if ($script:NetSnap -and -not $Force) { return $script:NetSnap }
    $namespace = 'root/StandardCimv2'
    $map = @{}
    foreach ($adapter in @(Get-CimInstance -Namespace $namespace -ClassName MSFT_NetAdapter -ErrorAction SilentlyContinue)) {
        $index = [int]$adapter.InterfaceIndex
        if (-not $map.ContainsKey($index)) { $map[$index] = New-AdapterInfoRecord }
        $map[$index].Desc = [string]$adapter.InterfaceDescription
        $map[$index].Speed = Format-LinkSpeed $adapter.Speed
    }
    foreach ($adapter in @(Get-CimInstance Win32_NetworkAdapter -ErrorAction SilentlyContinue)) {
        if ($null -eq $adapter.InterfaceIndex -or -not $adapter.MACAddress) { continue }
        $index = [int]$adapter.InterfaceIndex
        if ($map.ContainsKey($index)) { $map[$index].Mac = ([string]$adapter.MACAddress -replace ':', '-') }
    }
    foreach ($interface in @(Get-CimInstance -Namespace $namespace -ClassName MSFT_NetIPInterface -ErrorAction SilentlyContinue)) {
        if ([int]$interface.AddressFamily -ne 2) { continue }
        $index = [int]$interface.InterfaceIndex
        if (-not $map.ContainsKey($index)) { continue }
        $dhcp = $interface.Dhcp
        $map[$index].Dhcp = $(if ($dhcp -eq 1 -or "$dhcp" -eq 'Enabled') { L 'network.dhcp_auto' } else { L 'network.static_short' })
    }
    foreach ($address in @(Get-CimInstance -Namespace $namespace -ClassName MSFT_NetIPAddress -ErrorAction SilentlyContinue)) {
        if ([int]$address.AddressFamily -ne 2) { continue }
        $index = [int]$address.InterfaceIndex
        if (-not $map.ContainsKey($index)) { continue }
        if ([string]$address.IPAddress -eq '127.0.0.1') { continue }
        if ($map[$index].IP -ne (L 'network.no_value')) { continue }
        $map[$index].IP = [string]$address.IPAddress
        $map[$index].Mask = Convert-PrefixToMask -Prefix ([int]$address.PrefixLength)
    }
    foreach ($route in @(Get-CimInstance -Namespace $namespace -ClassName MSFT_NetRoute -ErrorAction SilentlyContinue)) {
        if ([string]$route.DestinationPrefix -ne '0.0.0.0/0') { continue }
        $index = [int]$route.InterfaceIndex
        if ($map.ContainsKey($index) -and -not $map[$index].Gateway) { $map[$index].Gateway = [string]$route.NextHop }
    }
    foreach ($dns in @(Get-CimInstance -Namespace $namespace -ClassName MSFT_DNSClientServerAddress -ErrorAction SilentlyContinue)) {
        if ([int]$dns.AddressFamily -ne 2) { continue }
        $index = [int]$dns.InterfaceIndex
        if (-not $map.ContainsKey($index)) { continue }
        if ($map[$index].DNS -or -not $dns.ServerAddresses) { continue }
        $map[$index].DNS = (@($dns.ServerAddresses) -join ' , ')
    }
    $script:NetSnap = $map
    return $map
}

function Get-AdapterInfo {
    param([int]$Index, [switch]$Force)
    $map = Get-NetSnapshot -Force:$Force
    if ($map.ContainsKey($Index)) { return $map[$Index] }
    $info = New-AdapterInfoRecord
    $adapter = Get-NetAdapter -InterfaceIndex $Index -ErrorAction SilentlyContinue | Select-Object -First 1
    if ($adapter) {
        $info.Desc = [string]$adapter.InterfaceDescription
        $info.Mac = [string]$adapter.MacAddress
        $info.Speed = [string]$adapter.LinkSpeed
    }
    return $info
}

function Set-StaticIPv4 {
    param([int]$Index, [string]$IP, [string]$Mask, [string]$Gateway, [string]$Dns1, [string]$Dns2)
    $backupAddresses = @()
    foreach ($address in @(Get-NetIPAddress -InterfaceIndex $Index -AddressFamily IPv4 -ErrorAction SilentlyContinue)) {
        if ($address.PrefixOrigin -eq 'Manual') {
            $backupAddresses += @{ IP = [string]$address.IPAddress; Prefix = [int]$address.PrefixLength }
        }
    }
    $backupGateway = @()
    foreach ($route in @(Get-NetRoute -InterfaceIndex $Index -DestinationPrefix '0.0.0.0/0' -ErrorAction SilentlyContinue)) {
        $backupGateway += [string]$route.NextHop
    }
    try {
        Set-NetIPInterface -InterfaceIndex $Index -AddressFamily IPv4 -Dhcp Disabled -ErrorAction Stop
        Get-NetIPAddress -InterfaceIndex $Index -AddressFamily IPv4 -ErrorAction SilentlyContinue |
            Where-Object { $_.PrefixOrigin -eq 'Manual' } |
            ForEach-Object { Remove-NetIPAddress -InterfaceIndex $Index -IPAddress $_.IPAddress -Confirm:$false -ErrorAction SilentlyContinue }
        1..3 | ForEach-Object {
            Get-NetRoute -InterfaceIndex $Index -DestinationPrefix '0.0.0.0/0' -ErrorAction SilentlyContinue |
                Remove-NetRoute -Confirm:$false -ErrorAction SilentlyContinue
        }
        $prefix = Convert-MaskToPrefix -Mask $Mask
        if ($prefix -le 0) { throw (L 'network.invalid_mask' @($Mask)) }
        $parameters = @{ InterfaceIndex = $Index; IPAddress = $IP; PrefixLength = $prefix; ErrorAction = 'Stop' }
        if ($Gateway) { $parameters.DefaultGateway = $Gateway }
        New-NetIPAddress @parameters | Out-Null
        $dnsList = @()
        if ($Dns1) { $dnsList += $Dns1 }
        if ($Dns2) { $dnsList += $Dns2 }
        if ($dnsList.Count -gt 0) {
            Set-DnsClientServerAddress -InterfaceIndex $Index -ServerAddresses $dnsList -ErrorAction SilentlyContinue
        } else {
            Set-DnsClientServerAddress -InterfaceIndex $Index -ResetServerAddresses -ErrorAction SilentlyContinue
        }
    } catch {
        foreach ($backup in $backupAddresses) {
            try {
                $parameters = @{ InterfaceIndex = $Index; IPAddress = $backup.IP; PrefixLength = $backup.Prefix; ErrorAction = 'SilentlyContinue' }
                if ($backupGateway.Count -gt 0 -and $backupGateway[0]) { $parameters.DefaultGateway = $backupGateway[0] }
                New-NetIPAddress @parameters | Out-Null
            } catch { }
        }
        if ($backupAddresses.Count -eq 0) {
            try { Set-NetIPInterface -InterfaceIndex $Index -AddressFamily IPv4 -Dhcp Enabled -ErrorAction SilentlyContinue } catch { }
        }
        throw
    }
}

function Set-DhcpIPv4 {
    param([int]$Index)
    $adapter = Get-NetAdapter -InterfaceIndex $Index -ErrorAction SilentlyContinue | Select-Object -First 1
    Get-NetIPAddress -InterfaceIndex $Index -AddressFamily IPv4 -ErrorAction SilentlyContinue |
        Where-Object { $_.PrefixOrigin -eq 'Manual' } |
        ForEach-Object { Remove-NetIPAddress -InterfaceIndex $Index -IPAddress $_.IPAddress -Confirm:$false -ErrorAction SilentlyContinue }
    Set-NetIPInterface -InterfaceIndex $Index -AddressFamily IPv4 -Dhcp Enabled -ErrorAction SilentlyContinue
    Set-DnsClientServerAddress -InterfaceIndex $Index -ResetServerAddresses -ErrorAction SilentlyContinue
    if ($adapter -and $adapter.Name) {
        $name = [string]$adapter.Name
        try { & ipconfig.exe /release $name 2>$null | Out-Null } catch { }
        try { & ipconfig.exe /renew $name 2>$null | Out-Null } catch { }
    } else {
        try { Restart-NetAdapter -InterfaceIndex $Index -Confirm:$false -ErrorAction SilentlyContinue } catch { }
    }
}

function Test-IPv4InSubnet {
    param([string]$Address, [string]$NetworkAddress, [int]$PrefixLength)
    if ($PrefixLength -lt 0 -or $PrefixLength -gt 32) { return $false }
    $addressIp = $null
    $networkIp = $null
    if (-not [System.Net.IPAddress]::TryParse($Address, [ref]$addressIp)) { return $false }
    if (-not [System.Net.IPAddress]::TryParse($NetworkAddress, [ref]$networkIp)) { return $false }
    if ($addressIp.AddressFamily -ne [System.Net.Sockets.AddressFamily]::InterNetwork) { return $false }
    if ($networkIp.AddressFamily -ne [System.Net.Sockets.AddressFamily]::InterNetwork) { return $false }
    $addressBytes = $addressIp.GetAddressBytes()
    $networkBytes = $networkIp.GetAddressBytes()
    $fullBytes = [int][Math]::Floor($PrefixLength / 8)
    for ($i = 0; $i -lt $fullBytes; $i++) {
        if ($addressBytes[$i] -ne $networkBytes[$i]) { return $false }
    }
    $remainingBits = $PrefixLength % 8
    if ($remainingBits -gt 0) {
        $mask = (0xFF -shl (8 - $remainingBits)) -band 0xFF
        if (($addressBytes[$fullBytes] -band $mask) -ne ($networkBytes[$fullBytes] -band $mask)) { return $false }
    }
    return $true
}

function Get-LocalIPv4Addresses {
    $adapters = @{}
    foreach ($adapter in @(Get-NetAdapter -ErrorAction SilentlyContinue)) {
        if ($null -ne $adapter.InterfaceIndex) { $adapters[[int]$adapter.InterfaceIndex] = $adapter }
    }
    foreach ($address in @(Get-NetIPAddress -AddressFamily IPv4 -ErrorAction SilentlyContinue)) {
        $adapter = $adapters[[int]$address.InterfaceIndex]
        [pscustomobject]@{
            IPAddress = [string]$address.IPAddress
            PrefixLength = [int]$address.PrefixLength
            InterfaceIndex = [int]$address.InterfaceIndex
            InterfaceAlias = [string]$address.InterfaceAlias
            Status = $(if ($adapter) { [string]$adapter.Status } else { '' })
        }
    }
}

function Get-PingReasonText {
    param([string]$Reason)
    $known = @('timeout', 'unreachable', 'send_failed', 'no_reply')
    if ($known -notcontains $Reason) { $Reason = 'no_reply' }
    $key = 'ping.reason.' + $Reason
    $text = L $key
    if ($text -eq $key) { $text = L 'ping.reason.no_reply' }
    return $text
}

function Test-ControllerConnection {
    param(
        [Parameter(Mandatory = $true)][string]$IPAddress,
        [string]$LocalIP = '',
        [int]$TimeoutMs = 800,
        [int]$MaxAttempts = 5,
        [int]$RetryDelayMs = 200,
        [int]$AddressWaitMs = 2000,
        [scriptblock]$PingFactory = { New-Object System.Net.NetworkInformation.Ping },
        [scriptblock]$LocalAddressProvider = { Get-LocalIPv4Addresses }
    )
    $targetIp = $null
    if (-not [System.Net.IPAddress]::TryParse($IPAddress, [ref]$targetIp) -or $targetIp.AddressFamily -ne [System.Net.Sockets.AddressFamily]::InterNetwork) {
        return [pscustomobject]@{ Success = $false; Reason = 'no_reply'; Status = 'Invalid target address'; Attempts = 0 }
    }

    $localReady = $false
    if ($AddressWaitMs -gt 0) {
        $deadline = [DateTime]::UtcNow.AddMilliseconds($AddressWaitMs)
        do {
            try {
                foreach ($candidate in @(& $LocalAddressProvider)) {
                    if ($null -eq $candidate) { continue }
                    if ([string]$candidate.Status -ne 'Up') { continue }
                    if ([string]$candidate.IPAddress -like '127.*') { continue }
                    if ([string]$candidate.InterfaceAlias -match '^Loopback') { continue }
                    if ($LocalIP -and [string]$candidate.IPAddress -ne $LocalIP) { continue }
                    $prefix = 0
                    if (-not [int]::TryParse([string]$candidate.PrefixLength, [ref]$prefix)) { continue }
                    if (Test-IPv4InSubnet -Address $IPAddress -NetworkAddress ([string]$candidate.IPAddress) -PrefixLength $prefix) {
                        $localReady = $true
                        break
                    }
                }
            } catch { }
            if ($localReady) { break }
            if ([DateTime]::UtcNow -ge $deadline) { break }
            Start-Sleep -Milliseconds 200
        } while ($true)
    }

    $ping = & $PingFactory
    $lastReplyStatus = $null
    $lastExceptionText = $null
    try {
        for ($attempt = 1; $attempt -le $MaxAttempts; $attempt++) {
            try {
                $reply = $ping.Send($IPAddress, $TimeoutMs)
                if ($null -ne $reply) {
                    $replyStatus = [string]$reply.Status
                    $lastReplyStatus = $replyStatus
                    if ($reply.Status -eq [System.Net.NetworkInformation.IPStatus]::Success) {
                        return [pscustomobject]@{ Success = $true; Reason = 'ok'; Status = $replyStatus; Attempts = $attempt }
                    }
                }
            } catch {
                $lastExceptionText = $_.Exception.ToString()
            }
            if ($attempt -lt $MaxAttempts) { Start-Sleep -Milliseconds $RetryDelayMs }
        }

        if ($lastReplyStatus) {
            $status = $lastReplyStatus
            if ($status -like 'Destination*Unreachable') {
                $reason = 'unreachable'
            } elseif ($status -eq 'TimedOut') {
                $reason = 'timeout'
            } else {
                $reason = 'no_reply'
            }
        } elseif ($lastExceptionText) {
            $reason = 'send_failed'
            $status = $lastExceptionText
        } else {
            $reason = 'no_reply'
            $status = 'No reply'
        }
        return [pscustomobject]@{ Success = $false; Reason = $reason; Status = $status; Attempts = $MaxAttempts }
    } finally {
        if ($ping) { try { $ping.Dispose() } catch { } }
    }
}

Export-ModuleMember -Function @(
    'Get-AdapterList', 'Get-AdapterDisplayText', 'Get-AdapterInfo', 'Select-PreferredAdapter', 'Set-StaticIPv4',
    'Set-DhcpIPv4', 'Test-ControllerConnection', 'Get-PingReasonText'
)
