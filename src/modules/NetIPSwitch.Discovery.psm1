function Test-BeckhoffMac {
    param([string]$Mac, $Ouis)
    if (-not $Mac) { return $false }
    $key = Normalize-Mac $Mac
    if ($key.Length -lt 6) { return $false }
    $prefix = $key.Substring(0, 6)
    foreach ($oui in $Ouis) {
        if ($prefix -eq (([string]$oui).ToUpper() -replace '[:-]', '')) { return $true }
    }
    return $false
}

function ConvertFrom-TsharkArpLine {
    param([string]$Line, $Ouis)
    if (-not $Line) { return $null }
    $fields = $Line.Trim().Split(',')
    if ($fields.Count -lt 4) { return $null }
    $mac = $fields[0].Trim()
    if (-not (Test-BeckhoffMac -Mac $mac -Ouis $Ouis)) { return $null }
    $sourceIP = $fields[1].Trim()
    $destinationIP = $fields[2].Trim()
    $ip = ''
    $protocol = ''
    if ($sourceIP -and $sourceIP -ne '0.0.0.0' -and (Test-ValidIP $sourceIP)) {
        $ip = $sourceIP
        $protocol = 'ARP'
    } elseif (Test-ValidIP $destinationIP) {
        $ip = $destinationIP
        $protocol = 'ARP'
    } elseif ($fields.Count -ge 5 -and (Test-ValidIP $fields[4].Trim())) {
        $ip = $fields[4].Trim()
        $protocol = 'NBNS'
    }
    if (-not $ip -or $ip -eq '255.255.255.255' -or $ip -eq '0.0.0.0') { return $null }
    return [pscustomobject]@{ IP = $ip; Mac = $mac; Protocol = $protocol }
}

function Find-TsharkPath {
    param([string]$Configured = '')
    $candidates = New-Object System.Collections.ArrayList
    if ($Configured) { [void]$candidates.Add($Configured) }
    if ($env:LOCALAPPDATA) { [void]$candidates.Add((Join-Path $env:LOCALAPPDATA 'Programs\Wireshark\tshark.exe')) }
    try {
        $drives = @(Get-PSDrive -PSProvider FileSystem -ErrorAction SilentlyContinue | Where-Object { $_.Root -match '^[A-Za-z]:\\$' })
    } catch { $drives = @() }
    foreach ($drive in $drives) {
        [void]$candidates.Add((Join-Path $drive.Root 'Program Files\Wireshark\tshark.exe'))
        [void]$candidates.Add((Join-Path $drive.Root 'Program Files (x86)\Wireshark\tshark.exe'))
    }
    foreach ($candidate in ($candidates | Select-Object -Unique)) {
        if ($candidate -and (Test-Path -LiteralPath $candidate -PathType Leaf)) { return [string]$candidate }
    }
    $command = Get-Command tshark.exe -ErrorAction SilentlyContinue
    if ($command -and $command.Source) { return [string]$command.Source }
    return ''
}

function Test-NpcapAvailable {
    $service = Get-Service -Name 'npcap' -ErrorAction SilentlyContinue
    if ($service) { return $true }
    $system = $env:SystemRoot
    return (
        (Test-Path -LiteralPath (Join-Path $system 'System32\drivers\npcap.sys')) -or
        (Test-Path -LiteralPath (Join-Path $system 'System32\Npcap\wpcap.dll')) -or
        (Test-Path -LiteralPath 'HKLM:\SYSTEM\CurrentControlSet\Services\npcap')
    )
}

function Get-NetIPSwitchDependencyStatus {
    param([string]$Configured = '')
    $tshark = Find-TsharkPath -Configured $Configured
    $npcap = Test-NpcapAvailable
    return [pscustomobject]@{
        TsharkPath = $tshark
        NpcapInstalled = [bool]$npcap
        Ready = [bool]($tshark -and $npcap)
        Message = $(if ($tshark -and $npcap) { '被动嗅探已就绪' } elseif (-not $tshark -and -not $npcap) { '缺少 tshark 与 Npcap' } elseif (-not $tshark) { '缺少 tshark' } else { '缺少 Npcap 驱动' })
    }
}

