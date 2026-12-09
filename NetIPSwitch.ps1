param([switch]$SelfTest, [switch]$EnsureShortcut)

$ErrorActionPreference = 'Continue'

# ---------------- 路径 ----------------
$script:ScriptDir   = if ($PSScriptRoot) { $PSScriptRoot } else { Split-Path -Parent $MyInvocation.MyCommand.Definition }
$script:PresetFile  = Join-Path $script:ScriptDir 'presets.json'
$script:ConfigFile  = Join-Path $script:ScriptDir 'config.json'

# ---------------- 通用工具函数 ----------------
function Normalize-Mac {
    param($m)
    if (-not $m) { return '' }
    return (($m.ToString()).ToUpper() -replace '[:-]', '' -replace '\.', '')
}

function Convert-PrefixToMask {
    param([int]$Prefix)
    if ($Prefix -lt 0 -or $Prefix -gt 32) { return '' }
    $m = [uint32]0
    for ($i = 0; $i -lt $Prefix; $i++) {
        $m = $m -bor ([uint32]1 -shl (31 - $i))
    }
    $b = [System.BitConverter]::GetBytes([uint32]$m)
    if ([System.BitConverter]::IsLittleEndian) { [array]::Reverse($b) }
    return (($b | ForEach-Object { $_.ToString() }) -join '.')
}

function Test-ValidMask {
    param($Mask)
    $a = $null
    if (-not [System.Net.IPAddress]::TryParse($Mask, [ref]$a)) { return $false }
    $bytes = $a.GetAddressBytes()
    if ($bytes.Count -ne 4) { return $false }
    $seenZero = $false
    $bits = 0
    foreach ($b in $bytes) {
        for ($i = 7; $i -ge 0; $i--) {
            if (($b -band (1 -shl $i)) -ne 0) {
                if ($seenZero) { return $false }
                $bits++
            } else {
                $seenZero = $true
            }
        }
    }
    return ($bits -gt 0)
}

function Convert-MaskToPrefix {
    param($Mask)
    $a = $null
    if (-not [System.Net.IPAddress]::TryParse($Mask, [ref]$a)) { return -1 }
    $bits = 0
    foreach ($b in $a.GetAddressBytes()) {
        for ($i = 7; $i -ge 0; $i--) {
            if (($b -band (1 -shl $i)) -ne 0) { $bits++ }
        }
    }
    return $bits
}

function Test-ValidIP {
    param($Value)
    if (-not $Value) { return $false }
    $a = $null
    if (-not [System.Net.IPAddress]::TryParse($Value, [ref]$a)) { return $false }
    return ($a.GetAddressBytes().Count -eq 4)
}

# ---------------- Beckhoff 设备自动发现 ----------------
# OUI 00:01:05 = Beckhoff Automation GmbH（Wireshark 里显示为 BeckhoffAuto）
function Test-BeckhoffMac {
    param($Mac, $Ouis)
    if (-not $Mac) { return $false }
    $k = Normalize-Mac $Mac
    if ($k.Length -lt 6) { return $false }
    $p = $k.Substring(0, 6)
    foreach ($o in $Ouis) {
        $t = (([string]$o).ToUpper() -replace '[:-]', '')
        if ($p -eq $t) { return $true }
    }
    return $false
}

function Get-TsharkDevice {
    param([string]$Tshark, [int]$Index)
    # config.json 里可直接写死 npcapDevice，例如 "\Device\NPF_{8B1EC2DF-xxxx-xxxx-xxxx-xxxxxxxxxxxx}"
    if ($script:Config.npcapDevice) { return [string]$script:Config.npcapDevice }

    $guid = ''
    try { $guid = [string](Get-NetAdapter -InterfaceIndex $Index -ErrorAction Stop).InterfaceGuid } catch { }
    if (-not $guid) {
        try { $guid = [string](Get-NetIPInterface -InterfaceIndex $Index -AddressFamily IPv4 -ErrorAction Stop).InterfaceGuid } catch { }
    }
    $g = if ($guid) { $guid.Trim('{', '}').ToUpper() } else { '' }

    $out = @()
    try { $out = @(& $Tshark -D 2>$null) } catch { return $null }

    $first = $null
    foreach ($line in $out) {
        $s = [string]$line
        if ($s -match '^\s*(\d+)\.\s+(\S+)\s*(.*)$') {
            $dev = $Matches[2]
            if (-not $first -and $dev -match 'NPF_') { $first = $dev }
            if ($g -and $dev.ToUpper().Contains($g)) { return $dev }
        }
    }
    return $first
}

# 被动嗅探：抓 ARP 帧，按 OUI 找 Beckhoff 设备
# ARP Probe: src IP = 0.0.0.0 -> 取 target IP；其余取 sender IP
function Invoke-ArpSniff {
    param([string]$Tshark, [string]$Device, [int]$Seconds, $Ouis)
    $ta = @('-i', $Device, '-f', 'arp', '-a', ('duration:' + $Seconds), '-n', '-l', '-T', 'fields',
            '-e', 'eth.src', '-e', 'arp.src.proto_ipv4', '-e', 'arp.dst.proto_ipv4', '-e', 'arp.opcode',
            '-E', 'separator=,', '-E', 'occurrence=f', '-E', 'quote=n')
    $out = @()
    try { $out = @(& $Tshark $ta 2>$null) } catch { return $null }
    foreach ($line in $out) {
        $s = ([string]$line).Trim()
        if (-not $s) { continue }
        $f = $s.Split(',')
        if ($f.Count -lt 4) { continue }
        $mac = $f[0].Trim()
        if (-not (Test-BeckhoffMac -Mac $mac -Ouis $Ouis)) { continue }
        $sip = $f[1].Trim()
        $dip = $f[2].Trim()
        $ip = ''
        if ($sip -and $sip -ne '0.0.0.0' -and (Test-ValidIP -Value $sip)) { $ip = $sip }
        elseif (Test-ValidIP -Value $dip) { $ip = $dip }
        if ($ip -and $ip -ne '255.255.255.255' -and $ip -ne '0.0.0.0') {
            return @{ IP = $ip; Mac = $mac }
        }
    }
    return $null
}

# 第 1 步：直接扫 ARP 缓存（邻居表），零延迟、不需要发任何包
function Get-BeckhoffFromNeighborCache {
    param([int]$Index, $Ouis)
    $hits = New-Object System.Collections.ArrayList
    $seen = @{}
    $neigh = @(Get-NetNeighbor -InterfaceIndex $Index -AddressFamily IPv4 -ErrorAction SilentlyContinue)
    foreach ($n in $neigh) {
        $mac = [string]$n.LinkLayerAddress
        if (-not $mac -or $mac -eq '00-00-00-00-00-00' -or $mac -eq 'FF-FF-FF-FF-FF-FF') { continue }
        if (Test-BeckhoffMac -Mac $mac -Ouis $Ouis) {
            $key = (Normalize-Mac $mac)
            if ($seen.ContainsKey($key)) { continue }
            $seen[$key] = $true
            [void]$hits.Add(@{ IP = [string]$n.IPAddress; Mac = $mac })
        }
    }
    return @($hits)
}

# 第 2 步：主动探测：对候选 IP 触发 ARP，回读邻居表校验 MAC OUI
function Invoke-ArpProbe {
    param([int]$Index, $Ouis, [string[]]$ExtraCandidates, [string]$SourceIP = '')
    $cands = New-Object System.Collections.ArrayList
    foreach ($c in $ExtraCandidates) { if ($c) { [void]$cands.Add([string]$c) } }
    $neigh = @(Get-NetNeighbor -InterfaceIndex $Index -AddressFamily IPv4 -ErrorAction SilentlyContinue)
    foreach ($n in $neigh) {
        $ip = [string]$n.IPAddress
        if ($ip -like '169.254.*' -and $ip -ne '169.254.255.255' -and $ip -ne '169.254.0.0') { [void]$cands.Add($ip) }
    }
    $cands = @($cands | Where-Object { $_ } | Select-Object -Unique)
    if ($cands.Count -eq 0) { return @() }
    $pingExe = Join-Path $env:SystemRoot 'System32\ping.exe'
    foreach ($ip in $cands) {
        $a = @('-n', '1', '-w', '300')
        if ($SourceIP) { $a += @('-S', $SourceIP) }
        try { Start-Process -FilePath $pingExe -ArgumentList ($a + @($ip)) -WindowStyle Hidden | Out-Null } catch { }
    }
    Start-Sleep -Milliseconds 800
    $hits = New-Object System.Collections.ArrayList
    $seen = @{}
    foreach ($ip in $cands) {
        $arr = @(Get-NetNeighbor -InterfaceIndex $Index -IPAddress $ip -ErrorAction SilentlyContinue | Select-Object -First 1)
        if ($arr.Count -gt 0 -and $arr[0].LinkLayerAddress) {
            $mac = [string]$arr[0].LinkLayerAddress
            if ($mac -ne '00-00-00-00-00-00' -and (Test-BeckhoffMac -Mac $mac -Ouis $Ouis)) {
                $k = Normalize-Mac $mac
                if (-not $seen.ContainsKey($k)) {
                    $seen[$k] = $true
                    [void]$hits.Add(@{ IP = $ip; Mac = $mac })
                }
            }
        }
    }
    return @($hits)
}

# 第 2 步（新）：并发 ping 扫网段 —— 只要设备应答 ARP，邻居表就会出现它的 MAC
# 绑定本机 SourceIP，避免多网卡时从错误出口发出
function Invoke-ArpSweep {
    param([int]$Index, [string[]]$BasePrefixes, [int]$TimeoutMs = 400, [string]$SourceIP = '')

    $ips = New-Object System.Collections.ArrayList
    foreach ($base in $BasePrefixes) {
        if (-not $base) { continue }
        $b = ([string]$base).Trim().TrimEnd('.')
        $parts = $b.Split('.')
        if ($parts.Count -ne 3) { continue }
        for ($i = 1; $i -le 254; $i++) { [void]$ips.Add($b + '.' + $i) }
    }
    $ips = @($ips | Where-Object { $_ } | Select-Object -Unique)
    if ($ips.Count -eq 0) { return @() }

    $pingExe = Join-Path $env:SystemRoot 'System32\ping.exe'
    $baseArgs = @('-n', '1', '-w', [string]$TimeoutMs)
    if ($SourceIP) { $baseArgs += @('-S', $SourceIP) }

    $batch = 32
    for ($s = 0; $s -lt $ips.Count; $s += $batch) {
        $end = [Math]::Min($s + $batch - 1, $ips.Count - 1)
        $chunk = @($ips[$s..$end])
        $procs = New-Object System.Collections.ArrayList
        foreach ($ip in $chunk) {
            try {
                $p = Start-Process -FilePath $pingExe -ArgumentList ($baseArgs + @($ip)) -WindowStyle Hidden -PassThru
                if ($p) { [void]$procs.Add($p) }
            } catch { }
        }
        $waitMs = [Math]::Max($TimeoutMs + 500, 900)
        foreach ($p in $procs) {
            try { [void]$p.WaitForExit($waitMs) } catch { }
            try { if (-not $p.HasExited) { $p.Kill() } } catch { }
        }
    }
    Start-Sleep -Milliseconds 400
    return @(Get-NetNeighbor -InterfaceIndex $Index -AddressFamily IPv4 -ErrorAction SilentlyContinue)
}

