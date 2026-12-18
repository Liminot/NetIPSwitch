param([switch]$IncludeLive)

$ErrorActionPreference = 'Stop'
$root = Split-Path -Parent $PSScriptRoot
$script:Passed = 0
$script:Failed = 0

function Assert-True {
    param([bool]$Condition, [string]$Message)
    if (-not $Condition) { throw $Message }
}

function Assert-Equal {
    param($Expected, $Actual, [string]$Message)
    if ([string]$Expected -ne [string]$Actual) {
        throw ('{0}；期望={1}，实际={2}' -f $Message, $Expected, $Actual)
    }
}

function Invoke-Test {
    param([string]$Name, [scriptblock]$Body)
    try {
        & $Body
        $script:Passed++
        Write-Host ('PASS  ' + $Name) -ForegroundColor Green
    } catch {
        $script:Failed++
        Write-Host ('FAIL  ' + $Name + '：' + $_.Exception.Message + '；' + $_.InvocationInfo.PositionMessage) -ForegroundColor Red
    }
}

function New-FakePing {
    param([object[]]$Results)
    $queue = New-Object System.Collections.Queue
    foreach ($item in @($Results)) { $queue.Enqueue($item) }
    $state = [pscustomobject]@{ Results = $queue; Calls = 0 }
    $fake = [pscustomobject]@{ State = $state }
    $fake | Add-Member -MemberType ScriptMethod -Name Send -Value {
        param($Address, $Timeout)
        $this.State.Calls++
        if ($this.State.Results.Count -eq 0) { throw (New-Object System.InvalidOperationException 'No fake reply queued') }
        $next = $this.State.Results.Dequeue()
        if ($next -is [System.Exception]) { throw $next }
        return $next
    }
    $fake | Add-Member -MemberType ScriptMethod -Name Dispose -Value { }
    return $fake
}