function Get-TsharkDevice {
    param([string]$Tshark, [int]$Index, [string]$NpcapDevice = '')
    if ($NpcapDevice) { return $NpcapDevice }
    $guid = ''
    try { $guid = [string](Get-NetAdapter -InterfaceIndex $Index -ErrorAction Stop).InterfaceGuid } catch { }
    if (-not $guid) {
        try { $guid = [string](Get-NetIPInterface -InterfaceIndex $Index -AddressFamily IPv4 -ErrorAction Stop).InterfaceGuid } catch { }
    }
    $normalizedGuid = $(if ($guid) { $guid.Trim('{', '}').ToUpper() } else { '' })
    $output = @()
    try { $output = @(& $Tshark -D 2>$null) } catch { throw ('tshark 接口枚举失败：' + $_.Exception.Message) }
    if ($LASTEXITCODE -ne 0) { throw "tshark -D 退出码 $LASTEXITCODE。" }
    $first = $null
    foreach ($line in $output) {
        if ([string]$line -match '^\s*(\d+)\.\s+(\S+)\s*(.*)$') {
            $device = $Matches[2]
            if (-not $first -and $device -match 'NPF_') { $first = $device }
            if ($normalizedGuid -and $device.ToUpper().Contains($normalizedGuid)) { return $device }
        }
    }
    return $first
}

