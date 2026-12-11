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
    Assert-Equal '00010589038C' (Normalize-Mac '00-01-05-89-03-8c') 'MAC 规范化错误'
    Assert-True (Test-BeckhoffMac '00:01:05:89:03:8C' @('000105')) 'Beckhoff OUI 未命中'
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
    $probe = ConvertFrom-TsharkArpLine -Line '00:01:05:89:03:8c,0.0.0.0,169.254.65.141,1' -Ouis @('000105')
    Assert-Equal '169.254.65.141' $probe.IP 'ARP Probe 应取目标地址'
    $reply = ConvertFrom-TsharkArpLine -Line '00:01:05:89:03:8c,192.168.1.10,192.168.1.87,2' -Ouis @('000105')
    Assert-Equal '192.168.1.10' $reply.IP 'ARP 应答应取源地址'
    $other = ConvertFrom-TsharkArpLine -Line 'e4:1f:d5:26:57:73,192.168.1.20,192.168.1.87,2' -Ouis @('000105')
    Assert-True ($null -eq $other) '其他厂商 ARP 被误命中'
    $nbns = ConvertFrom-TsharkArpLine -Line '00:01:05:89:03:8c,,,,169.254.218.191' -Ouis @('000105')
    Assert-Equal '169.254.218.191' $nbns.IP 'TC2 NBNS 源地址未识别'
    Assert-Equal 'NBNS' $nbns.Protocol 'NBNS 协议类型未标记'
    $otherNbns = ConvertFrom-TsharkArpLine -Line 'e4:1f:d5:26:57:73,,,,169.254.218.192' -Ouis @('000105')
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
            'echo 00:01:05:89:03:8c,192.168.1.10,192.168.1.87,2',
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
    Add-BeckhoffHit -FoundMap $map -Res @{ IP = '192.168.1.10'; Mac = '00-01-05-89-03-8C' } -How 'ARP 缓存'
    Add-BeckhoffHit -FoundMap $map -Res @{ IP = '192.168.1.11'; Mac = '00:01:05:89:03:8c' } -How '网段扫描'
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