# 第 3 步（新）：广播 ping —— 唤醒那些安静但会应答广播的设备
function Invoke-BroadcastPing {
    param([string[]]$Targets, [string]$SourceIP = '')
    $pingExe = Join-Path $env:SystemRoot 'System32\ping.exe'
    foreach ($t in $Targets) {
        $a = @('-n', '1', '-w', '600')
        if ($SourceIP) { $a += @('-S', $SourceIP) }
        try { Start-Process -FilePath $pingExe -ArgumentList ($a + @($t)) -WindowStyle Hidden | Out-Null } catch { }
    }
    Start-Sleep -Milliseconds 500
}

# 依据控制器 IP 推算本机 IP：同网段、保留前 3 段、末位用 myLastOctet
function Get-MatchedLocalIP {
    param([string]$ControllerIP, [int]$LastOctet)
    $p = ([string]$ControllerIP).Split('.')
    if ($p.Count -ne 4) { return $null }
    $base = $p[0] + '.' + $p[1] + '.' + $p[2] + '.'
    $octet = [int]$LastOctet
    if ($octet -lt 1 -or $octet -gt 254) { $octet = 87 }
    $ip = $base + $octet
    if ($ip -eq $ControllerIP) {
        $cand = $octet + 1
        if ($cand -gt 254) { $cand = 1 }
        $guard = 0
        while ((($base + $cand) -eq $ControllerIP) -and ($guard -lt 254)) {
            $cand++
            if ($cand -gt 254) { $cand = 1 }
            $guard++
        }
        $ip = $base + $cand
    }
    $mask = if ($ControllerIP -like '169.254.*') { '255.255.0.0' } else { '255.255.255.0' }
    return @{ IP = $ip; Mask = $mask }
}

function Add-BeckhoffHit {
    param($FoundMap, $Res, [string]$How)
    foreach ($r in @($Res)) {
        if (-not $r) { continue }
        $k = Normalize-Mac $r.Mac
        if (-not $k) { continue }
        if (-not $FoundMap.Contains($k)) {
            $FoundMap[$k] = @{ IP = [string]$r.IP; Mac = [string]$r.Mac; How = $How }
        }
    }
}

# ---------------- 预设 / 配置 ----------------
# 便携：优先脚本目录旁的 tshark，再找系统安装，最后用 config
function Find-TsharkPath {
    param([string]$Configured)
    $candidates = New-Object System.Collections.ArrayList
    if ($Configured) { [void]$candidates.Add([string]$Configured) }
    [void]$candidates.Add((Join-Path $script:ScriptDir 'tshark.exe'))
    [void]$candidates.Add((Join-Path $script:ScriptDir 'Wireshark\tshark.exe'))
    [void]$candidates.Add((Join-Path $script:ScriptDir 'Tools\tshark.exe'))
    if ($env:LOCALAPPDATA) { [void]$candidates.Add((Join-Path $env:LOCALAPPDATA 'Programs\Wireshark\tshark.exe')) }
    # 各固定盘 Program Files（现场笔记本常把 Wireshark 装在非系统盘）
    try {
        $drives = @(Get-PSDrive -PSProvider FileSystem -ErrorAction SilentlyContinue |
                    Where-Object { $_.Root -match '^[A-Za-z]:\\$' })
    } catch { $drives = @() }
    foreach ($d in $drives) {
        $root = [string]$d.Root
        [void]$candidates.Add((Join-Path $root 'Program Files\Wireshark\tshark.exe'))
        [void]$candidates.Add((Join-Path $root 'Program Files (x86)\Wireshark\tshark.exe'))
    }
    foreach ($c in $candidates) {
        if ($c -and (Test-Path -LiteralPath $c)) { return [string]$c }
    }
    $cmd = Get-Command tshark.exe -ErrorAction SilentlyContinue
    if ($cmd -and $cmd.Source) { return [string]$cmd.Source }
    return ''
}

function Get-DefaultPresets {
    return @(
        [pscustomobject]@{ name = '169.254 (PLC/链路本地)'; prefix = '169.254.'; mask = '255.255.0.0';   gateway = '' },
        [pscustomobject]@{ name = '192.168 (内网/调试)';    prefix = '192.168.'; mask = '255.255.255.0'; gateway = '' }
    )
}

function Load-Presets {
    if (Test-Path -LiteralPath $script:PresetFile) {
        try {
            $j = Get-Content -LiteralPath $script:PresetFile -Raw -Encoding UTF8 | ConvertFrom-Json
            if ($j -and @($j).Count -gt 0) { return @($j) }
        } catch { }
    }
    $p = Get-DefaultPresets
    try { $p | ConvertTo-Json -Depth 4 | Set-Content -LiteralPath $script:PresetFile -Encoding UTF8 -Force } catch { }
    return $p
}

function Load-Config {
    $cfg = [ordered]@{
        lastMac           = ''
        preferDescription = ''
        nicknames         = @{}
        tsharkPath        = ''
        npcapDevice       = ''
        sniffSeconds      = 10
        myLastOctet       = 87
        beckhoffOuis      = @('000105')
        sweepExtraPrefixes = @()
        lastControllerIp  = ''
        lastControllerMac = ''
    }
    if (Test-Path -LiteralPath $script:ConfigFile) {
        try {
            $j = Get-Content -LiteralPath $script:ConfigFile -Raw -Encoding UTF8 | ConvertFrom-Json
            $names = @($j.PSObject.Properties.Name)
            foreach ($k in @('lastMac', 'preferDescription', 'tsharkPath', 'npcapDevice', 'sniffSeconds', 'myLastOctet', 'lastControllerIp', 'lastControllerMac')) {
                if ($names -contains $k) {
                    $v = $j.$k
                    if ($null -ne $v -and ([string]$v) -ne '') { $cfg[$k] = $v }
                }
            }
            if ($cfg['lastMac']) { $cfg['lastMac'] = Normalize-Mac $cfg['lastMac'] }
            if ($cfg['lastControllerMac']) { $cfg['lastControllerMac'] = Normalize-Mac $cfg['lastControllerMac'] }
            if ($j.beckhoffOuis) { $cfg.beckhoffOuis = @($j.beckhoffOuis) }
            if ($j.sweepExtraPrefixes) { $cfg.sweepExtraPrefixes = @($j.sweepExtraPrefixes) }
            if ($j.nicknames) {
                foreach ($p in $j.nicknames.PSObject.Properties) {
                    $nk = Normalize-Mac $p.Name
                    if ($nk) { $cfg.nicknames[$nk] = $p.Value }
                }
            }
        } catch { }
    }
    $cfg.tsharkPath = Find-TsharkPath -Configured ([string]$cfg.tsharkPath)
    return $cfg
}

function Save-Config {
    param($Config)
    try {
        # 统一 MAC 存储格式，避免横线/冒号/无分隔混用
        $clone = [ordered]@{}
        foreach ($k in $Config.Keys) { $clone[$k] = $Config[$k] }
        if ($clone.Contains('lastMac') -and $clone['lastMac']) { $clone['lastMac'] = (Normalize-Mac $clone['lastMac']) }
        if ($clone.Contains('lastControllerMac') -and $clone['lastControllerMac']) { $clone['lastControllerMac'] = (Normalize-Mac $clone['lastControllerMac']) }
        if ($clone.Contains('nicknames') -and $clone['nicknames']) {
            $nn = [ordered]@{}
            foreach ($k in @($clone['nicknames'].Keys)) {
                $nk = Normalize-Mac $k
                if ($nk) { $nn[$nk] = $clone['nicknames'][$k] }
            }
            $clone['nicknames'] = $nn
        }
        $clone | ConvertTo-Json -Depth 5 | Set-Content -LiteralPath $script:ConfigFile -Encoding UTF8 -Force
    } catch { }
}

# ---------------- 网卡 ----------------
function Format-LinkSpeed {
    param($Bits)
    $b = 0.0
    if ($null -ne $Bits) { try { $b = [double]$Bits } catch { $b = 0 } }
    if ($b -le 0 -or $b -gt 1e15) { return '0 bps' }     # 断开的网卡 WMI 会返回 9.2e18 这种垃圾值
    if ($b -ge 1e9) { return (('{0:0.##}' -f ($b / 1e9)) + ' Gbps') }
    if ($b -ge 1e6) { return (('{0:0.##}' -f ($b / 1e6)) + ' Mbps') }
    if ($b -ge 1e3) { return (('{0:0.##}' -f ($b / 1e3)) + ' Kbps') }
    return ([string][int]$b + ' bps')
}

# 快速取网卡清单：直查 CIM 类，等价于 Get-NetAdapter -Physical，
# 但不触发 NetAdapter 模块加载（冷启动约 2.5s → 0.2s）
function Get-AdapterRawFast {
    $ns = 'root/StandardCimv2'
    $conn = @{}
    foreach ($w in @(Get-CimInstance Win32_NetworkAdapter -ErrorAction SilentlyContinue)) {
        if ($null -ne $w.InterfaceIndex) { $conn[[int]$w.InterfaceIndex] = $w }
    }
    $rows = @()
    foreach ($m in @(Get-CimInstance -Namespace $ns -ClassName MSFT_NetAdapter -ErrorAction SilentlyContinue)) {
        if ($m.Virtual -or -not $m.HardwareInterface) { continue }
        $i = [int]$m.InterfaceIndex
        $w = $conn[$i]
        $nm = ''
        if ($w -and $w.NetConnectionID) { $nm = [string]$w.NetConnectionID } else { $nm = [string]$m.InterfaceName }
        $mac = ''
        if ($w -and $w.MACAddress) { $mac = ([string]$w.MACAddress -replace ':', '-') }
        $rows += [pscustomobject]@{
            ifIndex              = $i
            Name                 = $nm
            MacAddress           = $mac
            InterfaceDescription = [string]$m.InterfaceDescription
            # MediaConnectState: 0=Unknown 1=Connected 2=Disconnected（Status 字段是 cmdlet 才算出来的，直查 CIM 为 null）
            Status               = $(if ([int]$m.MediaConnectState -eq 1) { 'Up' } else { 'Disconnected' })
            LinkSpeed            = (Format-LinkSpeed $m.Speed)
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
        } catch { }   # 出任何岔子都退回下面的官方命令
    }
    if ($IncludeVirtual) {
        return @(Get-NetAdapter -ErrorAction SilentlyContinue | Where-Object { $_.Status -ne 'Not Present' })
    }
    return @(Get-NetAdapter -Physical -ErrorAction SilentlyContinue | Where-Object { $_.Status -ne 'Not Present' })
}