function Invoke-ArpSniff {
    param([string]$Tshark, [string]$Device, [int]$Seconds, $Ouis, [scriptblock]$Progress = {})
    $arguments = @(
        '-i', $Device, '-f', 'arp or udp port 137', '-a', ('duration:' + $Seconds), '-n', '-l', '-T', 'fields',
        '-e', 'eth.src', '-e', 'arp.src.proto_ipv4', '-e', 'arp.dst.proto_ipv4', '-e', 'arp.opcode', '-e', 'ip.src',
        '-E', 'separator=,', '-E', 'occurrence=f', '-E', 'quote=n'
    )
    $processArgs = @($arguments | ForEach-Object {
        $value = [string]$_
        if ($value.Contains(' ')) { '"' + $value + '"' } else { $value }
    })
    $outputFile = [System.IO.Path]::GetTempFileName()
    $errorFile = [System.IO.Path]::GetTempFileName()
    $process = $null
    $stopwatch = $null
    try {
        try {
            $process = Start-Process -FilePath $Tshark -ArgumentList $processArgs -WindowStyle Hidden -PassThru `
                -RedirectStandardOutput $outputFile -RedirectStandardError $errorFile -ErrorAction Stop
        } catch {
            throw ('被动嗅探启动失败：' + $_.Exception.Message)
        }
        $processHandle = $process.Handle
        $stopwatch = [System.Diagnostics.Stopwatch]::StartNew()
        while (-not $process.HasExited) {
            $remaining = [Math]::Max(0, [Math]::Ceiling($Seconds - $stopwatch.Elapsed.TotalSeconds))
            & $Progress 4 ('4/4 嗅探 ARP/NBNS（剩余约 ' + $remaining + ' 秒）—— 可拖动窗口，请插拔网线或重启控制器')
            [void]$process.WaitForExit(100)
        }
        $process.WaitForExit()
        $exitCode = $process.ExitCode
        $errorText = (Get-Content -LiteralPath $errorFile -Raw -ErrorAction SilentlyContinue)
        if ($exitCode -ne 0) { throw ('tshark 嗅探失败，退出码 ' + $exitCode + '：' + $errorText.Trim()) }
        $output = @(Get-Content -LiteralPath $outputFile -ErrorAction SilentlyContinue)
    } finally {
        if ($stopwatch) { $stopwatch.Stop() }
        if ($process) { $process.Dispose() }
        Remove-Item -LiteralPath $outputFile -Force -ErrorAction SilentlyContinue
        Remove-Item -LiteralPath $errorFile -Force -ErrorAction SilentlyContinue
    }
    foreach ($line in $output) {
        $result = ConvertFrom-TsharkArpLine -Line ([string]$line) -Ouis $Ouis
        if ($result) { return $result }
    }
    return $null
}

function Get-BeckhoffFromNeighborCache {
    param([int]$Index, $Ouis)
    $hits = New-Object System.Collections.ArrayList
    $seen = @{}
    $neighbors = @(Get-NetNeighbor -InterfaceIndex $Index -AddressFamily IPv4 -ErrorAction SilentlyContinue)
    foreach ($neighbor in $neighbors) {
        $mac = [string]$neighbor.LinkLayerAddress
        if (-not $mac -or $mac -eq '00-00-00-00-00-00' -or $mac -eq 'FF-FF-FF-FF-FF-FF') { continue }
        if (Test-BeckhoffMac -Mac $mac -Ouis $Ouis) {
            $key = Normalize-Mac $mac
            if ($seen.ContainsKey($key)) { continue }
            $seen[$key] = $true
            [void]$hits.Add([pscustomobject]@{ IP = [string]$neighbor.IPAddress; Mac = $mac })
        }
    }
    return @($hits)
}

function Invoke-ArpSweep {
    param([int]$Index, [string[]]$BasePrefixes, [int]$TimeoutMs = 400, [string]$SourceIP = '')
    $addresses = New-Object System.Collections.ArrayList
    foreach ($base in $BasePrefixes) {
        if (-not $base) { continue }
        $prefix = ([string]$base).Trim().TrimEnd('.')
        if ($prefix.Split('.').Count -ne 3) { continue }
        for ($i = 1; $i -le 254; $i++) { [void]$addresses.Add($prefix + '.' + $i) }
    }
    $addresses = @($addresses | Where-Object { $_ } | Select-Object -Unique)
    if ($addresses.Count -eq 0) { return @() }
    $pingExe = Join-Path $env:SystemRoot 'System32\ping.exe'
    $baseArgs = @('-n', '1', '-w', [string]$TimeoutMs)
    if ($SourceIP) { $baseArgs += @('-S', $SourceIP) }
    $batch = 32
    for ($start = 0; $start -lt $addresses.Count; $start += $batch) {
        $end = [Math]::Min($start + $batch - 1, $addresses.Count - 1)
        $processes = New-Object System.Collections.ArrayList
        foreach ($ip in @($addresses[$start..$end])) {
            try {
                $process = Start-Process -FilePath $pingExe -ArgumentList ($baseArgs + @($ip)) -WindowStyle Hidden -PassThru
                if ($process) { [void]$processes.Add($process) }
            } catch { }
        }
        $waitMs = [Math]::Max($TimeoutMs + 500, 900)
        foreach ($process in $processes) {
            try { [void]$process.WaitForExit($waitMs) } catch { }
            try { if (-not $process.HasExited) { $process.Kill() } } catch { }
            try { $process.Dispose() } catch { }
        }
    }
    Start-Sleep -Milliseconds 400
    return @(Get-NetNeighbor -InterfaceIndex $Index -AddressFamily IPv4 -ErrorAction SilentlyContinue)
}

function Invoke-BroadcastPing {
    param([string[]]$Targets, [string]$SourceIP = '')
    $pingExe = Join-Path $env:SystemRoot 'System32\ping.exe'
    foreach ($target in $Targets) {
        $arguments = @('-n', '1', '-w', '600')
        if ($SourceIP) { $arguments += @('-S', $SourceIP) }
        try { Start-Process -FilePath $pingExe -ArgumentList ($arguments + @($target)) -WindowStyle Hidden | Out-Null } catch { }
    }
    Start-Sleep -Milliseconds 500
}

function Add-BeckhoffHit {
    param($FoundMap, $Results, [string]$How)
    foreach ($result in @($Results)) {
        if (-not $result) { continue }
        $key = Normalize-Mac $result.Mac
        if (-not $key) { continue }
        if (-not $FoundMap.Contains($key)) {
            $FoundMap[$key] = [pscustomobject]@{ IP = [string]$result.IP; Mac = [string]$result.Mac; How = $How }
        }
    }
}

function Find-BeckhoffController {
    param($Adapter, $Config, [scriptblock]$Progress = {})
    if (-not $Adapter) { throw '请先选择网卡。' }
    $index = [int]$Adapter.Index
    $ouis = @($Config.beckhoffOuis)
    $found = [ordered]@{}
    $diagnostics = New-Object System.Collections.ArrayList
    $current = Get-AdapterInfo -Index $index
    $sourceIP = ''
    if ($current.IP -and $current.IP -ne '(无)' -and (Test-ValidIP $current.IP)) { $sourceIP = [string]$current.IP }

    & $Progress 1 '1/4 检查 ARP 缓存…'
    $hits = @(Get-BeckhoffFromNeighborCache -Index $index -Ouis $ouis)
    Add-BeckhoffHit -FoundMap $found -Results $hits -How 'ARP 缓存'
    [void]$diagnostics.Add(('ARP 缓存：{0} 台' -f $hits.Count))

    if ($found.Count -eq 0) {
        $prefixes = New-Object System.Collections.ArrayList
        foreach ($candidate in @($sourceIP, [string]$Config.lastControllerIp)) {
            if ($candidate -and (Test-ValidIP $candidate)) {
                $parts = $candidate.Split('.')
                [void]$prefixes.Add($parts[0] + '.' + $parts[1] + '.' + $parts[2] + '.')
            }
        }
        foreach ($prefix in @($Config.sweepExtraPrefixes)) { if ($prefix) { [void]$prefixes.Add([string]$prefix) } }
        $prefixes = @($prefixes | Select-Object -Unique)
        if ($prefixes.Count -gt 0) {
            & $Progress 2 ('2/4 扫描网段 ' + ($prefixes -join ' ') + '0/24…')
            $neighbors = @(Invoke-ArpSweep -Index $index -BasePrefixes $prefixes -SourceIP $sourceIP)
            $hits = @($neighbors | Where-Object { Test-BeckhoffMac -Mac $_.LinkLayerAddress -Ouis $ouis } |
                ForEach-Object { [pscustomobject]@{ IP = [string]$_.IPAddress; Mac = [string]$_.LinkLayerAddress } })
            Add-BeckhoffHit -FoundMap $found -Results $hits -How '网段扫描'
            [void]$diagnostics.Add(('网段扫描：{0} 台' -f $hits.Count))
        } else {
            [void]$diagnostics.Add('网段扫描：无可用本机或历史网段')
        }
    }

    if ($found.Count -eq 0) {
        & $Progress 3 '3/4 广播探测…'
        Invoke-BroadcastPing -Targets @('169.254.255.255', '255.255.255.255') -SourceIP $sourceIP
        $hits = @(Get-BeckhoffFromNeighborCache -Index $index -Ouis $ouis)
        Add-BeckhoffHit -FoundMap $found -Results $hits -How '广播探测'
        [void]$diagnostics.Add(('广播探测：{0} 台' -f $hits.Count))
    }

    $dependency = Get-NetIPSwitchDependencyStatus -Configured ([string]$Config.tsharkPath)
    if ($found.Count -eq 0) {
        if ($dependency.Ready) {
            try {
                & $Progress 4 '4/4 定位抓包接口…'
                $device = Get-TsharkDevice -Tshark $dependency.TsharkPath -Index $index -NpcapDevice ([string]$Config.npcapDevice)
                if (-not $device) { throw 'tshark 未返回可用抓包接口。' }
                & $Progress 4 ('4/4 嗅探 ARP/NBNS（' + $Config.sniffSeconds + ' 秒）—— 请现在插拔网线或重启控制器')
                $hit = Invoke-ArpSniff -Tshark $dependency.TsharkPath -Device $device -Seconds ([int]$Config.sniffSeconds) -Ouis $ouis -Progress $Progress
                $how = $(if ($hit -and $hit.Protocol -eq 'NBNS') { 'NBNS 嗅探' } else { 'ARP 嗅探' })
                Add-BeckhoffHit -FoundMap $found -Results $hit -How $how
                [void]$diagnostics.Add($(if ($hit) { $how + '：命中' } else { '被动嗅探：超时未捕获 Beckhoff ARP/NBNS' }))
            } catch {
                [void]$diagnostics.Add('ARP 嗅探错误：' + $_.Exception.Message)
            }
        } else {
            [void]$diagnostics.Add('ARP 嗅探不可用：' + $dependency.Message)
        }
    }

    return [pscustomobject]@{
        Controllers = @($found.Values)
        Diagnostics = @($diagnostics)
        DependencyStatus = $dependency
    }
}

Export-ModuleMember -Function @(
    'Test-BeckhoffMac', 'ConvertFrom-TsharkArpLine', 'Find-TsharkPath', 'Test-NpcapAvailable',
    'Get-NetIPSwitchDependencyStatus', 'Add-BeckhoffHit', 'Find-BeckhoffController', 'Invoke-ArpSniff'
)