$modulePaths = @(
    'NetIPSwitch.Common.psm1',
    'NetIPSwitch.Network.psm1',
    'NetIPSwitch.Discovery.psm1',
    'NetIPSwitch.Ads.psm1'
)
foreach ($name in $modulePaths) {
    $path = Join-Path $root ('src\modules\' + $name)
    if (-not (Test-Path -LiteralPath $path)) { throw "缺少模块：$path" }
    Import-Module $path -Force -DisableNameChecking
}

Invoke-Test 'IPv4 校验' {
    Assert-True (Test-ValidIP '192.168.1.1') '合法 IPv4 被拒绝'
    Assert-True (-not (Test-ValidIP '999.1.1.1')) '非法 IPv4 被接受'
    Assert-True (-not (Test-ValidIP '::1')) 'IPv6 被当作 IPv4'
}

Invoke-Test '掩码与前缀转换' {
    Assert-Equal '255.255.255.0' (Convert-PrefixToMask 24) '/24 转换错误'
    Assert-Equal '255.255.0.0' (Convert-PrefixToMask 16) '/16 转换错误'
    Assert-Equal 24 (Convert-MaskToPrefix '255.255.255.0') '/24 反解错误'
    Assert-Equal -1 (Convert-MaskToPrefix '255.0.255.0') '非连续掩码应失败'
    Assert-True (Test-ValidMask '255.255.0.0') '连续掩码被拒绝'
    Assert-True (-not (Test-ValidMask '255.0.255.0')) '非连续掩码被接受'
    Assert-True (-not (Test-ValidMask '0.0.0.0')) '空掩码被接受'
}

Invoke-Test 'MAC 规范化与 Beckhoff OUI' {
    Assert-Equal '000105000001' (Normalize-Mac '00-01-05-00-00-01') 'MAC 规范化错误'
    Assert-True (Test-BeckhoffMac '00:01:05:00:00:01' @('000105')) 'Beckhoff OUI 未命中'
    Assert-True (-not (Test-BeckhoffMac '02-11-22-33-44-55' @('000105'))) '其他 OUI 被误命中'
}

Invoke-Test '本机地址推算' {
    $a = Get-MatchedLocalIP -ControllerIP '169.254.65.141' -LastOctet 87
    Assert-Equal '169.254.65.87' $a.IP '链路本地地址推算错误'
    Assert-Equal '255.255.0.0' $a.Mask '链路本地掩码错误'
    $b = Get-MatchedLocalIP -ControllerIP '192.168.1.10' -LastOctet 87
    Assert-Equal '192.168.1.87' $b.IP '普通网段地址推算错误'
    $c = Get-MatchedLocalIP -ControllerIP '192.168.1.87' -LastOctet 87
    Assert-Equal '192.168.1.88' $c.IP '未避开控制器地址'
    $d = Get-MatchedLocalIP -ControllerIP '192.168.1.10' -LastOctet 255
    Assert-Equal '192.168.1.87' $d.IP '非法末位未回退'
}

Invoke-Test 'tshark ARP 字段解析' {
    $probe = ConvertFrom-TsharkArpLine -Line '00:01:05:00:00:01,0.0.0.0,169.254.65.141,1' -Ouis @('000105')
    Assert-Equal '169.254.65.141' $probe.IP 'ARP Probe 应取目标地址'
    $reply = ConvertFrom-TsharkArpLine -Line '00:01:05:00:00:01,192.168.1.10,192.168.1.87,2' -Ouis @('000105')
    Assert-Equal '192.168.1.10' $reply.IP 'ARP 应答应取源地址'
    $other = ConvertFrom-TsharkArpLine -Line '02:11:22:33:44:55,192.168.1.20,192.168.1.87,2' -Ouis @('000105')
    Assert-True ($null -eq $other) '其他厂商 ARP 被误命中'
    $nbns = ConvertFrom-TsharkArpLine -Line '00:01:05:00:00:01,,,,169.254.253.191' -Ouis @('000105')
    Assert-Equal '169.254.253.191' $nbns.IP 'TC2 NBNS 源地址未识别'
    Assert-Equal 'NBNS' $nbns.Protocol 'NBNS 协议类型未标记'
    $otherNbns = ConvertFrom-TsharkArpLine -Line '02:11:22:33:44:55,,,,169.254.253.192' -Ouis @('000105')
    Assert-True ($null -eq $otherNbns) '其他厂商 NBNS 被误命中'
}

Invoke-Test 'tshark 正常 stderr 不中断 ARP 解析' {
    $temp = Join-Path $env:TEMP ('NetIPSwitch-Test-' + [guid]::NewGuid().ToString('N'))
    New-Item -ItemType Directory -Path $temp -Force | Out-Null
    $fake = Join-Path $temp 'tshark.cmd'
    try {
        Set-Content -LiteralPath $fake -Encoding ASCII -Value @(
            '@echo off',
            'echo %* > "%~dp0args.txt"',
            'echo Capturing on test 1>&2',
            'echo 00:01:05:00:00:01,192.168.1.10,192.168.1.87,2',
            'exit /b 0'
        )
        $hit = Invoke-ArpSniff -Tshark $fake -Device 'test' -Seconds 1 -Ouis @('000105')
        Assert-Equal '192.168.1.10' $hit.IP '正常 stderr 导致嗅探被误判为失败'
        $captureArgs = Get-Content -LiteralPath (Join-Path $temp 'args.txt') -Raw
        Assert-True ($captureArgs.Contains('-f') -and $captureArgs.Contains('arp or udp port 137')) 'NBNS 未使用 UDP 137 BPF 捕获过滤器'
    } finally {
        if (Test-Path -LiteralPath $temp) { Remove-Item -LiteralPath $temp -Recurse -Force }
    }
}

Invoke-Test '控制器按 MAC 去重' {
    $map = [ordered]@{}
    Add-BeckhoffHit -FoundMap $map -Res @{ IP = '192.168.1.10'; Mac = '00-01-05-00-00-01' } -How 'ARP 缓存'
    Add-BeckhoffHit -FoundMap $map -Res @{ IP = '192.168.1.11'; Mac = '00:01:05:00:00:01' } -How '网段扫描'
    Assert-Equal 1 $map.Count '相同 MAC 未去重'
    Assert-Equal '192.168.1.10' (@($map.Values)[0].IP) '去重时覆盖了第一次结果'
}

Invoke-Test '首选网卡推断' {
    $cards = @(
        [pscustomobject]@{ Index = 1; Name = 'Wi-Fi'; Mac = 'AA0000000001'; Desc = 'Wireless'; Status = 'Up' },
        [pscustomobject]@{ Index = 2; Name = 'PLC'; Mac = 'AA0000000002'; Desc = 'Realtek USB GbE'; Status = 'Disconnected' },
        [pscustomobject]@{ Index = 3; Name = 'Ethernet'; Mac = 'AA0000000003'; Desc = 'Intel Ethernet'; Status = 'Up' }
    )
    $pick = Select-PreferredAdapter -Adapters $cards -Config @{ lastMac = 'AA0000000002'; preferDescription = '' }
    Assert-Equal 3 $pick.Item.Index '记住的离线网卡不应覆盖在线有线网卡'
    $pick2 = Select-PreferredAdapter -Adapters $cards -Config @{ lastMac = 'AA0000000003'; preferDescription = '' }
    Assert-Equal 3 $pick2.Item.Index '记住的在线网卡未优先'
    $pick3 = Select-PreferredAdapter -Adapters $cards -Config @{ lastMac = 'AA0000000001'; preferDescription = '' }
    Assert-Equal 3 $pick3.Item.Index '记住的 WLAN 不应覆盖新接入的有线网卡'
}

Invoke-Test 'Ping 本地地址等待与成功短路' {
    $success = [pscustomobject]@{ Status = [System.Net.NetworkInformation.IPStatus]::Success }
    $timeout = [pscustomobject]@{ Status = [System.Net.NetworkInformation.IPStatus]::TimedOut }
    $fake = New-FakePing -Results @($success, $timeout, $timeout, $timeout, $timeout)
    $local = [pscustomobject]@{
        Calls = 0
        First = @([pscustomobject]@{ IPAddress = '192.168.1.87'; PrefixLength = 24; Status = 'Up'; InterfaceAlias = 'Ethernet' })
        Second = @([pscustomobject]@{ IPAddress = '169.254.253.87'; PrefixLength = 16; Status = 'Up'; InterfaceAlias = 'Ethernet' })
    }
    $provider = {
        $local.Calls++
        if ($local.Calls -eq 1) { return $local.First }
        return $local.Second
    }.GetNewClosure()
    $result = Test-ControllerConnection -IPAddress '169.254.253.41' -LocalIP '169.254.253.87' -PingFactory { $fake } -LocalAddressProvider $provider -AddressWaitMs 300 -RetryDelayMs 0
    Assert-True $result.Success '同网段本机地址就绪后未返回成功'
    Assert-Equal 'ok' $result.Reason '成功 Reason 不是 ok'
    Assert-Equal 1 $result.Attempts '成功未短路'
    Assert-Equal 1 $fake.State.Calls '成功未短路 Ping.Send'
    Assert-True ($local.Calls -ge 2) ('未等待 LocalIP 就绪：providerCalls=' + $local.Calls)

    $noLocalState = [pscustomobject]@{
        Calls = 0
        Addresses = @([pscustomobject]@{ IPAddress = '169.254.253.88'; PrefixLength = 16; Status = 'Up'; InterfaceAlias = 'Ethernet' })
    }
    $noLocalProvider = { $noLocalState.Calls++; return $noLocalState.Addresses }.GetNewClosure()
    $fakeNoLocal = New-FakePing -Results @($success)
    $noLocalResult = Test-ControllerConnection -IPAddress '169.254.253.41' -PingFactory { $fakeNoLocal } -LocalAddressProvider $noLocalProvider -AddressWaitMs 100 -RetryDelayMs 0
    Assert-True $noLocalResult.Success '未传 LocalIP 时兼容路径失败'
    Assert-True ($noLocalState.Calls -ge 1) '未传 LocalIP 时未检查任一同网段地址'
}

Invoke-Test 'Ping 失败分类 timeout/unreachable/no_reply/send_failed' {
    $timeout = [pscustomobject]@{ Status = [System.Net.NetworkInformation.IPStatus]::TimedOut }
    $unreachable = [pscustomobject]@{ Status = [System.Net.NetworkInformation.IPStatus]::DestinationHostUnreachable }
    $local = @([pscustomobject]@{ IPAddress = '169.254.253.87'; PrefixLength = 16; Status = 'Up'; InterfaceAlias = 'Ethernet' })
    $provider = { return $local }.GetNewClosure()

    $fakeTimeout = New-FakePing -Results @($timeout, $timeout, $timeout, $timeout, $timeout)
    $r1 = Test-ControllerConnection -IPAddress '169.254.253.41' -LocalIP '169.254.253.87' -PingFactory { $fakeTimeout } -LocalAddressProvider $provider -AddressWaitMs 0 -RetryDelayMs 0
    Assert-Equal 'timeout' $r1.Reason 'TimedOut 未分类为 timeout'
    Assert-Equal 5 $r1.Attempts 'TimedOut 尝试次数错误'

    $fakeUnreachable = New-FakePing -Results @($unreachable, $unreachable, $unreachable, $unreachable, $unreachable)
    $r2 = Test-ControllerConnection -IPAddress '169.254.253.41' -LocalIP '169.254.253.87' -PingFactory { $fakeUnreachable } -LocalAddressProvider $provider -AddressWaitMs 0 -RetryDelayMs 0
    Assert-Equal 'unreachable' $r2.Reason 'DestinationHostUnreachable 未分类为 unreachable'

    $fakeNoReply = New-FakePing -Results @($null, $null, $null, $null, $null)
    $r3 = Test-ControllerConnection -IPAddress '169.254.253.41' -LocalIP '169.254.253.87' -PingFactory { $fakeNoReply } -LocalAddressProvider $provider -AddressWaitMs 0 -RetryDelayMs 0
    Assert-Equal 'no_reply' $r3.Reason '空 PingReply 未分类为 no_reply'

    $sendError = New-Object System.Net.NetworkInformation.PingException -ArgumentList 'send boom'
    $fakeThrow = New-FakePing -Results @($sendError, $sendError, $sendError, $sendError, $sendError)
    $r4 = Test-ControllerConnection -IPAddress '169.254.253.41' -LocalIP '169.254.253.87' -PingFactory { $fakeThrow } -LocalAddressProvider $provider -AddressWaitMs 0 -RetryDelayMs 0
    Assert-Equal 'send_failed' $r4.Reason 'Send 异常未分类为 send_failed'
    Assert-Equal 5 $r4.Attempts 'Send 异常尝试次数错误'
    Assert-True ($r4.Status -like '*send boom*') 'Send 原始异常未保留到 Status'
}

Invoke-Test 'Ping 早期发送异常不覆盖后续 TimedOut' {
    $sendError = New-Object System.Net.NetworkInformation.PingException -ArgumentList 'send boom'
    $timeout = [pscustomobject]@{ Status = [System.Net.NetworkInformation.IPStatus]::TimedOut }
    $fake = New-FakePing -Results @($sendError, $timeout, $timeout, $timeout, $timeout)
    $local = @([pscustomobject]@{ IPAddress = '169.254.253.87'; PrefixLength = 16; Status = 'Up'; InterfaceAlias = 'Ethernet' })
    $provider = { return $local }.GetNewClosure()
    $result = Test-ControllerConnection -IPAddress '169.254.253.41' -LocalIP '169.254.253.87' -PingFactory { $fake } -LocalAddressProvider $provider -AddressWaitMs 0 -RetryDelayMs 0
    Assert-Equal 'timeout' $result.Reason '早期异常污染了后续 TimedOut'
    Assert-Equal 'TimedOut' $result.Status '最终 Status 不是真实 reply 状态'
    Assert-Equal 5 $result.Attempts '混合失败尝试次数错误'
}

Invoke-Test 'Ping 子网与非法前缀判定' {
    $networkModule = Get-Module NetIPSwitch.Network
    $same = & $networkModule { param($A, $B, $P) Test-IPv4InSubnet -Address $A -NetworkAddress $B -PrefixLength $P } '169.254.253.41' '169.254.253.87' 16
    Assert-True $same '同 /16 子网未命中'
    $different = & $networkModule { param($A, $B, $P) Test-IPv4InSubnet -Address $A -NetworkAddress $B -PrefixLength $P } '169.254.253.41' '169.254.13.87' 24
    Assert-True (-not $different) '不同 /24 子网被误判为同网段'
    $invalid = & $networkModule { param($A, $B, $P) Test-IPv4InSubnet -Address $A -NetworkAddress $B -PrefixLength $P } '169.254.253.41' '169.254.253.87' 33
    Assert-True (-not $invalid) '非法前缀 33 未返回 false'
}

Invoke-Test 'Ping Reason 文案与中英文键' {
    Initialize-NetIPSwitchLocalization -AppDir $root -Language 'zh-CN'
    Assert-Equal '请求超时' (Get-PingReasonText -Reason 'timeout') '中文 timeout 文案错误'
    Assert-Equal '目标不可达' (Get-PingReasonText -Reason 'unreachable') '中文 unreachable 文案错误'
    Assert-Equal '发送失败' (Get-PingReasonText -Reason 'send_failed') '中文 send_failed 文案错误'
    Assert-Equal '无响应' (Get-PingReasonText -Reason 'no_reply') '中文 no_reply 文案错误'
    Assert-Equal (Get-PingReasonText -Reason 'no_reply') (Get-PingReasonText -Reason 'bogus') '未知 Reason 未回退 no_reply'
    Assert-True (-not (Get-PingReasonText -Reason 'send_failed').Contains('参数')) 'UI 文案仍含 PowerShell 参数包装异常'
    $zh = Get-Content -LiteralPath (Join-Path $root 'assets\lang\zh-CN.json') -Raw -Encoding UTF8 | ConvertFrom-Json
    $en = Get-Content -LiteralPath (Join-Path $root 'assets\lang\en-US.json') -Raw -Encoding UTF8 | ConvertFrom-Json
    foreach ($key in @('ping.reason.timeout', 'ping.reason.unreachable', 'ping.reason.send_failed', 'ping.reason.no_reply')) {
        Assert-True ($zh.PSObject.Properties.Name -contains $key) ('中文缺少 ' + $key)
        Assert-True ($en.PSObject.Properties.Name -contains $key) ('英文缺少 ' + $key)
    }
    Initialize-NetIPSwitchLocalization -AppDir $root -Language 'en-US'
    Assert-Equal 'Request timed out' (Get-PingReasonText -Reason 'timeout') '英文 timeout 文案错误'
    Assert-Equal 'Destination unreachable' (Get-PingReasonText -Reason 'unreachable') '英文 unreachable 文案错误'
    Assert-Equal 'Send failed' (Get-PingReasonText -Reason 'send_failed') '英文 send_failed 文案错误'
    Assert-Equal 'No reply' (Get-PingReasonText -Reason 'no_reply') '英文 no_reply 文案错误'
    Initialize-NetIPSwitchLocalization -AppDir $root -Language 'zh-CN'
}

Invoke-Test 'MainForm Ping 使用 Reason 与 WARN 日志' {
    $mainForm = Get-Content -LiteralPath (Join-Path $root 'src\ui\MainForm.ps1') -Raw -Encoding UTF8
    Assert-True ($mainForm.Contains('-LocalIP $IP')) 'MainForm 未传 LocalIP'
    Assert-True ($mainForm.Contains('Get-PingReasonText -Reason $ping.Reason')) 'MainForm 未使用 Reason 翻译'
    Assert-True ($mainForm.Contains("Level 'WARN'")) 'Ping 失败未写 WARN 日志'
    Assert-True (-not $mainForm.Contains('@($ping.Status)')) '状态栏仍直接使用原始 Status'
}

Invoke-Test '干净默认配置' {
    $temp = Join-Path $env:TEMP ('NetIPSwitch-Test-' + [guid]::NewGuid().ToString('N'))
    $app = Join-Path $temp 'app'
    $state = Join-Path $temp 'state'
    New-Item -ItemType Directory -Path (Join-Path $app 'assets') -Force | Out-Null
    Copy-Item -LiteralPath (Join-Path $root 'assets\config.default.json') -Destination (Join-Path $app 'assets\config.default.json')
    Copy-Item -LiteralPath (Join-Path $root 'assets\presets.default.json') -Destination (Join-Path $app 'assets\presets.default.json')
    try {
        $s = Initialize-NetIPSwitchState -AppDir $app -StateRoot $state
        $cfg = Get-NetIPSwitchConfig -State $s
        Assert-Equal '' $cfg.lastMac '默认配置带入网卡历史'
        Assert-Equal '' $cfg.lastControllerIp '默认配置带入控制器历史'
        Assert-Equal '' $cfg.tsharkPath '默认配置带入本机路径'
        Assert-Equal 30 $cfg.sniffSeconds '第四阶段默认嗅探时间不是 30 秒'
        $cfg.lastControllerIp = '192.168.1.10'
        Save-NetIPSwitchConfig -State $s -Config $cfg
        $cfg.language = 'en-US'
        Save-NetIPSwitchConfig -State $s -Config $cfg
        $reload = Get-NetIPSwitchConfig -State $s
        Assert-Equal '192.168.1.10' $reload.lastControllerIp '配置保存后未持久化'
        Assert-Equal 'en-US' $reload.language '语言偏好未持久化'
        Assert-True ((Get-Content -LiteralPath $s.ConfigFile -Raw) -notmatch [guid]::NewGuid().ToString('N')) '配置内容异常'
    } finally {
        if (Test-Path -LiteralPath $temp) { Remove-Item -LiteralPath $temp -Recurse -Force }
    }
}

Invoke-Test '旧安装配置迁移且不覆盖新配置' {
    $temp = Join-Path $env:TEMP ('NetIPSwitch-Test-' + [guid]::NewGuid().ToString('N'))
    $app = Join-Path $temp 'app'
    $state = Join-Path $temp 'state'
    New-Item -ItemType Directory -Path $app -Force | Out-Null
    Set-Content -LiteralPath (Join-Path $app 'config.json') -Value '{ "myLastOctet": 99, "sniffSeconds": 10 }' -Encoding UTF8
    Set-Content -LiteralPath (Join-Path $app 'presets.json') -Value '[{ "name": "test", "prefix": "10.", "mask": "255.0.0.0", "gateway": "" }]' -Encoding UTF8
    try {
        $s = Initialize-NetIPSwitchState -AppDir $app -StateRoot $state
        Assert-True (Test-Path -LiteralPath $s.ConfigFile) '旧配置未迁移'
        $cfg = Get-NetIPSwitchConfig -State $s
        Assert-Equal 99 $cfg.myLastOctet '迁移配置值错误'
        Assert-Equal 30 $cfg.sniffSeconds '旧嗅探时间未升级到 30 秒'
        Set-Content -LiteralPath $s.ConfigFile -Value '{ "myLastOctet": 100, "sniffSeconds": 10 }' -Encoding UTF8
        Initialize-NetIPSwitchState -AppDir $app -StateRoot $state | Out-Null
        Assert-Equal 100 (Get-NetIPSwitchConfig -State $s).myLastOctet '重复初始化覆盖了新配置'
    } finally {
        if (Test-Path -LiteralPath $temp) { Remove-Item -LiteralPath $temp -Recurse -Force }
    }
}

Invoke-Test '损坏 JSON 回退默认值' {
    $temp = Join-Path $env:TEMP ('NetIPSwitch-Test-' + [guid]::NewGuid().ToString('N'))
    $app = Join-Path $temp 'app'
    $state = Join-Path $temp 'state'
    New-Item -ItemType Directory -Path $app -Force | Out-Null
    New-Item -ItemType Directory -Path $state -Force | Out-Null
    Set-Content -LiteralPath (Join-Path $state 'config.json') -Value '{bad json' -Encoding UTF8
    try {
        $s = Initialize-NetIPSwitchState -AppDir $app -StateRoot $state
        $cfg = Get-NetIPSwitchConfig -State $s
        Assert-Equal 87 $cfg.myLastOctet '损坏配置未回退默认值'
    } finally {
        if (Test-Path -LiteralPath $temp) { Remove-Item -LiteralPath $temp -Recurse -Force }
    }
}

Invoke-Test 'Tshark 注册表路径检测与 Configured 优先' {
    $temp = Join-Path $env:TEMP ('NetIPSwitch-Test-中文 路径-' + [guid]::NewGuid().ToString('N'))
    New-Item -ItemType Directory -Path $temp -Force | Out-Null
    $tshark = Join-Path $temp 'tshark.exe'
    Set-Content -LiteralPath $tshark -Value 'fake' -Encoding ASCII
    $configured = Join-Path $temp 'configured-tshark.exe'
    Set-Content -LiteralPath $configured -Value 'fake' -Encoding ASCII
    $other = Join-Path $temp 'other32'
    New-Item -ItemType Directory -Path $other -Force | Out-Null
    $otherTshark = Join-Path $other 'tshark.exe'
    Set-Content -LiteralPath $otherTshark -Value 'fake' -Encoding ASCII
    $key32 = 'HKLM:\SOFTWARE\WOW6432Node\Microsoft\Windows\CurrentVersion\Uninstall\Wireshark'
    $key64 = 'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Uninstall\Wireshark'
    $discoveryModule = Get-Module NetIPSwitch.Discovery
    try {
        & $discoveryModule {
            $script:TestWiresharkRegistry = @{}
            function script:Get-ItemPropertyValue {
                [CmdletBinding()]
                param([string]$LiteralPath, [string]$Name)
                if ($script:TestWiresharkRegistry.ContainsKey($LiteralPath)) { return $script:TestWiresharkRegistry[$LiteralPath] }
                throw (New-Object System.Management.Automation.ItemNotFoundException ('missing ' + $LiteralPath))
            }
        }
        & $discoveryModule { param($map) $script:TestWiresharkRegistry = $map } @{ $key32 = $temp }
        Assert-Equal $tshark (Find-TsharkPath -Configured '') '未从 HKLM32 InstallLocation 找到中文+空格路径的 tshark'
        & $discoveryModule { param($map) $script:TestWiresharkRegistry = $map } @{ $key64 = $temp }
        Assert-Equal $tshark (Find-TsharkPath -Configured '') '未从 HKLM64 InstallLocation 找到 tshark'
        & $discoveryModule { param($map) $script:TestWiresharkRegistry = $map } @{ $key32 = $other; $key64 = $temp }
        Assert-Equal $otherTshark (Find-TsharkPath -Configured '') 'HKLM32 未优先于 HKLM64'
        & $discoveryModule { param($map) $script:TestWiresharkRegistry = $map } @{ $key32 = $temp }
        Assert-Equal $configured (Find-TsharkPath -Configured $configured) 'Configured 未优先于注册表'
        $status = Get-NetIPSwitchDependencyStatus -Configured ''
        Assert-Equal $tshark $status.TsharkPath 'DependencyStatus 未使用注册表路径'
    } finally {
        & $discoveryModule {
            Remove-Item function:Get-ItemPropertyValue -ErrorAction SilentlyContinue
            Remove-Variable TestWiresharkRegistry -Scope Script -ErrorAction SilentlyContinue
        }
        if (Test-Path -LiteralPath $temp) { Remove-Item -LiteralPath $temp -Recurse -Force }
    }
    $defaults = Get-Content -LiteralPath (Join-Path $root 'assets\config.default.json') -Raw -Encoding UTF8 | ConvertFrom-Json
    Assert-Equal '' ([string]$defaults.tsharkPath) '默认配置 tsharkPath 应为空'
    foreach ($file in @('installer.iss', 'src\modules\NetIPSwitch.Discovery.psm1', 'assets\config.default.json')) {
        $text = Get-Content -LiteralPath (Join-Path $root $file) -Raw -Encoding UTF8
        Assert-True ($text -notmatch '(?i)(?<![A-Za-z])[A-Z]:\\[^''"\r\n]*Wireshark') ('发现硬编码真实路径：' + $file)
    }
}

Invoke-Test '安装器 Wireshark 注册表与降级确认契约' {
    $text = Get-Content -LiteralPath (Join-Path $root 'installer.iss') -Raw -Encoding UTF8
    $findStart = $text.IndexOf('function FindTsharkPath')
    $npcapStart = $text.IndexOf('function NpcapInstalled')
    Assert-True ($findStart -ge 0 -and $npcapStart -gt $findStart) '未找到 FindTsharkPath/NpcapInstalled'
    $findBody = $text.Substring($findStart, $npcapStart - $findStart)
    $i32 = $findBody.IndexOf('HKLM32')
    $i64 = $findBody.IndexOf('HKLM64')
    Assert-True ($i32 -ge 0 -and $i64 -gt $i32) 'FindTsharkPath 未先 HKLM32 后 HKLM64'
    Assert-True ($findBody -match 'InstallLocation') 'FindTsharkPath 未读取 InstallLocation'
    Assert-True ($findBody -match "AddBackslash\(.*\)\s*\+\s*'tshark\.exe'") 'FindTsharkPath 未使用 AddBackslash + tshark.exe'
    Assert-True ($findBody.Contains('{pf}\Wireshark\tshark.exe')) '丢失默认目录回退'
    Assert-True ($findBody.Contains('{localappdata}\Programs\Wireshark\tshark.exe')) '丢失 LocalAppData 回退'
    $registeredStart = $text.IndexOf('function WiresharkRegistered')
    $missingStart = $text.IndexOf('function MissingDependencyMessage')
    $prepareStart = $text.IndexOf('function PrepareToInstall')
    Assert-True ($registeredStart -ge 0 -and $missingStart -gt $registeredStart -and $prepareStart -gt $missingStart) '缺少 WiresharkRegistered/MissingDependencyMessage 或位置错误'
    $registeredBody = $text.Substring($registeredStart, $missingStart - $registeredStart)
    Assert-True ($registeredBody.Contains('RegKeyExists(HKLM32')) 'WiresharkRegistered 未查 HKLM32'
    Assert-True ($registeredBody.Contains('RegKeyExists(HKLM64')) 'WiresharkRegistered 未查 HKLM64'
    $prepareEnd = $text.IndexOf('procedure CurPageChanged')
    Assert-True ($prepareEnd -gt $prepareStart) '未找到 PrepareToInstall 结束'
    $prepareBody = $text.Substring($prepareStart, $prepareEnd - $prepareStart)
    $iReady = $prepareBody.IndexOf('if WiresharkReady() then Exit;')
    $iRegistered = $prepareBody.IndexOf('if WiresharkRegistered() then')
    $iMsg = $prepareBody.IndexOf('MsgBox(')
    $iExtract = $prepareBody.IndexOf('ExtractTemporaryFile(')
    $iExec = $prepareBody.IndexOf('Exec(')
    Assert-True ($iReady -ge 0 -and $iRegistered -gt $iReady -and $iMsg -gt $iRegistered -and $iExtract -gt $iMsg -and $iExec -gt $iExtract) '降级确认未位于 ExtractTemporaryFile/Exec 之前'
    Assert-True ($prepareBody.Contains('MB_YESNO') -and $prepareBody.Contains('IDYES')) '降级确认未使用 Yes/No'
    Assert-True ($prepareBody.Contains('MissingDependencyMessage(ResultCode)')) 'Exec 后未按缺失组件生成错误'
    $missingBody = $text.Substring($missingStart, $prepareStart - $missingStart)
    Assert-True ($missingBody.Contains('未检测到 tshark')) '缺少缺 tshark 文案'
    Assert-True ($missingBody.Contains('未检测到 Npcap')) '缺少缺 Npcap 文案'
    Assert-True ($missingBody.Contains('两者均未就绪')) '缺少两者缺失文案'
    Assert-True ($missingBody.Contains('Install Npcap')) '缺少 Npcap 安装提示'
    Assert-True ($missingBody.Contains('退出码')) '缺失组件错误未包含退出码'
    $tsharkBranch = [regex]::Match($missingBody, 'else if not HasTshark then(?s).*?else', 'IgnoreCase').Value
    Assert-True ($tsharkBranch -and ($tsharkBranch -notmatch 'Install Npcap')) 'Npcap 已存在时仍要求勾选 Install Npcap'
}

$adsTestTemp = Join-Path $env:TEMP ('NetIPSwitch-AdsTest-' + [guid]::NewGuid().ToString('N'))
$adsModuleDir = Join-Path $adsTestTemp 'TcXaeMgmt'
New-Item -ItemType Directory -Path $adsModuleDir -Force | Out-Null
$adsModuleContent = @'
function Get-AdsRoute {
    [CmdletBinding()]
    param([switch]$All, [string]$Address, [switch]$Force, [string]$Name)
    $state = $global:FakeAds
    if (-not $state) { return $null }
    if ($All -and $Address) {
        $state.DiscoveryCalls++
        if ($state.DiscoveryResults.Count -gt 0) {
            $next = $state.DiscoveryResults.Dequeue()
            if ($next -is [System.Exception]) { throw $next }
            return $next
        }
        return $null
    }
    if (-not $All -and $state.QueryError) {
        if ($state.QueryErrorMode -eq 'nonterminating') {
            Write-Error $state.QueryError
            return
        }
        throw $state.QueryError
    }
    if ($Name) {
        return @($state.LocalRoutes | Where-Object { [string]$_.Name -eq $Name })
    }
    return @($state.LocalRoutes)
}
function Add-AdsRoute {
    [CmdletBinding(SupportsShouldProcess = $true)]
    param(
        [string]$Name,
        [string]$NetId,
        [string]$IPOrHostName,
        [System.Management.Automation.PSCredential]$Credential,
        [switch]$SelfSigned,
        [switch]$Quiet,
        [switch]$PassThru,
        [object]$RemotePersistance,
        [int]$Timeout
    )
    $state = $global:FakeAds
    $state.AddCalls++
    $state.LastAddParams = @{
        Name = $Name
        NetId = [string]$NetId
        IPOrHostName = $IPOrHostName
        SelfSigned = $SelfSigned.IsPresent
        Quiet = $Quiet.IsPresent
        RemotePersistanceProvided = $PSBoundParameters.ContainsKey('RemotePersistance')
        TimeoutProvided = $PSBoundParameters.ContainsKey('Timeout')
    }
    if ($state.AddError) { throw $state.AddError }
    $state.LocalRoutes = @($state.RegisteredRoute)
    return $state.RegisteredRoute
}
function Test-AdsRoute {
    [CmdletBinding()]
    param([Parameter(ValueFromPipeline = $true)]$InputObject, [switch]$Quiet)
    process {
        $state = $global:FakeAds
        $state.VerifyCalls++
        if (-not $Quiet) {
            $state.NonQuietCalls++
            return [pscustomobject]@{ CommandResult = 'Failed'; Method = 'AdsGetState'; Exception = $null }
        }
        $state.QuietCalls++
        $next = $(if ($state.VerifyResults.Count -gt 0) { $state.VerifyResults.Dequeue() } else { $true })
        if ($next -is [System.Exception]) { throw $next }
        return [bool]$next
    }
}
Export-ModuleMember -Function Add-AdsRoute,Get-AdsRoute,Test-AdsRoute
'@
Set-Content -LiteralPath (Join-Path $adsModuleDir 'TcXaeMgmt.psm1') -Value $adsModuleContent -Encoding UTF8
Set-Content -LiteralPath (Join-Path $adsModuleDir 'TcXaeMgmt.psd1') -Value "@{ ModuleVersion = '99.0.0'; RootModule = 'TcXaeMgmt.psm1' }" -Encoding ASCII
$adsModulePath = Join-Path $adsModuleDir 'TcXaeMgmt.psd1'
$adsCredential = New-Object System.Management.Automation.PSCredential -ArgumentList @('Administrator', (ConvertTo-SecureString 'secret' -AsPlainText -Force))
$script:FakeAdsTarget = [pscustomobject]@{ Name = 'CX_TEST'; NetId = '169.254.253.191.1.1'; Address = '169.254.253.191' }

function New-FakeAdsRoute {
    param(
        [string]$Name,
        [string]$NetId,
        [string]$Address,
        [string]$Security = 'TC2Unencrypted',
        [bool]$IsSecure = $false
    )
    return [pscustomobject]@{ Name = $Name; NetId = $NetId; Address = $Address; Security = $Security; IsSecure = $IsSecure }
}

function New-FakeAdsState {
    param(
        [object[]]$Discovery = $null,
        [object[]]$Verify = $null,
        [switch]$Existing,
        [object]$LocalRoute = $null,
        [object]$NameRoute = $null,
        [object[]]$LocalRoutes = $null,
        [object]$AddError = $null,
        [object]$RegisteredRoute = $null,
        [string]$QueryError = '',
        [string]$QueryErrorMode = 'terminating'
    )
    $target = New-FakeAdsRoute -Name $script:FakeAdsTarget.Name -NetId $script:FakeAdsTarget.NetId -Address $script:FakeAdsTarget.Address
    $localList = New-Object System.Collections.ArrayList
    if ($Existing) {
        [void]$localList.Add($target)
    } else {
        if ($LocalRoute) { [void]$localList.Add($LocalRoute) }
        if ($NameRoute) { [void]$localList.Add($NameRoute) }
    }
    if ($LocalRoutes) {
        foreach ($item in @($LocalRoutes)) { [void]$localList.Add($item) }
    }
    $discoveryQueue = New-Object System.Collections.Queue
    if ($null -eq $Discovery) { $discoveryQueue.Enqueue($target) } else { foreach ($item in @($Discovery)) { $discoveryQueue.Enqueue($item) } }
    $verifyQueue = New-Object System.Collections.Queue
    if ($null -eq $Verify) { $verifyQueue.Enqueue($true) } else { foreach ($item in @($Verify)) { $verifyQueue.Enqueue($item) } }
    return [pscustomobject]@{
        Target = $target
        DiscoveryResults = $discoveryQueue
        DiscoveryCalls = 0
        LocalRoutes = @($localList)
        AddCalls = 0
        AddError = $AddError
        RegisteredRoute = $(if ($RegisteredRoute) { $RegisteredRoute } else { $target })
        VerifyResults = $verifyQueue
        VerifyCalls = 0
        QuietCalls = 0
        NonQuietCalls = 0
        QueryError = $QueryError
        QueryErrorMode = $QueryErrorMode
        LastAddParams = $null
    }
}

$adsModule = Get-Module NetIPSwitch.Ads
& $adsModule {
    $script:AdsTestRouterRunning = $true
    function script:Get-Service {
        [CmdletBinding()]
        param([string]$Name)
        [pscustomobject]@{ Name = $Name; Status = $(if ($script:AdsTestRouterRunning) { 'Running' } else { 'Stopped' }) }
    }
    function script:Get-Process {
        [CmdletBinding()]
        param([string[]]$Name)
        if ($script:AdsTestRouterRunning) { [pscustomobject]@{ Name = @($Name)[0] } }
    }
}
function Set-FakeAdsRouterRunning {
    param([bool]$Running)
    & $adsModule { param($Value) $script:AdsTestRouterRunning = $Value } $Running
}

try {
    Initialize-NetIPSwitchLocalization -AppDir $root -Language 'zh-CN'

    Invoke-Test 'ADS 查询失败时禁止 Add（non-terminating）' {
        $state = New-FakeAdsState -QueryError 'local query failed' -QueryErrorMode 'nonterminating'
        $global:FakeAds = $state
        $threw = $false
        try {
            Add-NetIPSwitchStaticAdsRoute -ControllerIP $state.Target.Address -Credential $adsCredential -ModulePath $adsModulePath -BaseDelayMs 0 | Out-Null
        } catch {
            $threw = $true
        }
        Assert-True $threw '本地路由查询 non-terminating 错误未停止流程'
        Assert-Equal 0 $state.AddCalls '查询失败仍调用了 Add'
    }

    Invoke-Test 'ADS 查询失败时禁止 Add（terminating）' {
        $state = New-FakeAdsState -QueryError 'local query failed' -QueryErrorMode 'terminating'
        $global:FakeAds = $state
        $threw = $false
        try {
            Add-NetIPSwitchStaticAdsRoute -ControllerIP $state.Target.Address -Credential $adsCredential -ModulePath $adsModulePath -BaseDelayMs 0 | Out-Null
        } catch {
            $threw = $true
        }
        Assert-True $threw '本地路由查询 terminating 错误未停止流程'
        Assert-Equal 0 $state.AddCalls '查询失败仍调用了 Add'
    }

    Invoke-Test 'ADS 多条完全匹配时冲突且不 Add' {
        $state = New-FakeAdsState -Verify @($true)
        $state.LocalRoutes = @($state.Target, (New-FakeAdsRoute -Name $state.Target.Name -NetId $state.Target.NetId -Address $state.Target.Address))
        $global:FakeAds = $state
        $threw = $false
        try {
            Add-NetIPSwitchStaticAdsRoute -ControllerIP $state.Target.Address -Credential $adsCredential -ModulePath $adsModulePath -BaseDelayMs 0 | Out-Null
        } catch {
            $threw = $true
        }
        Assert-True $threw '多条完全匹配未判定冲突'
        Assert-Equal 0 $state.AddCalls '多条完全匹配仍调用了 Add'
    }

    Invoke-Test 'ADS 仅部分匹配时冲突且不 Add' {
        $partial = New-FakeAdsRoute -Name $script:FakeAdsTarget.Name -NetId '10.9.9.9.1.1' -Address $script:FakeAdsTarget.Address
        $state = New-FakeAdsState -LocalRoutes @($partial)
        $global:FakeAds = $state
        $threw = $false
        try {
            Add-NetIPSwitchStaticAdsRoute -ControllerIP $state.Target.Address -Credential $adsCredential -ModulePath $adsModulePath -BaseDelayMs 0 | Out-Null
        } catch {
            $threw = $true
        }
        Assert-True $threw '仅部分匹配未判定冲突'
        Assert-Equal 0 $state.AddCalls '仅部分匹配仍调用了 Add'
    }

    Invoke-Test 'ADS IsSecure 冲突时停止且不 Add' {
        $secure = New-FakeAdsRoute -Name $script:FakeAdsTarget.Name -NetId $script:FakeAdsTarget.NetId -Address $script:FakeAdsTarget.Address -Security 'TLS' -IsSecure $true
        $state = New-FakeAdsState -LocalRoutes @($secure)
        $global:FakeAds = $state
        $threw = $false
        $message = ''
        try {
            Add-NetIPSwitchStaticAdsRoute -ControllerIP $state.Target.Address -Credential $adsCredential -SelfSigned $false -ModulePath $adsModulePath -BaseDelayMs 0 | Out-Null
        } catch {
            $threw = $true
            $message = $_.Exception.Message
        }
        Assert-True $threw 'IsSecure 冲突未失败'
        Assert-True ($message -match '安全|security') ('安全冲突文案不明确：' + $message)
        Assert-Equal 0 $state.AddCalls 'IsSecure 冲突仍调用了 Add'
    }

    Invoke-Test 'ADS 缺少 Router 时只失败不 Add' {
        Set-FakeAdsRouterRunning $false
        try {
            $state = New-FakeAdsState -Verify @($true)
            $global:FakeAds = $state
            $threw = $false
            try {
                Add-NetIPSwitchStaticAdsRoute -ControllerIP $state.Target.Address -Credential $adsCredential -ModulePath $adsModulePath -BaseDelayMs 0 | Out-Null
            } catch {
                $threw = $true
            }
            Assert-True $threw '缺少 Router 未失败'
            Assert-Equal 0 $state.AddCalls '缺少 Router 仍调用了 Add'
        } finally {
            Set-FakeAdsRouterRunning $true
        }
    }

    Invoke-Test 'ADS 资源清理 helper 处理空与真实 Job' {
        $timer = [pscustomobject]@{ StopCalls = 0; DisposeCalls = 0 }
        $timer | Add-Member -MemberType ScriptMethod -Name Stop -Value { $this.StopCalls++ }
        $timer | Add-Member -MemberType ScriptMethod -Name Dispose -Value { $this.DisposeCalls++ }
        $job = Start-Job -ScriptBlock { Start-Sleep -Seconds 5 }
        try {
            Close-NetIPSwitchAdsResources -Timer $timer -Job $job
            Assert-Equal 1 $timer.StopCalls '清理 helper 未停止 Timer'
            Assert-Equal 1 $timer.DisposeCalls '清理 helper 未释放 Timer'
            Assert-True ($null -eq (Get-Job -Id $job.Id -ErrorAction SilentlyContinue)) '清理 helper 未移除 Job'
            Close-NetIPSwitchAdsResources -Timer $null -Job $null
        } finally {
            Get-Job -Id $job.Id -ErrorAction SilentlyContinue | Remove-Job -Force -ErrorAction SilentlyContinue
        }
    }

    Invoke-Test 'ADS 已有相同路由时复用且不添加' {
        $state = New-FakeAdsState -Existing -Verify @($true)
        $global:FakeAds = $state
        $result = Add-NetIPSwitchStaticAdsRoute -ControllerIP $state.Target.Address -Credential $adsCredential -ModulePath $adsModulePath -BaseDelayMs 0
        Assert-Equal 'Verified' $result.State '已有相同路由未返回 Verified'
        Assert-True (-not $result.RouteCreated) '复用时 RouteCreated 应为 false'
        Assert-True $result.RouteReused '已有路由未标记 RouteReused'
        Assert-True $result.RouteVerified '已有路由未通过验证'
        Assert-Equal 0 $state.AddCalls '已有相同路由仍调用了 Add-AdsRoute'
        Assert-Equal 1 $state.VerifyCalls '已有路由验证次数错误'
        Assert-Equal 0 $state.NonQuietCalls '验证未强制使用 -Quiet'
        Assert-Equal 'TC2Unencrypted' $result.Security '未返回实际 Security'
        Assert-True (-not $result.IsSecure) '未返回实际 IsSecure'
        Assert-True (-not $result.SelfSigned) '复用后错误报告 SelfSigned'
    }

    Invoke-Test 'ADS 发现失败但本机已有相同路由时复用验证' {
        $state = New-FakeAdsState -Discovery @() -Existing -Verify @($true)
        $global:FakeAds = $state
        $result = Add-NetIPSwitchStaticAdsRoute -ControllerIP $state.Target.Address -Credential $adsCredential -ModulePath $adsModulePath -MaxAttempts 3 -BaseDelayMs 0
        Assert-Equal 'Verified' $result.State '发现失败但已有路由未复用验证'
        Assert-True (-not $result.RouteCreated) '发现失败复用时 RouteCreated 应为 false'
        Assert-True $result.RouteReused '已有路由未标记复用'
        Assert-Equal 0 $state.AddCalls '发现失败但已有路由仍调用了 Add'
        Assert-Equal 3 $state.DiscoveryCalls '发现重试次数错误'
        Assert-Equal 1 $state.VerifyCalls '已有路由验证次数错误'
    }

    Invoke-Test 'ADS 验证失败三次后返回 VerificationFailed' {
        $state = New-FakeAdsState -Verify @($false, $false, $false)
        $global:FakeAds = $state
        $result = Add-NetIPSwitchStaticAdsRoute -ControllerIP $state.Target.Address -Credential $adsCredential -ModulePath $adsModulePath -MaxAttempts 3 -BaseDelayMs 0
        Assert-Equal 'VerificationFailed' $result.State '验证失败未返回 VerificationFailed'
        Assert-True $result.RouteCreated '验证失败时 RouteCreated 应为 true'
        Assert-True (-not $result.RouteReused) '新建路由验证失败时 RouteReused 应为 false'
        Assert-True (-not $result.RouteVerified) '验证失败时 RouteVerified 应为 false'
        Assert-Equal 1 $state.AddCalls '验证失败重试不应再次 Add'
        Assert-Equal 3 $state.VerifyCalls '验证未按上限重试'
        Assert-Equal 3 $result.Verification.Attempts '验证详情中的尝试次数错误'
        Assert-Equal 0 $state.NonQuietCalls '验证未强制使用 -Quiet'
    }

    Invoke-Test 'ADS 验证先失败后成功只添加一次' {
        $state = New-FakeAdsState -Verify @($false, $true)
        $global:FakeAds = $state
        $result = Add-NetIPSwitchStaticAdsRoute -ControllerIP $state.Target.Address -Credential $adsCredential -ModulePath $adsModulePath -MaxAttempts 3 -BaseDelayMs 0
        Assert-Equal 'Verified' $result.State '验证恢复后未返回 Verified'
        Assert-True $result.RouteVerified '验证恢复后 RouteVerified 应为 true'
        Assert-True $result.RouteCreated '新建路由验证恢复后 RouteCreated 应为 true'
        Assert-True (-not $result.RouteReused) '新建路由验证恢复后 RouteReused 应为 false'
        Assert-Equal 1 $state.AddCalls '验证重试时重复 Add'
        Assert-Equal 2 $state.VerifyCalls '验证恢复后尝试次数错误'
    }

    Invoke-Test 'ADS 发现为空重试上限且不添加' {
        $state = New-FakeAdsState -Discovery @()
        $global:FakeAds = $state
        $threw = $false
        try {
            Add-NetIPSwitchStaticAdsRoute -ControllerIP $state.Target.Address -Credential $adsCredential -ModulePath $adsModulePath -MaxAttempts 3 -BaseDelayMs 0 | Out-Null
        } catch {
            $threw = $true
        }
        Assert-True $threw '发现为空未失败'
        Assert-Equal 0 $state.AddCalls '发现为空时调用了 Add-AdsRoute'
        Assert-Equal 3 $state.DiscoveryCalls '发现未按上限重试'
        Assert-Equal 0 $state.VerifyCalls '发现为空时执行了验证'
    }

    Invoke-Test 'ADS Add 异常只调用一次并立即失败' {
        $state = New-FakeAdsState -AddError (New-Object System.UnauthorizedAccessException 'auth denied')
        $global:FakeAds = $state
        $threw = $false
        $message = ''
        try {
            Add-NetIPSwitchStaticAdsRoute -ControllerIP $state.Target.Address -Credential $adsCredential -ModulePath $adsModulePath -MaxAttempts 3 -BaseDelayMs 0 | Out-Null
        } catch {
            $threw = $true
            $message = $_.Exception.Message
        }
        Assert-True $threw 'Add 异常未失败'
        Assert-True ($message -like '*auth denied*') ('Add 原始异常被覆盖：' + $message)
        Assert-Equal 1 $state.AddCalls 'Add 异常被重复调用'
        Assert-Equal 0 $state.VerifyCalls 'Add 异常后仍执行验证'
    }

    Invoke-Test 'ADS NetId 冲突时停止且不添加' {
        $conflict = New-FakeAdsRoute -Name $script:FakeAdsTarget.Name -NetId '10.9.9.9.1.1' -Address $script:FakeAdsTarget.Address
        $state = New-FakeAdsState -NameRoute $conflict
        $global:FakeAds = $state
        $threw = $false
        $message = ''
        try {
            Add-NetIPSwitchStaticAdsRoute -ControllerIP $state.Target.Address -Credential $adsCredential -ModulePath $adsModulePath -BaseDelayMs 0 | Out-Null
        } catch {
            $threw = $true
            $message = $_.Exception.Message
        }
        Assert-True $threw 'NetId 冲突未失败'
        Assert-True ($message -match '冲突|conflict') ('冲突错误不明确：' + $message)
        Assert-Equal 0 $state.AddCalls 'NetId 冲突仍调用了 Add-AdsRoute'
        Assert-Equal 0 $state.VerifyCalls 'NetId 冲突仍执行验证'
    }

    Invoke-Test 'ADS Address 冲突时停止且不添加' {
        $conflict = New-FakeAdsRoute -Name $script:FakeAdsTarget.Name -NetId $script:FakeAdsTarget.NetId -Address '169.254.253.192'
        $state = New-FakeAdsState -NameRoute $conflict
        $global:FakeAds = $state
        $threw = $false
        try {
            Add-NetIPSwitchStaticAdsRoute -ControllerIP $state.Target.Address -Credential $adsCredential -ModulePath $adsModulePath -BaseDelayMs 0 | Out-Null
        } catch {
            $threw = $true
        }
        Assert-True $threw 'Address 冲突未失败'
        Assert-Equal 0 $state.AddCalls 'Address 冲突仍调用了 Add-AdsRoute'
    }

    Invoke-Test 'ADS Add 后取回路由不一致时冲突失败' {
        $wrong = New-FakeAdsRoute -Name $script:FakeAdsTarget.Name -NetId '10.9.9.9.1.1' -Address $script:FakeAdsTarget.Address
        $state = New-FakeAdsState -RegisteredRoute $wrong
        $global:FakeAds = $state
        $threw = $false
        try {
            Add-NetIPSwitchStaticAdsRoute -ControllerIP $state.Target.Address -Credential $adsCredential -ModulePath $adsModulePath -BaseDelayMs 0 | Out-Null
        } catch {
            $threw = $true
        }
        Assert-True $threw 'Add 后取回错误路由未失败'
        Assert-Equal 1 $state.AddCalls 'Add 后校验失败时 Add 次数错误'
        Assert-Equal 0 $state.VerifyCalls 'Add 后路由不一致仍执行验证'
    }

    Invoke-Test 'ADS 添加参数与 SelfSigned 开关' {
        $state = New-FakeAdsState -Verify @($true)
        $state.RegisteredRoute = New-FakeAdsRoute -Name $script:FakeAdsTarget.Name -NetId $script:FakeAdsTarget.NetId -Address $script:FakeAdsTarget.Address -Security 'TLS' -IsSecure $true
        $global:FakeAds = $state
        $result = Add-NetIPSwitchStaticAdsRoute -ControllerIP $state.Target.Address -Credential $adsCredential -SelfSigned $true -ModulePath $adsModulePath -BaseDelayMs 0
        Assert-Equal 'Verified' $result.State 'TC3 成功结果状态错误'
        Assert-Equal 1 $state.AddCalls 'TC3 添加次数错误'
        Assert-True $result.RouteCreated 'TC3 新建路由 RouteCreated 应为 true'
        Assert-True (-not $result.RouteReused) 'TC3 新建路由 RouteReused 应为 false'
        Assert-True $result.IsSecure '未返回实际 IsSecure=true'
        Assert-True $result.SelfSigned '未返回实际 SelfSigned=true'
        Assert-Equal 'TLS' $result.Security '未返回实际 Security'
        Assert-Equal 0 $state.NonQuietCalls '验证未强制使用 -Quiet'
        $captured = $state.LastAddParams
        Assert-Equal $script:FakeAdsTarget.Name $captured.Name 'Add 名称错误'
        Assert-Equal $script:FakeAdsTarget.NetId $captured.NetId 'Add NetId 错误'
        Assert-Equal $script:FakeAdsTarget.Address $captured.IPOrHostName 'Add 地址错误'
        Assert-True $captured.SelfSigned 'TC3 未使用 SelfSigned'
        Assert-True $captured.Quiet '未禁用交互确认'
        Assert-True (-not $captured.RemotePersistanceProvided) '兼容性要求不额外指定 RemotePersistance'
        Assert-True (-not $captured.TimeoutProvided) '兼容性要求不额外指定 Timeout'

        $state2 = New-FakeAdsState -Verify @($true)
        $global:FakeAds = $state2
        $result2 = Add-NetIPSwitchStaticAdsRoute -ControllerIP $state2.Target.Address -Credential $adsCredential -SelfSigned $false -ModulePath $adsModulePath -BaseDelayMs 0
        Assert-Equal 'Verified' $result2.State 'TC2 成功结果状态错误'
        Assert-True (-not $state2.LastAddParams.SelfSigned) 'TC2 兼容模式错误启用 SelfSigned'
        Assert-True (-not $result2.IsSecure) 'TC2 未返回实际 IsSecure=false'
        Assert-True (-not $result2.SelfSigned) 'TC2 未返回实际 SelfSigned=false'
        Assert-Equal 'TC2Unencrypted' $result2.Security 'TC2 未返回实际 Security'
        Assert-True $result2.RouteCreated 'TC2 新建路由 RouteCreated 应为 true'
        Assert-Equal 0 $state2.NonQuietCalls 'TC2 验证未强制使用 -Quiet'
    }

    Invoke-Test 'ADS UI 结果分支与 Busy 重入' {
        $mainForm = Get-Content -LiteralPath (Join-Path $root 'src\ui\MainForm.ps1') -Raw -Encoding UTF8
        Assert-True ($mainForm.Contains("State -eq 'Verified'")) 'UI 缺少 Verified 分支'
        Assert-True ($mainForm.Contains("State -eq 'VerificationFailed'")) 'UI 缺少 VerificationFailed 分支'
        Assert-True ($mainForm.Contains('ads.verify_failed_status')) 'UI 未使用验证失败状态键'
        Assert-True ($mainForm.Contains("'Warning'")) '验证失败未使用 Warning'
        Assert-True ($mainForm.Contains('$adsStarted')) '外层未记录 Ads 是否已启动'
        Assert-True ($mainForm.Contains('if (-not $adsStarted)')) '外层未按 Ads 启动状态决定解除 Busy'
        Assert-True ($mainForm.Contains('if ($script:AdsJob)')) '未防止覆盖运行中的 AdsJob'
        Assert-True ($mainForm.Contains('return $true')) 'Invoke-UiAdsRoute 未返回已启动状态'
        Assert-True ($mainForm.Contains('$script:AdsTimer = $null')) 'AdsTimer 完成后未清空引用'
        Assert-True ($mainForm.Contains('Close-NetIPSwitchAdsResources')) 'UI 未使用可测试的资源清理 helper'
        Assert-True ($mainForm.Contains("if (-not `$script:AdsJob)")) 'Timer tick 未处理空 Job'
        Assert-True ($mainForm.Contains('$form.IsDisposed')) 'Timer tick 未处理已释放窗体'
        Assert-True ($mainForm.Contains('$timedOut')) '90 秒超时未使用 Unknown 标志'
        Assert-True ($mainForm.Contains('ads.timeout_unknown_status')) '90 秒超时未使用专用状态键'
        Assert-True ($mainForm.Contains('ads.complete_message_reused')) '复用成功未区分弹窗文案'
        Assert-True ($mainForm.Contains('Verification.Results') -or $mainForm.Contains('Verification.Error')) '验证失败日志缺少详情'
        $zh = Get-Content -LiteralPath (Join-Path $root 'assets\lang\zh-CN.json') -Raw -Encoding UTF8 | ConvertFrom-Json
        $en = Get-Content -LiteralPath (Join-Path $root 'assets\lang\en-US.json') -Raw -Encoding UTF8 | ConvertFrom-Json
        foreach ($key in @('ads.verify_failed_status', 'ads.verify_failed_title', 'ads.verify_failed_message', 'ads.route_conflict', 'ads.security_conflict', 'ads.complete_message_reused', 'ads.timeout_unknown_status', 'ads.timeout_unknown_title', 'ads.timeout_unknown_message')) {
            Assert-True ($zh.PSObject.Properties.Name -contains $key) ('中文缺少 ' + $key)
            Assert-True ($en.PSObject.Properties.Name -contains $key) ('英文缺少 ' + $key)
        }
    }
} finally {
    Remove-Module NetIPSwitch.Ads,TcXaeMgmt -Force -ErrorAction SilentlyContinue
    if (Test-Path -LiteralPath $adsTestTemp) { Remove-Item -LiteralPath $adsTestTemp -Recurse -Force -ErrorAction SilentlyContinue }
}

Invoke-Test '中英文语言资源键完整且可格式化' {
    $zh = Get-Content -LiteralPath (Join-Path $root 'assets\lang\zh-CN.json') -Raw -Encoding UTF8 | ConvertFrom-Json
    $en = Get-Content -LiteralPath (Join-Path $root 'assets\lang\en-US.json') -Raw -Encoding UTF8 | ConvertFrom-Json
    $zhKeys = @($zh.PSObject.Properties.Name | Sort-Object)
    $enKeys = @($en.PSObject.Properties.Name | Sort-Object)
    Assert-True ($zhKeys.Count -gt 20) '中文资源键数量异常'
    Assert-Equal ($zhKeys -join ',') ($enKeys -join ',') '中英文资源键不一致'
    $usedKeys = @()
    foreach ($file in (Get-ChildItem -LiteralPath (Join-Path $root 'src') -Recurse -File | Where-Object { $_.Extension -in @('.ps1', '.psm1') })) {
        $content = Get-Content -LiteralPath $file.FullName -Raw -Encoding UTF8
        foreach ($match in [regex]::Matches($content, "L\s+'([^']+)'")) { $usedKeys += $match.Groups[1].Value }
    }
    $missing = @($usedKeys | Sort-Object -Unique | Where-Object { $zhKeys -notcontains $_ })
    Assert-Equal '' ($missing -join ',') '存在未定义的翻译键'
    Initialize-NetIPSwitchLocalization -AppDir $root -Language 'en-US'
    Assert-Equal 'Discover and connect' (L 'action.discover') '英文主按钮翻译错误'
    $formatted = L 'status.controller_reachable' @('192.168.1.87', '192.168.1.10')
    Assert-True ($formatted.Contains('192.168.1.87') -and $formatted.Contains('192.168.1.10')) '英文格式化参数未替换'
    Initialize-NetIPSwitchLocalization -AppDir $root -Language 'zh-CN'
    Assert-Equal '发现并连接' (L 'action.discover') '中文主按钮翻译错误'
    Assert-Equal 'test.missing_key' (L 'test.missing_key') '缺失键没有回退为键名'
    Assert-Equal 'en-US' (Resolve-NetIPSwitchLanguage 'en-US') '显式英文偏好未保留'
    Assert-Equal 'zh-CN' (Resolve-NetIPSwitchLanguage 'zh-CN') '显式中文偏好未保留'
    Assert-True ((Resolve-NetIPSwitchLanguage '') -in @('zh-CN', 'en-US')) '系统语言回退失败'
}

if ($IncludeLive) {
    Invoke-Test '本机网卡只读枚举' {
        $cfg = [ordered]@{ nicknames = @{}; lastMac = ''; preferDescription = '' }
        $cards = @(Get-AdapterList -IncludeVirtual:$false -Config $cfg)
        Assert-True ($cards.Count -gt 0) '未枚举到物理网卡'
        $info = Get-AdapterInfo -Index ([int]$cards[0].Index) -Force
        Assert-True ($null -ne $info) '网卡快照为空'
    }
    Invoke-Test '本机嗅探依赖检测' {
        $status = Get-NetIPSwitchDependencyStatus -Configured ''
        Write-Host ('      tshark={0}；Npcap={1}；Ready={2}' -f $status.TsharkPath, $status.NpcapInstalled, $status.Ready)
        Assert-True ($null -ne $status) '依赖状态为空'
    }
}

Write-Host ''
Write-Host ('自测结果：{0} 通过，{1} 失败' -f $script:Passed, $script:Failed)
if ($script:Failed -gt 0) { exit 1 }
exit 0