function Get-AdapterList {
    param([bool]$IncludeVirtual)
    $all = @(Get-AdapterRaw -IncludeVirtual $IncludeVirtual)
    $out = @()
    foreach ($a in $all) {
        $nick = ''
        $k = Normalize-Mac $a.MacAddress
        if ($k -and $script:Config.nicknames.ContainsKey($k)) { $nick = [string]$script:Config.nicknames[$k] }
        $shortMac = ''
        if ($a.MacAddress) { $shortMac = (Normalize-Mac $a.MacAddress); if ($shortMac.Length -ge 4) { $shortMac = $shortMac.Substring($shortMac.Length - 4) } }
        $st = if ($a.Status -eq 'Up') { '已连接' } else { '已断开' }
        $label = $a.Name
        if ($nick) { $label = '[' + $nick + '] ' + $label }
        $label = $label + '  ·…' + $shortMac + '· ' + $st
        $out += [pscustomobject]@{
            Index  = [int]$a.ifIndex
            Name   = $a.Name
            Mac    = $a.MacAddress
            Desc   = $a.InterfaceDescription
            Status = $a.Status
            Speed  = $a.LinkSpeed
            Text   = $label
        }
    }
    return @($out | Sort-Object -Property @{Expression = { if ($_.Status -eq 'Up') { 0 } else { 1 } }}, Index)
}

function Select-PreferredAdapter {
    param($Adapters, $Config)

    # 先找出「按 MAC 记住的那张卡」，但只在它在线时才优先用
    $byMac = $null
    if ($Config.lastMac) {
        $lm = Normalize-Mac $Config.lastMac
        $m = @($Adapters | Where-Object { (Normalize-Mac $_.Mac) -eq $lm } | Select-Object -First 1)
        if ($m.Count -gt 0) { $byMac = $m[0] }
    }

    # 1) 记住的网卡 且 当前已插线 —— 最优
    if ($byMac -and $byMac.Status -eq 'Up') {
        return @{ Item = $byMac; Reason = '按 MAC 记住的网卡（已连接）：' + $byMac.Name }
    }

    # 2) 有其它已连接的有线网卡 —— 换拓展坞/换网口时以“在线”为准
    $up = @($Adapters | Where-Object { $_.Status -eq 'Up' -and $_.Desc -notmatch 'Wi-?Fi|Wireless|WLAN|802\.11' } | Select-Object -First 1)
    if ($up.Count -gt 0) {
        if ($byMac -and $byMac.Index -ne $up[0].Index) {
            return @{ Item = $up[0]; Reason = '记住的网卡未插线，改用当前已连接的有线网卡：' + $up[0].Name }
        }
        return @{ Item = $up[0]; Reason = '自动选中已连接的有线网卡：' + $up[0].Name }
    }

    # 3) 按网卡描述关键字（同型号拓展坞兜底）
    if ($Config.preferDescription) {
        $kw = [string]$Config.preferDescription
        $m = @($Adapters | Where-Object { $_.Desc -like ('*' + $kw + '*') } | Select-Object -First 1)
        if ($m.Count -gt 0) { return @{ Item = $m[0]; Reason = '按网卡描述关键字自动选中：' + $m[0].Name } }
    }

    # 4) 记住的网卡（即使当前离线）
    if ($byMac) { return @{ Item = $byMac; Reason = '按 MAC 记住的网卡（当前未插线）：' + $byMac.Name } }

    # 5) 无有线时回退到任意已连接网卡（含 Wi-Fi），文案明确区分
    $anyUp = @($Adapters | Where-Object { $_.Status -eq 'Up' } | Select-Object -First 1)
    if ($anyUp.Count -gt 0) {
        return @{ Item = $anyUp[0]; Reason = '无已连接的有线网卡，回退到：' + $anyUp[0].Name }
    }

    $m = @($Adapters | Select-Object -First 1)
    if ($m.Count -gt 0) { return @{ Item = $m[0]; Reason = '未找到已连接网卡，选中第一张：' + $m[0].Name } }
    return $null
}

# ---------------- 网卡状态快照 ----------------
# 性能要点 1：Get-Net* 系列（NetAdapter/NetTCPIP/DnsClient 模块）在本机冷启动要 4~5 秒，
#             而它们底层的 CIM 类（MSFT_*）一次全量取只要几十到两百毫秒，取值完全一致。
# 性能要点 2：不再「每次选中一张卡就查一遍」，而是整屏数据一次取全、按 ifIndex 建索引，
#             之后切换网卡只查字典（<1ms）。刷新 / 应用之后才重建。
$script:NetSnap = $null

function New-AdapterInfoRecord {
    return [ordered]@{ IP = '(无)'; Mask = ''; Gateway = ''; DNS = ''; Dhcp = '未知'; Desc = ''; Mac = ''; Speed = '' }
}

function Get-NetSnapshot {
    param([switch]$Force)
    if ($script:NetSnap -and -not $Force) { return $script:NetSnap }

    $ns = 'root/StandardCimv2'
    $map = @{}
    foreach ($a in @(Get-CimInstance -Namespace $ns -ClassName MSFT_NetAdapter -ErrorAction SilentlyContinue)) {
        $i = [int]$a.InterfaceIndex
        if (-not $map.ContainsKey($i)) { $map[$i] = New-AdapterInfoRecord }
        $map[$i].Desc  = [string]$a.InterfaceDescription
        $map[$i].Speed = (Format-LinkSpeed $a.Speed)
    }

    # MAC 只有 Win32_NetworkAdapter 里有（MSFT_NetAdapter 不带）
    foreach ($w in @(Get-CimInstance Win32_NetworkAdapter -ErrorAction SilentlyContinue)) {
        if ($null -eq $w.InterfaceIndex -or -not $w.MACAddress) { continue }
        $i = [int]$w.InterfaceIndex
        if ($map.ContainsKey($i)) { $map[$i].Mac = ([string]$w.MACAddress -replace ':', '-') }
    }

    foreach ($f in @(Get-CimInstance -Namespace $ns -ClassName MSFT_NetIPInterface -ErrorAction SilentlyContinue)) {
        if ([int]$f.AddressFamily -ne 2) { continue }        # 2 = IPv4
        $i = [int]$f.InterfaceIndex
        if (-not $map.ContainsKey($i)) { continue }
        # 这个属性有时给数字枚举（1=Enabled），有时给字符串，两种都认
        $dv = $f.Dhcp
        $map[$i].Dhcp = if ($dv -eq 1 -or "$dv" -eq 'Enabled') { '自动 (DHCP)' } else { '手动 (静态)' }
    }

    foreach ($ad in @(Get-CimInstance -Namespace $ns -ClassName MSFT_NetIPAddress -ErrorAction SilentlyContinue)) {
        if ([int]$ad.AddressFamily -ne 2) { continue }
        $i = [int]$ad.InterfaceIndex
        if (-not $map.ContainsKey($i)) { continue }
        if ([string]$ad.IPAddress -eq '127.0.0.1') { continue }
        if ($map[$i].IP -ne '(无)') { continue }             # 每张卡只取第一条（含 169.254）
        $map[$i].IP   = [string]$ad.IPAddress
        $map[$i].Mask = Convert-PrefixToMask -Prefix ([int]$ad.PrefixLength)
    }

    foreach ($r in @(Get-CimInstance -Namespace $ns -ClassName MSFT_NetRoute -ErrorAction SilentlyContinue)) {
        if ([string]$r.DestinationPrefix -ne '0.0.0.0/0') { continue }
        $i = [int]$r.InterfaceIndex
        if ($map.ContainsKey($i) -and -not $map[$i].Gateway) { $map[$i].Gateway = [string]$r.NextHop }
    }

    foreach ($d in @(Get-CimInstance -Namespace $ns -ClassName MSFT_DNSClientServerAddress -ErrorAction SilentlyContinue)) {
        if ([int]$d.AddressFamily -ne 2) { continue }
        $i = [int]$d.InterfaceIndex
        if (-not $map.ContainsKey($i)) { continue }
        if ($map[$i].DNS -or -not $d.ServerAddresses) { continue }
        $map[$i].DNS = (@($d.ServerAddresses) -join ' , ')
    }

    $script:NetSnap = $map
    return $map
}

function Get-AdapterInfo {
    param([int]$Index, [switch]$Force)
    $map = Get-NetSnapshot -Force:$Force
    if ($map.ContainsKey($Index)) { return $map[$Index] }

    # 兜底：快照里没有这张卡（极少见，例如刚插上的拓展坞）
    $info = New-AdapterInfoRecord
    $na = Get-NetAdapter -InterfaceIndex $Index -ErrorAction SilentlyContinue | Select-Object -First 1
    if ($na) {
        $info.Desc  = [string]$na.InterfaceDescription
        $info.Mac   = [string]$na.MacAddress
        $info.Speed = [string]$na.LinkSpeed
    }
    return $info
}