Invoke-Test '静态 ADS 双向路由与 TC3 自签名参数' {
    $temp = Join-Path $env:TEMP ('NetIPSwitch-Test-' + [guid]::NewGuid().ToString('N'))
    $moduleRoot = Join-Path $temp 'modules'
    $moduleDir = Join-Path $moduleRoot 'TcXaeMgmt'
    New-Item -ItemType Directory -Path $moduleDir -Force | Out-Null
    $moduleContent = @'
Add-Type -TypeDefinition "namespace TwinCAT.Ads { public class AmsNetId { public AmsNetId(string address) {} } }"
function Add-AdsRoute {
    [CmdletBinding(SupportsShouldProcess = $true)]
    param(
        [string[]]$Address,
        [object[]]$InputObject,
        [string]$Name,
        [string]$NetId,
        [string]$IPOrHostName,
        [System.Management.Automation.PSCredential]$Credential,
        [string]$RemotePersistance,
        [int]$Timeout,
        [switch]$SelfSigned,
        [switch]$PassThru,
        [switch]$Quiet
    )
    $global:FakeRouteAdded = $true
    $global:LastRouteParams = @{
        Address = $(if ($Address) { $Address } elseif ($IPOrHostName) { $IPOrHostName } else { @($InputObject[0].Address) })
        RemotePersistance = $RemotePersistance
        Timeout = $Timeout
        TimeoutProvided = $PSBoundParameters.ContainsKey('Timeout')
        SelfSigned = $SelfSigned.IsPresent
        Credential = $Credential
        Quiet = $Quiet.IsPresent
    }
    $global:LastRouteParams | ConvertTo-Json -Depth 4 | Set-Content -LiteralPath (Join-Path $PSScriptRoot 'last-route-params.json') -Encoding UTF8
    return [pscustomobject]@{ Name = 'CX_TEST'; NetId = '169.254.218.191.1.1'; Address = $(if ($Address) { $Address[0] } elseif ($IPOrHostName) { $IPOrHostName } else { $InputObject[0].Address }) }
}
function Get-AdsRoute {
    [CmdletBinding()]
    param([switch]$All, [string]$Address, [switch]$Force, [string]$Name)
    if ($Name -and -not $global:FakeRouteAdded) { return $null }
    return [pscustomobject]@{ Name = $(if ($Name) { $Name } else { 'CX_TEST' }); NetId = '169.254.218.191.1.1'; Address = $(if ($Address) { $Address } else { '169.254.218.191' }) }
}
function Test-AdsRoute {
    [CmdletBinding()]
    param([Parameter(ValueFromPipeline = $true)]$InputObject)
    process { return [pscustomobject]@{ Success = $true; Name = $InputObject.Name } }
}
function Get-AdsRouteLastParams {
    $path = Join-Path $PSScriptRoot 'last-route-params.json'
    if (Test-Path -LiteralPath $path) { return Get-Content -LiteralPath $path -Raw | ConvertFrom-Json }
    return $null
}
Export-ModuleMember -Function Add-AdsRoute,Get-AdsRoute,Test-AdsRoute,Get-AdsRouteLastParams
'@
    Set-Content -LiteralPath (Join-Path $moduleDir 'TcXaeMgmt.psm1') -Value $moduleContent -Encoding UTF8
    Set-Content -LiteralPath (Join-Path $moduleDir 'TcXaeMgmt.psd1') -Value "@{ ModuleVersion = '99.0.0'; RootModule = 'TcXaeMgmt.psm1' }" -Encoding ASCII
    $fakeModulePath = Join-Path $moduleDir 'TcXaeMgmt.psd1'
    $oldModulePath = $env:PSModulePath
    try {
        $env:PSModulePath = $moduleRoot + ';' + $oldModulePath
        Remove-Module NetIPSwitch.Ads,TcXaeMgmt -Force -ErrorAction SilentlyContinue
        Import-Module (Join-Path $root 'src\modules\NetIPSwitch.Ads.psm1') -Force -DisableNameChecking
        $credential = New-Object System.Management.Automation.PSCredential -ArgumentList @('Administrator', (ConvertTo-SecureString 'secret' -AsPlainText -Force))
        $global:FakeRouteAdded = $false
        $result = Add-NetIPSwitchStaticAdsRoute -ControllerIP '169.254.218.191' -Credential $credential -SelfSigned $true -ModulePath $fakeModulePath
        $captured = Get-AdsRouteLastParams | Select-Object -First 1
        Assert-Equal '' $captured.RemotePersistance '兼容性要求不额外指定 RemotePersistance'
        Assert-True ($captured.TimeoutProvided -ne $true) '兼容性要求不额外指定 Timeout'
        Assert-True ($captured.SelfSigned -eq $true) 'TC3 未使用 SelfSigned'
        Assert-Equal '169.254.218.191' $captured.Address ('控制器地址传递错误：' + ($captured | ConvertTo-Json -Compress))
        Assert-True $captured.Quiet '未禁用交互确认'
        Assert-True $result.RouteVerified '路由验证结果未返回'
        Assert-Equal 'CX_TEST' $result.Name '路由名称返回错误'
        Assert-Equal '169.254.218.191.1.1' $result.NetId 'AMS NetId 返回错误'
        $global:FakeRouteAdded = $false
        $result2 = Add-NetIPSwitchStaticAdsRoute -ControllerIP '169.254.218.191' -Credential $credential -SelfSigned $false -ModulePath $fakeModulePath
        $captured2 = Get-AdsRouteLastParams | Select-Object -First 1
        Assert-True ($captured2.SelfSigned -ne $true) 'TC2 兼容模式错误启用 SelfSigned'
        Assert-True $result2.RouteVerified 'TC2 兼容模式验证失败'
    } finally {
        $env:PSModulePath = $oldModulePath
        Remove-Module NetIPSwitch.Ads,TcXaeMgmt -Force -ErrorAction SilentlyContinue
        if (Test-Path -LiteralPath $temp) { Remove-Item -LiteralPath $temp -Recurse -Force }
    }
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