# ---------------- 应用配置 ----------------
function Set-StaticIPv4 {
    param([int]$Index, [string]$IP, [string]$Mask, [string]$Gateway, [string]$Dns1, [string]$Dns2)

    # 备份当前手动地址与默认网关，失败时回滚，避免网卡留在无 IP 状态
    $backupAddrs = @()
    foreach ($a in @(Get-NetIPAddress -InterfaceIndex $Index -AddressFamily IPv4 -ErrorAction SilentlyContinue)) {
        if ($a.PrefixOrigin -eq 'Manual') {
            $backupAddrs += @{ IP = [string]$a.IPAddress; Prefix = [int]$a.PrefixLength }
        }
    }
    $backupGw = @()
    foreach ($r in @(Get-NetRoute -InterfaceIndex $Index -DestinationPrefix '0.0.0.0/0' -ErrorAction SilentlyContinue)) {
        $backupGw += [string]$r.NextHop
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
        if ($prefix -le 0) { throw ('无法解析子网掩码: ' + $Mask) }
        $p = @{ InterfaceIndex = $Index; IPAddress = $IP; PrefixLength = $prefix; ErrorAction = 'Stop' }
        if ($Gateway) { $p['DefaultGateway'] = $Gateway }
        New-NetIPAddress @p | Out-Null

        $dnsList = @()
        if ($Dns1) { $dnsList += $Dns1 }
        if ($Dns2) { $dnsList += $Dns2 }
        if ($dnsList.Count -gt 0) { Set-DnsClientServerAddress -InterfaceIndex $Index -ServerAddresses $dnsList -ErrorAction SilentlyContinue }
        else                      { Set-DnsClientServerAddress -InterfaceIndex $Index -ResetServerAddresses -ErrorAction SilentlyContinue }
    } catch {
        # 尽力恢复：先加回旧地址/网关，再尝试恢复 DHCP
        foreach ($b in $backupAddrs) {
            try {
                $rp = @{ InterfaceIndex = $Index; IPAddress = $b.IP; PrefixLength = $b.Prefix; ErrorAction = 'SilentlyContinue' }
                if ($backupGw.Count -gt 0 -and $backupGw[0]) { $rp['DefaultGateway'] = $backupGw[0] }
                New-NetIPAddress @rp | Out-Null
            } catch { }
        }
        if ($backupAddrs.Count -eq 0) {
            try { Set-NetIPInterface -InterfaceIndex $Index -AddressFamily IPv4 -Dhcp Enabled -ErrorAction SilentlyContinue } catch { }
        }
        throw
    }
}

function Set-DhcpIPv4 {
    param([int]$Index)

    $na = Get-NetAdapter -InterfaceIndex $Index -ErrorAction SilentlyContinue | Select-Object -First 1

    Get-NetIPAddress -InterfaceIndex $Index -AddressFamily IPv4 -ErrorAction SilentlyContinue |
        Where-Object { $_.PrefixOrigin -eq 'Manual' } |
        ForEach-Object { Remove-NetIPAddress -InterfaceIndex $Index -IPAddress $_.IPAddress -Confirm:$false -ErrorAction SilentlyContinue }

    Set-NetIPInterface -InterfaceIndex $Index -AddressFamily IPv4 -Dhcp Enabled -ErrorAction SilentlyContinue
    Set-DnsClientServerAddress -InterfaceIndex $Index -ResetServerAddresses -ErrorAction SilentlyContinue

    # 只对目标网卡 renew，避免踢掉 Wi-Fi/VPN 等其它接口
    if ($na -and $na.Name) {
        $n = [string]$na.Name
        try { & ipconfig.exe /release $n 2>$null | Out-Null } catch { }
        try { & ipconfig.exe /renew   $n 2>$null | Out-Null } catch { }
    } else {
        try { Restart-NetAdapter -InterfaceIndex $Index -Confirm:$false -ErrorAction SilentlyContinue } catch { }
    }
}

# ---------------- 桌面快捷方式自愈 ----------------
# 快捷方式被误删、或 PowerShell 升级换目录后自动重建（config.json 里加 "autoShortcut": false 可关闭）
$desktopLnk = Join-Path ([Environment]::GetFolderPath('Desktop')) 'NetIPSwitch.lnk'
if (-not $SelfTest) {
    $wantShortcut = $true
    $cfgPath = Join-Path $script:ScriptDir 'config.json'
    if (Test-Path -LiteralPath $cfgPath) {
        try {
            $j = Get-Content -LiteralPath $cfgPath -Raw -Encoding UTF8 -ErrorAction Stop | ConvertFrom-Json
            if ($null -ne $j.autoShortcut) { $wantShortcut = [bool]$j.autoShortcut }
        } catch { }
    }

    # 判断是否需要（重）建：不存在，或存在但指向的 exe 已经没了（PowerShell 升级换目录）
    $needCreate = $false
    if (-not (Test-Path -LiteralPath $desktopLnk)) {
        $needCreate = $true
    } else {
        try {
            $wshChk = New-Object -ComObject WScript.Shell
            $t = [string]$wshChk.CreateShortcut($desktopLnk).TargetPath
            if (-not $t -or -not (Test-Path -LiteralPath $t)) { $needCreate = $true }
        } catch { }
    }

    if ($wantShortcut -and $needCreate) {
        try {
            $exeName = if ($PSVersionTable.PSEdition -eq 'Core') { 'pwsh.exe' } else { 'powershell.exe' }
            $exePath = Join-Path $PSHOME $exeName
            if (-not (Test-Path -LiteralPath $exePath)) { $exePath = Join-Path $PSHOME 'powershell.exe' }
            $wsh = New-Object -ComObject WScript.Shell
            $sc = $wsh.CreateShortcut($desktopLnk)
            $sc.TargetPath = $exePath
            $sc.Arguments = '-NoProfile -ExecutionPolicy Bypass -File "' + $PSCommandPath + '"'
            $sc.WorkingDirectory = $script:ScriptDir
            $sc.IconLocation = (Join-Path $env:SystemRoot 'System32\netshell.dll') + ',0'
            $sc.Description = 'IPv4 Quick Switch'
            $sc.WindowStyle = 1
            $sc.Save()
        } catch { }
    }
}

# 只修桌面快捷方式：不开界面、不提权，给脚本/排错用
if ($EnsureShortcut) {
    if (Test-Path -LiteralPath $desktopLnk) {
        Write-Output ('OK  ' + $desktopLnk)
        exit 0
    }
    Write-Output 'FAIL 未能创建桌面快捷方式'
    exit 1
}

# ---------------- 自提权 ----------------
# 若当前跑在 Windows PowerShell 5.1 上且装有 PowerShell 7，则自动切到 pwsh
if ($PSVersionTable.PSEdition -ne 'Core') {
    $pwsh = $null
    foreach ($p in @((Join-Path $env:ProgramFiles 'PowerShell\7\pwsh.exe'), (Join-Path ${env:ProgramFiles(x86)} 'PowerShell\7\pwsh.exe'))) {
        if (Test-Path -LiteralPath $p) { $pwsh = $p; break }
    }
    if (-not $pwsh) {
        $c = Get-Command pwsh.exe -ErrorAction SilentlyContinue
        if ($c) { $pwsh = $c.Source }
    }
    if ($pwsh) {
        $fwd = @('-NoProfile', '-ExecutionPolicy', 'Bypass', '-File', $PSCommandPath)
        if ($SelfTest) { $fwd += '-SelfTest' }
        Start-Process -FilePath $pwsh -ArgumentList $fwd
        exit
    }
}

if (-not $SelfTest) {
    $wi = [Security.Principal.WindowsIdentity]::GetCurrent()
    $wp = New-Object Security.Principal.WindowsPrincipal -ArgumentList @($wi)
    if (-not $wp.IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)) {
        # 用当前宿主 exe 重启（pwsh 7 优先，回退 Windows PowerShell 5.1）
        $exeName = if ($PSVersionTable.PSEdition -eq 'Core') { 'pwsh.exe' } else { 'powershell.exe' }
        $exe = Join-Path $PSHOME $exeName
        Start-Process -FilePath $exe -Verb RunAs -ArgumentList @('-NoProfile', '-ExecutionPolicy', 'Bypass', '-File', $PSCommandPath)
        exit
    }
}

# ---------------- 自测模式 ----------------
if ($SelfTest) {
    Write-Output '=== NetIPSwitch 自测 ==='
    Write-Output ('脚本目录 : ' + $script:ScriptDir)
    Write-Output ('预设文件 : ' + $script:PresetFile)
    Write-Output ('配置文件 : ' + $script:ConfigFile)
    Write-Output ''
    Write-Output '--- 掩码/前缀转换 ---'
    Write-Output ('24 -> ' + (Convert-PrefixToMask -Prefix 24))
    Write-Output ('16 -> ' + (Convert-PrefixToMask -Prefix 16))
    Write-Output ('255.255.255.0 -> /' + (Convert-MaskToPrefix -Mask '255.255.255.0'))
    Write-Output ('255.255.0.0   -> /' + (Convert-MaskToPrefix -Mask '255.255.0.0'))
    Write-Output ('255.255.0.0 合法掩码? ' + (Test-ValidMask -Mask '255.255.0.0'))
    Write-Output ('255.0.255.0 合法掩码? ' + (Test-ValidMask -Mask '255.0.255.0'))
    Write-Output ('192.168.1.1 合法IP?   ' + (Test-ValidIP -Value '192.168.1.1'))
    Write-Output ('999.1.1.1 合法IP?     ' + (Test-ValidIP -Value '999.1.1.1'))
    Write-Output ''
    Write-Output '--- 物理网卡枚举 ---'
    $script:Config = Load-Config
    $list = Get-AdapterList -IncludeVirtual:$false
    Write-Output ('物理网卡数量: ' + $list.Count)
    foreach ($a in $list) {
        $i2 = Get-AdapterInfo -Index $a.Index
        Write-Output ('  [{0}] {1} | {2} | MAC={3} | IP={4} | {5}' -f $a.Index, $a.Name, $a.Status, $a.Mac, $i2.IP, $i2.Dhcp)
    }
    Write-Output ''
    Write-Output '--- 全部网卡(含虚拟) ---'
    foreach ($a in (Get-AdapterList -IncludeVirtual:$true)) {
        Write-Output ('  [{0}] {1} | {2}' -f $a.Index, $a.Name, $a.Desc)
    }
    Write-Output ''
    Write-Output '--- 自动选中推断 ---'
    $pick = Select-PreferredAdapter -Adapters $list -Config $script:Config
    if ($pick) { Write-Output ('  ' + $pick.Reason) } else { Write-Output '  (无可选项)' }
    Write-Output ''
    Write-Output '--- Beckhoff OUI 与 IP 匹配 ---'
    Write-Output ('00-01-05-89-03-8C 是Beckhoff? ' + (Test-BeckhoffMac -Mac '00-01-05-89-03-8C' -Ouis @('000105')))
    Write-Output ('E4-1F-D5-26-57-73 是Beckhoff? ' + (Test-BeckhoffMac -Mac 'E4-1F-D5-26-57-73' -Ouis @('000105')))
    $mm = Get-MatchedLocalIP -ControllerIP '169.254.65.141' -LastOctet 87
    Write-Output ('控制器 169.254.65.141 -> 本机 ' + $mm.IP + ' / ' + $mm.Mask)
    $mm2 = Get-MatchedLocalIP -ControllerIP '192.168.1.10' -LastOctet 87
    Write-Output ('控制器 192.168.1.10   -> 本机 ' + $mm2.IP + ' / ' + $mm2.Mask)
    $mm3 = Get-MatchedLocalIP -ControllerIP '192.168.1.87' -LastOctet 87
    Write-Output ('冲突 192.168.1.87/87 -> 本机 ' + $mm3.IP + ' (应避开 .87)')
    $mm4 = Get-MatchedLocalIP -ControllerIP '192.168.1.10' -LastOctet 255
    Write-Output ('非法末位 255         -> 本机 ' + $mm4.IP + ' (应回退到 87)')
    $okMatch = ($mm.IP -eq '169.254.65.87') -and ($mm2.IP -eq '192.168.1.87') -and ($mm3.IP -ne '192.168.1.87') -and ($mm4.IP -eq '192.168.1.87')
    Write-Output ('Get-MatchedLocalIP 断言: ' + $(if ($okMatch) { 'PASS' } else { 'FAIL' }))
    Write-Output ''
    Write-Output '--- tshark / 发现 ---'
    $tsh = Find-TsharkPath -Configured ([string]$script:Config.tsharkPath)
    Write-Output ('tsharkPath: ' + $tsh)
    if ($tsh -and (Test-Path -LiteralPath $tsh)) {
        Write-Output '  tshark 存在'
        Write-Output '  --- tshark -D 原始输出 ---'
        $raw = @(& $tsh -D 2>$null)
        foreach ($l in $raw) { Write-Output ('    ' + [string]$l) }
        Write-Output '  --- 本机 InterfaceGuid ---'
        foreach ($a in $list) {
            $gd = ''
            try { $gd = [string](Get-NetAdapter -InterfaceIndex $a.Index -ErrorAction Stop).InterfaceGuid } catch { }
            Write-Output ('    [' + $a.Index + '] ' + $a.Name + ' -> ' + $gd)
        }
        Write-Output '  --------------------------'
        $idxTest = if ($pick) { [int]$pick.Item.Index } else { [int]$list[0].Index }
        $dev = Get-TsharkDevice -Tshark $tsh -Index $idxTest
        Write-Output ('  抓包设备: ' + $dev)
        if ($dev) {
            $r = Invoke-ArpSniff -Tshark $tsh -Device $dev -Seconds 3 -Ouis @($script:Config.beckhoffOuis)
            if ($r) { Write-Output ('  嗅探命中: ' + $r.IP + ' / ' + $r.Mac) }
            else    { Write-Output '  嗅探 3 秒未捕获到 Beckhoff 帧（或无管理员权限）' }
        }
        $src = ''
        $pi = Get-AdapterInfo -Index $idxTest
        if ($pi.IP -and $pi.IP -ne '(无)') { $src = $pi.IP }
        $pr = Invoke-ArpProbe -Index $idxTest -Ouis @($script:Config.beckhoffOuis) -ExtraCandidates @('169.254.65.141') -SourceIP $src
        if ($pr -and @($pr).Count -gt 0) { Write-Output ('  主动探测命中: ' + (@($pr)[0].IP) + ' / ' + (@($pr)[0].Mac)) }
        else     { Write-Output '  主动探测未命中（控制器可能未响应 ARP，或不在邻居表）' }
    } else {
        Write-Output '  tshark 不存在（可把 tshark.exe 放到本目录 Tools\ 下，或在宿主机安装 Wireshark）'
    }
    Write-Output ''
    Write-Output '--- 预设 ---'
    foreach ($p in (Load-Presets)) { Write-Output ('  ' + $p.name + '  ' + $p.prefix + '  ' + $p.mask) }
    Write-Output ''
    Write-Output '=== 自测结束 ==='
    exit
}

# ---------------- GUI ----------------
Add-Type -AssemblyName System.Windows.Forms
Add-Type -AssemblyName System.Drawing
[System.Windows.Forms.Application]::EnableVisualStyles()

$script:Config = Load-Config

$font = New-Object System.Drawing.Font -ArgumentList @('Microsoft YaHei UI', 9)

$form = New-Object System.Windows.Forms.Form
$form.Text = 'IPv4 快速修改'
$form.Font = $font
$form.StartPosition = 'CenterScreen'
$form.FormBorderStyle = 'FixedDialog'
$form.MaximizeBox = $false
$form.ClientSize = New-Object System.Drawing.Size -ArgumentList @(458, 580)
$form.SuspendLayout()

# ---- 网卡选择 ----
$gbTop = New-Object System.Windows.Forms.GroupBox
$gbTop.Text = '网卡选择'
$gbTop.Location = New-Object System.Drawing.Point -ArgumentList @(12, 8)
$gbTop.Size = New-Object System.Drawing.Size -ArgumentList @(434, 118)

$lblAdapter = New-Object System.Windows.Forms.Label
$lblAdapter.Text = '网卡:'
$lblAdapter.Location = New-Object System.Drawing.Point -ArgumentList @(12, 24)
$lblAdapter.Size = New-Object System.Drawing.Size -ArgumentList @(40, 18)
$gbTop.Controls.Add($lblAdapter)

$cmbAdapter = New-Object System.Windows.Forms.ComboBox
$cmbAdapter.Location = New-Object System.Drawing.Point -ArgumentList @(54, 21)
$cmbAdapter.Size = New-Object System.Drawing.Size -ArgumentList @(258, 24)
$cmbAdapter.DropDownStyle = 'DropDownList'
$cmbAdapter.DisplayMember = 'Text'
$gbTop.Controls.Add($cmbAdapter)

$btnRefresh = New-Object System.Windows.Forms.Button
$btnRefresh.Text = '刷新'
$btnRefresh.Location = New-Object System.Drawing.Point -ArgumentList @(320, 20)
$btnRefresh.Size = New-Object System.Drawing.Size -ArgumentList @(100, 26)
$gbTop.Controls.Add($btnRefresh)

$lblDesc = New-Object System.Windows.Forms.Label
$lblDesc.Text = ''
$lblDesc.Location = New-Object System.Drawing.Point -ArgumentList @(12, 50)
$lblDesc.Size = New-Object System.Drawing.Size -ArgumentList @(410, 16)
$gbTop.Controls.Add($lblDesc)

$lblDetail = New-Object System.Windows.Forms.Label
$lblDetail.Text = ''
$lblDetail.Location = New-Object System.Drawing.Point -ArgumentList @(12, 68)
$lblDetail.Size = New-Object System.Drawing.Size -ArgumentList @(410, 16)
$gbTop.Controls.Add($lblDetail)

$chkRemember = New-Object System.Windows.Forms.CheckBox
$chkRemember.Text = '记住这张卡(按MAC)'
$chkRemember.Location = New-Object System.Drawing.Point -ArgumentList @(130, 88)
$chkRemember.Size = New-Object System.Drawing.Size -ArgumentList @(160, 18)
$chkRemember.Checked = $true
$gbTop.Controls.Add($chkRemember)

$tipMain = New-Object System.Windows.Forms.ToolTip
$tipMain.SetToolTip($chkRemember, '勾选后按 MAC 记住当前网卡；下次启动即使 Windows 把它改名成“以太网 N”也能自动选中。' +
    [Environment]::NewLine + '若换拓展坞导致 MAC 也变了，可在 config.json 的 preferDescription 里填型号关键字（如 Realtek USB），按型号匹配。')

$btnRename = New-Object System.Windows.Forms.Button
$btnRename.Text = '重命名为…'
$btnRename.Location = New-Object System.Drawing.Point -ArgumentList @(300, 86)
$btnRename.Size = New-Object System.Drawing.Size -ArgumentList @(122, 24)
$gbTop.Controls.Add($btnRename)

$chkVirtual = New-Object System.Windows.Forms.CheckBox
$chkVirtual.Text = '显示虚拟网卡'
$chkVirtual.Location = New-Object System.Drawing.Point -ArgumentList @(12, 88)
$chkVirtual.Size = New-Object System.Drawing.Size -ArgumentList @(110, 18)
$gbTop.Controls.Add($chkVirtual)

$form.Controls.Add($gbTop)

# ---- 当前配置 ----
$gbCur = New-Object System.Windows.Forms.GroupBox
$gbCur.Text = '当前配置'
$gbCur.Location = New-Object System.Drawing.Point -ArgumentList @(12, 132)
$gbCur.Size = New-Object System.Drawing.Size -ArgumentList @(434, 112)

$lblCurIP = New-Object System.Windows.Forms.Label
$lblCurIP.Location = New-Object System.Drawing.Point -ArgumentList @(12, 24)
$lblCurIP.Size = New-Object System.Drawing.Size -ArgumentList @(200, 16)
$gbCur.Controls.Add($lblCurIP)

$lblCurMode = New-Object System.Windows.Forms.Label
$lblCurMode.Location = New-Object System.Drawing.Point -ArgumentList @(224, 24)
$lblCurMode.Size = New-Object System.Drawing.Size -ArgumentList @(200, 16)
$gbCur.Controls.Add($lblCurMode)

$lblCurMask = New-Object System.Windows.Forms.Label
$lblCurMask.Location = New-Object System.Drawing.Point -ArgumentList @(12, 46)
$lblCurMask.Size = New-Object System.Drawing.Size -ArgumentList @(200, 16)
$gbCur.Controls.Add($lblCurMask)

$lblCurGw = New-Object System.Windows.Forms.Label
$lblCurGw.Location = New-Object System.Drawing.Point -ArgumentList @(224, 46)
$lblCurGw.Size = New-Object System.Drawing.Size -ArgumentList @(200, 16)
$gbCur.Controls.Add($lblCurGw)

$lblCurDns = New-Object System.Windows.Forms.Label
$lblCurDns.Location = New-Object System.Drawing.Point -ArgumentList @(12, 68)
$lblCurDns.Size = New-Object System.Drawing.Size -ArgumentList @(410, 16)
$gbCur.Controls.Add($lblCurDns)

$lblFound = New-Object System.Windows.Forms.Label
$lblFound.Location = New-Object System.Drawing.Point -ArgumentList @(12, 90)
$lblFound.Size = New-Object System.Drawing.Size -ArgumentList @(410, 16)
$lblFound.Text = '控制器: 未发现（可点“发现控制器”）'
$lblFound.ForeColor = [System.Drawing.Color]::DimGray
$gbCur.Controls.Add($lblFound)

$form.Controls.Add($gbCur)

# ---- 常用网段 ----
$gbPre = New-Object System.Windows.Forms.GroupBox
$gbPre.Text = '常用网段（点击自动填入前缀，光标停在末尾，补最后几位即可）'
$gbPre.Location = New-Object System.Drawing.Point -ArgumentList @(12, 250)
$gbPre.Size = New-Object System.Drawing.Size -ArgumentList @(434, 96)

$flp = New-Object System.Windows.Forms.FlowLayoutPanel
$flp.Location = New-Object System.Drawing.Point -ArgumentList @(10, 22)
$flp.Size = New-Object System.Drawing.Size -ArgumentList @(414, 62)
$flp.FlowDirection = 'LeftToRight'
$flp.WrapContents = $true
$flp.AutoScroll = $true
$gbPre.Controls.Add($flp)
$form.Controls.Add($gbPre)

# ---- 修改为 ----
$gbSet = New-Object System.Windows.Forms.GroupBox
$gbSet.Text = '修改为'
$gbSet.Location = New-Object System.Drawing.Point -ArgumentList @(12, 352)
$gbSet.Size = New-Object System.Drawing.Size -ArgumentList @(434, 166)

$rbDhcp = New-Object System.Windows.Forms.RadioButton
$rbDhcp.Text = '自动获得 IP 地址 (DHCP)'
$rbDhcp.Location = New-Object System.Drawing.Point -ArgumentList @(12, 22)
$rbDhcp.Size = New-Object System.Drawing.Size -ArgumentList @(240, 18)
$gbSet.Controls.Add($rbDhcp)

$rbStatic = New-Object System.Windows.Forms.RadioButton
$rbStatic.Text = '使用下面的 IP 地址'
$rbStatic.Location = New-Object System.Drawing.Point -ArgumentList @(12, 46)
$rbStatic.Size = New-Object System.Drawing.Size -ArgumentList @(240, 18)
$rbStatic.Checked = $true
$gbSet.Controls.Add($rbStatic)

function New-Field {
    param($Label, $X, $Y, $W)
    $X = [int]$X; $Y = [int]$Y; $W = [int]$W
    $l = New-Object System.Windows.Forms.Label
    $l.Text = $Label
    $l.Location = New-Object System.Drawing.Point -ArgumentList @($X, ($Y + 3))
    $l.Size = New-Object System.Drawing.Size -ArgumentList @(66, 16)
    $gbSet.Controls.Add($l)
    $t = New-Object System.Windows.Forms.TextBox
    $t.Location = New-Object System.Drawing.Point -ArgumentList @(($X + 70), $Y)
    $t.Size = New-Object System.Drawing.Size -ArgumentList @($W, 22)
    $gbSet.Controls.Add($t)
    return $t
}

$txtIP   = New-Field -Label 'IP 地址'  -X 34  -Y 76  -W 148
$txtMask = New-Field -Label '子网掩码' -X 34  -Y 102 -W 148
$txtGw   = New-Field -Label '默认网关' -X 34  -Y 128 -W 148
$txtDns1 = New-Field -Label '首选 DNS' -X 268 -Y 76  -W 96
$txtDns2 = New-Field -Label '备用 DNS' -X 268 -Y 102 -W 96

$lblNote = New-Object System.Windows.Forms.Label
$lblNote.Text = '网关与 DNS 可留空'
$lblNote.Location = New-Object System.Drawing.Point -ArgumentList @(268, 131)
$lblNote.Size = New-Object System.Drawing.Size -ArgumentList @(160, 16)
$lblNote.ForeColor = [System.Drawing.Color]::DimGray
$gbSet.Controls.Add($lblNote)

$form.Controls.Add($gbSet)

# ---- 底部按钮 ----
$btnApply = New-Object System.Windows.Forms.Button
$btnApply.Text = '应用'
$btnApply.Location = New-Object System.Drawing.Point -ArgumentList @(12, 524)
$btnApply.Size = New-Object System.Drawing.Size -ArgumentList @(80, 30)
$form.Controls.Add($btnApply)

$btnDiscover = New-Object System.Windows.Forms.Button
$btnDiscover.Text = '发现控制器'
$btnDiscover.Location = New-Object System.Drawing.Point -ArgumentList @(100, 524)
$btnDiscover.Size = New-Object System.Drawing.Size -ArgumentList @(108, 30)
$form.Controls.Add($btnDiscover)

$btnNcpa = New-Object System.Windows.Forms.Button
$btnNcpa.Text = '打开网络连接'
$btnNcpa.Location = New-Object System.Drawing.Point -ArgumentList @(216, 524)
$btnNcpa.Size = New-Object System.Drawing.Size -ArgumentList @(118, 30)
$form.Controls.Add($btnNcpa)

$btnClose = New-Object System.Windows.Forms.Button
$btnClose.Text = '关闭'
$btnClose.Location = New-Object System.Drawing.Point -ArgumentList @(342, 524)
$btnClose.Size = New-Object System.Drawing.Size -ArgumentList @(104, 30)
$form.Controls.Add($btnClose)

# ---- 状态栏 ----
$ss = New-Object System.Windows.Forms.StatusStrip
$lblStatus = New-Object System.Windows.Forms.ToolStripStatusLabel
$lblStatus.Text = '就绪'
$lblStatus.Spring = $true
$lblStatus.TextAlign = 'MiddleLeft'
[void]$ss.Items.Add($lblStatus)
$ss.SizingGrip = $false
$form.Controls.Add($ss)

# ---- 逻辑 ----
$script:SuppressSel = $false   # 重建网卡列表期间抑制选中事件，防止重复查询

function Set-Status {
    param([string]$Text)
    $lblStatus.Text = $Text
    [System.Windows.Forms.Application]::DoEvents()
}

# 替代 Microsoft.VisualBasic 的 InputBox，纯 WinForms，5.1 / 7 通用
function Show-InputDialog {
    param([string]$Title, [string]$Message, [string]$Default)
    $frm = New-Object System.Windows.Forms.Form
    $frm.Text = $Title
    $frm.FormBorderStyle = 'FixedDialog'
    $frm.StartPosition = 'CenterParent'
    $frm.MaximizeBox = $false
    $frm.MinimizeBox = $false
    $frm.ClientSize = New-Object System.Drawing.Size -ArgumentList @(330, 118)

    $lbl = New-Object System.Windows.Forms.Label
    $lbl.Text = $Message
    $lbl.Location = New-Object System.Drawing.Point -ArgumentList @(10, 10)
    $lbl.Size = New-Object System.Drawing.Size -ArgumentList @(310, 34)
    $frm.Controls.Add($lbl)

    $txt = New-Object System.Windows.Forms.TextBox
    $txt.Text = $Default
    $txt.Location = New-Object System.Drawing.Point -ArgumentList @(10, 48)
    $txt.Size = New-Object System.Drawing.Size -ArgumentList @(310, 22)
    $frm.Controls.Add($txt)

    $ok = New-Object System.Windows.Forms.Button
    $ok.Text = '确定'
    $ok.DialogResult = 'OK'
    $ok.Location = New-Object System.Drawing.Point -ArgumentList @(155, 80)
    $ok.Size = New-Object System.Drawing.Size -ArgumentList @(78, 26)
    $frm.Controls.Add($ok)

    $cancel = New-Object System.Windows.Forms.Button
    $cancel.Text = '取消'
    $cancel.DialogResult = 'Cancel'
    $cancel.Location = New-Object System.Drawing.Point -ArgumentList @(242, 80)
    $cancel.Size = New-Object System.Drawing.Size -ArgumentList @(78, 26)
    $frm.Controls.Add($cancel)

    $frm.AcceptButton = $ok
    $frm.CancelButton = $cancel
    $r = $frm.ShowDialog($script:form)
    $frm.Dispose()
    if ($r -eq 'OK') { return $txt.Text }
    return ''
}

function Show-SelectDialog {
    param([string]$Title, [string]$Message, [object[]]$Items, [string]$DisplayProperty = 'Text')
    if (-not $Items -or $Items.Count -eq 0) { return $null }
    $frm = New-Object System.Windows.Forms.Form
    $frm.Text = $Title
    $frm.FormBorderStyle = 'FixedDialog'
    $frm.StartPosition = 'CenterParent'
    $frm.MaximizeBox = $false
    $frm.MinimizeBox = $false
    $frm.ClientSize = New-Object System.Drawing.Size -ArgumentList @(380, 220)

    $lbl = New-Object System.Windows.Forms.Label
    $lbl.Text = $Message
    $lbl.Location = New-Object System.Drawing.Point -ArgumentList @(10, 10)
    $lbl.Size = New-Object System.Drawing.Size -ArgumentList @(360, 32)
    $frm.Controls.Add($lbl)

    $lb = New-Object System.Windows.Forms.ListBox
    $lb.Location = New-Object System.Drawing.Point -ArgumentList @(10, 46)
    $lb.Size = New-Object System.Drawing.Size -ArgumentList @(360, 120)
    $lb.DisplayMember = $DisplayProperty
    foreach ($i in $Items) { [void]$lb.Items.Add($i) }
    if ($lb.Items.Count -gt 0) { $lb.SelectedIndex = 0 }
    $frm.Controls.Add($lb)

    $ok = New-Object System.Windows.Forms.Button
    $ok.Text = '确定'
    $ok.DialogResult = 'OK'
    $ok.Location = New-Object System.Drawing.Point -ArgumentList @(202, 180)
    $ok.Size = New-Object System.Drawing.Size -ArgumentList @(78, 26)
    $frm.Controls.Add($ok)

    $cancel = New-Object System.Windows.Forms.Button
    $cancel.Text = '取消'
    $cancel.DialogResult = 'Cancel'
    $cancel.Location = New-Object System.Drawing.Point -ArgumentList @(288, 180)
    $cancel.Size = New-Object System.Drawing.Size -ArgumentList @(78, 26)
    $frm.Controls.Add($cancel)

    $frm.AcceptButton = $ok
    $frm.CancelButton = $cancel
    $r = $frm.ShowDialog($script:form)
    $sel = $lb.SelectedItem
    $frm.Dispose()
    if ($r -eq 'OK' -and $sel) { return $sel }
    return $null
}

function Update-AdapterInfo {
    param($Item, [switch]$Force)
    if (-not $Item) { return }
    $info = Get-AdapterInfo -Index ([int]$Item.Index) -Force:$Force
    $lblDesc.Text = [string]$info.Desc
    $lblDetail.Text = ('速率 {0}   |   MAC {1}' -f $info.Speed, $info.Mac)
    $lblCurIP.Text   = 'IP 地址 : ' + $info.IP
    $lblCurMode.Text = '获取方式: ' + $info.Dhcp
    $lblCurMask.Text = '子网掩码: ' + $info.Mask
    $lblCurGw.Text   = '默认网关: ' + $info.Gateway
    $lblCurDns.Text  = 'DNS     : ' + $info.DNS

    $txtIP.Text   = if ($info.IP -ne '(无)') { $info.IP } else { '' }
    $txtMask.Text = $info.Mask
    $txtGw.Text   = $info.Gateway
    $dnsArr = @()
    if ($info.DNS) { $dnsArr = @($info.DNS -split ',' | ForEach-Object { $_.Trim() } | Where-Object { $_ }) }
    $txtDns1.Text = if ($dnsArr.Count -gt 0) { $dnsArr[0] } else { '' }
    $txtDns2.Text = if ($dnsArr.Count -gt 1) { $dnsArr[1] } else { '' }

    if ($info.Dhcp -like '自动*') { $rbDhcp.Checked = $true } else { $rbStatic.Checked = $true }
    Sync-Inputs
}

function Sync-Inputs {
    $en = $rbStatic.Checked
    $txtIP.Enabled = $en
    $txtMask.Enabled = $en
    $txtGw.Enabled = $en
    $txtDns1.Enabled = $en
    $txtDns2.Enabled = $en
}

function Reload-Adapters {
    param([string]$SelectMac = '')
    $script:NetSnap = $null          # 刷新时让快照失效，只在此处重查一次
    $script:SuppressSel = $true      # 重建列表期间不触发选中事件，避免重复查询
    try {
        $list = Get-AdapterList -IncludeVirtual ([bool]$chkVirtual.Checked)
        $cmbAdapter.Items.Clear()
        foreach ($a in $list) { [void]$cmbAdapter.Items.Add($a) }

        if ($list.Count -eq 0) {
            Set-Status '未检测到网卡（可勾选“显示虚拟网卡”）'
            return
        }

        $target = $null
        if ($SelectMac) {
            $sm = Normalize-Mac $SelectMac
            $f = @($list | Where-Object { (Normalize-Mac $_.Mac) -eq $sm } | Select-Object -First 1)
            if ($f.Count -gt 0) { $target = $f[0] }
        }
        if (-not $target) {
            $pick = Select-PreferredAdapter -Adapters $list -Config $script:Config
            if ($pick) { $target = $pick.Item; Set-Status $pick.Reason }
        }
        if ($target) { $cmbAdapter.SelectedItem = $target }
        else         { $cmbAdapter.SelectedIndex = 0 }
    } finally {
        $script:SuppressSel = $false
    }
    Update-AdapterInfo -Item $cmbAdapter.SelectedItem
}

# 预设按钮
$tipPreset = New-Object System.Windows.Forms.ToolTip   # 一个共享，避免每个按钮各建一个组件
$flp.SuspendLayout()
foreach ($p in (Load-Presets)) {
    $btn = New-Object System.Windows.Forms.Button
    $btn.Text = [string]$p.prefix
    $btn.Size = New-Object System.Drawing.Size -ArgumentList @(96, 26)
    $btn.Tag = $p
    $tipPreset.SetToolTip($btn, ([string]$p.name + '  →  ' + [string]$p.prefix + '  掩码 ' + [string]$p.mask))
    $btn.Add_Click({
        $pp = $this.Tag
        $rbStatic.Checked = $true
        $txtIP.Text = [string]$pp.prefix
        $txtMask.Text = [string]$pp.mask
        if ($pp.gateway) { $txtGw.Text = [string]$pp.gateway }
        $txtIP.Focus()
        $txtIP.SelectionStart = $txtIP.Text.Length
        $txtIP.SelectionLength = 0
        Set-Status ('已填入网段 ' + $pp.prefix + '，请补完后面的数字')
    })
    $flp.Controls.Add($btn)
}
$flp.ResumeLayout($true)

$cmbAdapter.Add_SelectedIndexChanged({
    if ($script:SuppressSel) { return }
    Update-AdapterInfo -Item $cmbAdapter.SelectedItem
})
$rbDhcp.Add_CheckedChanged({ Sync-Inputs })
$rbStatic.Add_CheckedChanged({ Sync-Inputs })

function Get-SelectedMac {
    if ($cmbAdapter.SelectedItem) { return [string]$cmbAdapter.SelectedItem.Mac }
    return ''
}
$btnRefresh.Add_Click({ Reload-Adapters -SelectMac (Get-SelectedMac) })
$chkVirtual.Add_CheckedChanged({ Reload-Adapters -SelectMac (Get-SelectedMac) })

$btnNcpa.Add_Click({
    Set-Status '正在打开「网络连接」…'
    [System.Windows.Forms.Application]::DoEvents()
    try {
        # 把 CLSID 交给已在运行的 explorer，比启动控制面板宿主快得多
        Start-Process -FilePath 'explorer.exe' -ArgumentList 'shell:::{7007ACC7-3202-11D1-AAD2-00805FC1270E}' -ErrorAction Stop
        Set-Status '已打开「网络连接」'
    } catch {
        try {
            Start-Process -FilePath 'control.exe' -ArgumentList 'ncpa.cpl' -ErrorAction Stop
            Set-Status '已打开「网络连接」（备用方式）'
        } catch {
            Set-Status ('打开失败：' + $_.Exception.Message)
        }
    }
})
$btnClose.Add_Click({ $form.Close() })

$btnDiscover.Add_Click({
    $sel = $cmbAdapter.SelectedItem
    if (-not $sel) {
        [System.Windows.Forms.MessageBox]::Show('请先选择一张网卡。', '提示',
            [System.Windows.Forms.MessageBoxButtons]::OK, [System.Windows.Forms.MessageBoxIcon]::Information) | Out-Null
        return
    }
    $idx = [int]$sel.Index
    $ouiList = @($script:Config.beckhoffOuis)
    $btnDiscover.Enabled = $false
    $btnApply.Enabled = $false
    $form.UseWaitCursor = $true
    try {
        $curInfo = Get-AdapterInfo -Index $idx
        $srcIP = ''
        if ($curInfo.IP -and $curInfo.IP -ne '(无)') { $srcIP = [string]$curInfo.IP }

        # 收集全部命中（按 MAC 去重），多台时再让用户选
        $found = [ordered]@{}

        # 1) ARP 缓存（最快，0 延迟，前提是之前通信过）
        Set-Status '1/4 检查 ARP 缓存…'
        Add-BeckhoffHit -FoundMap $found -Res (Get-BeckhoffFromNeighborCache -Index $idx -Ouis $ouiList) -How 'ARP 缓存'

        # 2) 并发扫网段：本机 IP 所在 /24 + 上次控制器 IP 所在 /24（绑定本机出口）
        if ($found.Count -eq 0) {
            $prefixes = New-Object System.Collections.ArrayList
            if ($srcIP) {
                $p = ([string]$srcIP).Split('.')
                if ($p.Count -eq 4) { [void]$prefixes.Add($p[0] + '.' + $p[1] + '.' + $p[2] + '.') }
            }
            if ($script:Config.lastControllerIp) {
                $p = ([string]$script:Config.lastControllerIp).Split('.')
                if ($p.Count -eq 4) { [void]$prefixes.Add($p[0] + '.' + $p[1] + '.' + $p[2] + '.') }
            }
            if ($script:Config.sweepExtraPrefixes) {
                foreach ($x in @($script:Config.sweepExtraPrefixes)) { if ($x) { [void]$prefixes.Add([string]$x) } }
            }
            $prefixes = @($prefixes | Select-Object -Unique)
            if ($prefixes.Count -gt 0) {
                Set-Status ('2/4 扫描网段 ' + ($prefixes -join ' ') + '0/24，约 3 秒…')
                [System.Windows.Forms.Application]::DoEvents()
                $neigh = Invoke-ArpSweep -Index $idx -BasePrefixes $prefixes -SourceIP $srcIP
                $hits = @()
                foreach ($n in $neigh) {
                    $mac = [string]$n.LinkLayerAddress
                    if (-not $mac -or $mac -eq '00-00-00-00-00-00' -or $mac -eq 'FF-FF-FF-FF-FF-FF') { continue }
                    if (Test-BeckhoffMac -Mac $mac -Ouis $ouiList) {
                        $hits += @{ IP = [string]$n.IPAddress; Mac = $mac }
                    }
                }
                Add-BeckhoffHit -FoundMap $found -Res $hits -How '网段扫描'
            }
        }

        # 3) 广播 ping 唤醒
        if ($found.Count -eq 0) {
            Set-Status '3/4 广播探测…'
            [System.Windows.Forms.Application]::DoEvents()
            Invoke-BroadcastPing -Targets @('169.254.255.255', '255.255.255.255') -SourceIP $srcIP
            Add-BeckhoffHit -FoundMap $found -Res (Get-BeckhoffFromNeighborCache -Index $idx -Ouis $ouiList) -How '广播探测'
        }

        # 4) 被动嗅探（需要 tshark + 管理员；靠控制器 link-up 那一刻的 Probe/宣告）
        if ($found.Count -eq 0) {
            $tshark = Find-TsharkPath -Configured ([string]$script:Config.tsharkPath)
            if ($tshark) { $script:Config.tsharkPath = $tshark }
            if ($tshark -and (Test-Path -LiteralPath $tshark)) {
                Set-Status '4/4 定位抓包接口…'
                [System.Windows.Forms.Application]::DoEvents()
                $dev = Get-TsharkDevice -Tshark $tshark -Index $idx
                if ($dev) {
                    Set-Status ('4/4 嗅探 ARP（' + $script:Config.sniffSeconds + ' 秒）—— 现在插拔网线/给控制器上电')
                    [System.Windows.Forms.Application]::DoEvents()
                    $sniffed = Invoke-ArpSniff -Tshark $tshark -Device $dev -Seconds ([int]$script:Config.sniffSeconds) -Ouis $ouiList
                    Add-BeckhoffHit -FoundMap $found -Res $sniffed -How 'ARP 嗅探'
                } else {
                    Set-Status '无法定位抓包接口（tshark 需管理员权限），可在 config.json 里手写 npcapDevice'
                }
            }
        }

        if ($found.Count -eq 0) {
            $lblFound.Text = '控制器: 未发现'
            $lblFound.ForeColor = [System.Drawing.Color]::DimGray
            Set-Status '未发现 Beckhoff 设备'
            [System.Windows.Forms.MessageBox]::Show(
                '未发现 Beckhoff 设备（OUI ' + ($ouiList -join ', ') + '）。' + [Environment]::NewLine +
                [Environment]::NewLine +
                '为什么：控制器只在网口 link-up 那一刻（上电 / 插拔网线）才发 ARP Probe 和宣告，' +
                '之后就一直静默，ARP 不会周期性广播自己的 IP。' + [Environment]::NewLine + [Environment]::NewLine +
                '已尝试：' + [Environment]::NewLine +
                '  1) ARP 缓存   2) 扫描本机网段 + 上次控制器网段   3) 广播探测   4) tshark 嗅探' +
                [Environment]::NewLine + [Environment]::NewLine +
                '接下来可以：' + [Environment]::NewLine +
                '  1) 插拔网线 / 控制器上电 —— 制造一次 link-up，再点“发现控制器”' + [Environment]::NewLine +
                '  2) 先用“应用”把本机设成 169.254.x.x/16，再点发现（扫描会基于本机网段）' + [Environment]::NewLine +
                '  3) 检查 tshark（可放在本目录 Tools\ 下）或 config.json 的 npcapDevice' + [Environment]::NewLine +
                '  4) 调大 sniffSeconds' + [Environment]::NewLine + [Environment]::NewLine +
                '根治办法：在 TwinCAT 里给控制器配固定 IP，别用 169.254 自动地址。',
                '未发现设备', [System.Windows.Forms.MessageBoxButtons]::OK,
                [System.Windows.Forms.MessageBoxIcon]::Information) | Out-Null
            return
        }

        $res = $null
        $how = ''
        if ($found.Count -eq 1) {
            $only = @($found.Values)[0]
            $res = $only
            $how = [string]$only.How
        } else {
            $items = @()
            foreach ($v in $found.Values) {
                $items += [pscustomobject]@{
                    Text = ('{0}   MAC {1}   [{2}]' -f $v.IP, $v.Mac, $v.How)
                    IP   = [string]$v.IP
                    Mac  = [string]$v.Mac
                    How  = [string]$v.How
                }
            }
            $picked = Show-SelectDialog -Title '发现多台控制器' -Message ('找到 ' + $found.Count + ' 台 Beckhoff 设备，请选择要连接的：') -Items $items
            if (-not $picked) {
                Set-Status '已取消（发现多台设备）'
                return
            }
            $res = @{ IP = [string]$picked.IP; Mac = [string]$picked.Mac }
            $how = [string]$picked.How
        }

        $script:Config.lastControllerIp  = $res.IP
        $script:Config.lastControllerMac = $res.Mac
        Save-Config -Config $script:Config

        $m = Get-MatchedLocalIP -ControllerIP $res.IP -LastOctet ([int]$script:Config.myLastOctet)
        if ($m) {
            $rbStatic.Checked = $true
            $txtIP.Text = $m.IP
            $txtMask.Text = $m.Mask
            $txtGw.Text = ''
        }
        $lblFound.Text = ('控制器: ' + $res.IP + '   MAC ' + $res.Mac + '   [' + $how + ']')
        $lblFound.ForeColor = [System.Drawing.Color]::DarkGreen
        Set-Status ('找到控制器 ' + $res.IP + ' (' + $how + ') → 已填入 ' + ($m.IP) + '，请在“确认应用”对话框中点是')
        if ($m) { $btnApply.PerformClick() }
    } finally {
        $btnDiscover.Enabled = $true
        $btnApply.Enabled = $true
        $form.UseWaitCursor = $false
    }
})

$btnRename.Add_Click({
    $sel = $cmbAdapter.SelectedItem
    if (-not $sel) { return }
    $cur = [string]$sel.Name
    $mac = [string]$sel.Mac
    $newName = Show-InputDialog -Title '重命名网卡' -Message ('给这张网卡起个固定名字（例如：PLC调试口）。' + [Environment]::NewLine + '重命名后 Windows 会记住，同一个口插回来不再递增成「以太网 N」。') -Default $cur
    if (-not $newName) { return }
    $newName = $newName.Trim()
    if (-not $newName -or $newName -eq $cur) { return }
    try {
        Rename-NetAdapter -InputObject (Get-NetAdapter -InterfaceIndex ([int]$sel.Index) -ErrorAction Stop) -NewName $newName -ErrorAction Stop
        $k = Normalize-Mac $mac
        if ($k) { $script:Config.nicknames[$k] = $newName }
        Save-Config -Config $script:Config
        Set-Status ('已重命名为 ' + $newName + '（已按 MAC 记住）')
        Reload-Adapters -SelectMac $mac
    } catch {
        [System.Windows.Forms.MessageBox]::Show('重命名失败：' + $_.Exception.Message, '错误',
            [System.Windows.Forms.MessageBoxButtons]::OK, [System.Windows.Forms.MessageBoxIcon]::Error) | Out-Null
    }
})

$btnApply.Add_Click({
    $sel = $cmbAdapter.SelectedItem
    if (-not $sel) {
        [System.Windows.Forms.MessageBox]::Show('请先选择一张网卡。', '提示',
            [System.Windows.Forms.MessageBoxButtons]::OK, [System.Windows.Forms.MessageBoxIcon]::Information) | Out-Null
        return
    }
    $idx = [int]$sel.Index
    $name = [string]$sel.Name
    $btnApply.Enabled = $false
    $btnDiscover.Enabled = $false
    $form.UseWaitCursor = $true
    try {
        if ($chkRemember.Checked) {
            $script:Config.lastMac = [string]$sel.Mac
            Save-Config -Config $script:Config
        }

        if ($rbDhcp.Checked) {
            $yn = [System.Windows.Forms.MessageBox]::Show(
                ('将把「' + $name + '」切换为自动获取 (DHCP)。' + [Environment]::NewLine + '是否继续？'),
                '确认应用',
                [System.Windows.Forms.MessageBoxButtons]::YesNo,
                [System.Windows.Forms.MessageBoxIcon]::Question)
            if ($yn -ne [System.Windows.Forms.DialogResult]::Yes) {
                Set-Status '已取消'
                return
            }
            Set-Status ('正在把「' + $name + '」切换为自动获取 (DHCP)…')
            [System.Windows.Forms.Application]::DoEvents()
            Set-DhcpIPv4 -Index $idx
            Start-Sleep -Milliseconds 800
            Update-AdapterInfo -Item $sel -Force
            Set-Status ('完成：「' + $name + '」已切换为自动获取 (DHCP)')
        } else {
            $ip   = $txtIP.Text.Trim()
            $mask = $txtMask.Text.Trim()
            $gw   = $txtGw.Text.Trim()
            $d1   = $txtDns1.Text.Trim()
            $d2   = $txtDns2.Text.Trim()

            if (-not (Test-ValidIP -Value $ip)) {
                [System.Windows.Forms.MessageBox]::Show('IP 地址格式不正确：' + $ip, '输入错误',
                    [System.Windows.Forms.MessageBoxButtons]::OK, [System.Windows.Forms.MessageBoxIcon]::Warning) | Out-Null
                $txtIP.Focus(); return
            }
            if (-not (Test-ValidMask -Mask $mask)) {
                [System.Windows.Forms.MessageBox]::Show('子网掩码不正确：' + $mask + [Environment]::NewLine + '示例：255.255.255.0', '输入错误',
                    [System.Windows.Forms.MessageBoxButtons]::OK, [System.Windows.Forms.MessageBoxIcon]::Warning) | Out-Null
                $txtMask.Focus(); return
            }
            if ($gw -and -not (Test-ValidIP -Value $gw)) {
                [System.Windows.Forms.MessageBox]::Show('默认网关格式不正确：' + $gw, '输入错误',
                    [System.Windows.Forms.MessageBoxButtons]::OK, [System.Windows.Forms.MessageBoxIcon]::Warning) | Out-Null
                $txtGw.Focus(); return
            }
            if ($d1 -and -not (Test-ValidIP -Value $d1)) {
                [System.Windows.Forms.MessageBox]::Show('首选 DNS 格式不正确：' + $d1, '输入错误',
                    [System.Windows.Forms.MessageBoxButtons]::OK, [System.Windows.Forms.MessageBoxIcon]::Warning) | Out-Null
                $txtDns1.Focus(); return
            }
            if ($d2 -and -not (Test-ValidIP -Value $d2)) {
                [System.Windows.Forms.MessageBox]::Show('备用 DNS 格式不正确：' + $d2, '输入错误',
                    [System.Windows.Forms.MessageBoxButtons]::OK, [System.Windows.Forms.MessageBoxIcon]::Warning) | Out-Null
                $txtDns2.Focus(); return
            }

            $px = Convert-MaskToPrefix -Mask $mask
            $yn = [System.Windows.Forms.MessageBox]::Show(
                ('将把「' + $name + '」设为：' + [Environment]::NewLine +
                 '  IP      ' + $ip + '/' + $px + [Environment]::NewLine +
                 '  掩码    ' + $mask + [Environment]::NewLine +
                 '  网关    ' + $(if ($gw) { $gw } else { '(空)' }) + [Environment]::NewLine +
                 [Environment]::NewLine + '是否继续？'),
                '确认应用',
                [System.Windows.Forms.MessageBoxButtons]::YesNo,
                [System.Windows.Forms.MessageBoxIcon]::Question)
            if ($yn -ne [System.Windows.Forms.DialogResult]::Yes) {
                Set-Status '已取消'
                return
            }

            Set-Status ('正在把「' + $name + '」设为 ' + $ip + '/' + $px + ' …')
            [System.Windows.Forms.Application]::DoEvents()
            Set-StaticIPv4 -Index $idx -IP $ip -Mask $mask -Gateway $gw -Dns1 $d1 -Dns2 $d2
            Start-Sleep -Milliseconds 500
            Update-AdapterInfo -Item $sel -Force
            $msg = ('完成：「' + $name + '」= ' + $ip + '/' + $px)

            # 若已发现控制器，快速探测一次连通性
            if ($script:Config.lastControllerIp -and (Test-ValidIP -Value $script:Config.lastControllerIp)) {
                $target = [string]$script:Config.lastControllerIp
                try {
                    $png = New-Object System.Net.NetworkInformation.Ping
                    $pr = $png.Send($target, 800)
                    if ($pr -and $pr.Status -eq [System.Net.NetworkInformation.IPStatus]::Success) {
                        $msg += ('  |  控制器 ' + $target + ' 可达')
                        $lblFound.ForeColor = [System.Drawing.Color]::DarkGreen
                    } else {
                        $msg += ('  |  控制器 ' + $target + ' 暂不可达')
                    }
                } catch {
                    $msg += ('  |  连通性检测失败')
                }
            }
            Set-Status $msg
        }
    } catch {
        [System.Windows.Forms.MessageBox]::Show(
            ('应用失败：' + [Environment]::NewLine + $_.Exception.Message + [Environment]::NewLine +
             [Environment]::NewLine + '若网卡 IP 异常，可切回 DHCP 或重新应用静态地址。'),
            '错误',
            [System.Windows.Forms.MessageBoxButtons]::OK, [System.Windows.Forms.MessageBoxIcon]::Error) | Out-Null
        Set-Status ('应用失败：' + $_.Exception.Message)
        try { Update-AdapterInfo -Item $sel -Force } catch { }
    } finally {
        $btnApply.Enabled = $true
        $btnDiscover.Enabled = $true
        $form.UseWaitCursor = $false
    }
})

$form.ResumeLayout($false)
$form.Add_Shown({ Reload-Adapters })
[void]$form.ShowDialog()
