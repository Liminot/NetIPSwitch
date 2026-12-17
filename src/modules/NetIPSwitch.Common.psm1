function Normalize-Mac {
    param($Mac)
    if (-not $Mac) { return '' }
    return (([string]$Mac).ToUpper() -replace '[:-]', '' -replace '\.', '')
}

function Test-ValidIP {
    param([string]$Value)
    if (-not $Value) { return $false }
    $address = $null
    if (-not [System.Net.IPAddress]::TryParse($Value, [ref]$address)) { return $false }
    return ($address.GetAddressBytes().Count -eq 4)
}

function Convert-PrefixToMask {
    param([int]$Prefix)
    if ($Prefix -lt 0 -or $Prefix -gt 32) { return '' }
    $mask = [uint32]0
    for ($i = 0; $i -lt $Prefix; $i++) {
        $mask = $mask -bor ([uint32]1 -shl (31 - $i))
    }
    $bytes = [System.BitConverter]::GetBytes([uint32]$mask)
    if ([System.BitConverter]::IsLittleEndian) { [array]::Reverse($bytes) }
    return (($bytes | ForEach-Object { $_.ToString() }) -join '.')
}

function Test-ValidMask {
    param([string]$Mask)
    $address = $null
    if (-not [System.Net.IPAddress]::TryParse($Mask, [ref]$address)) { return $false }
    $bytes = $address.GetAddressBytes()
    if ($bytes.Count -ne 4) { return $false }
    $seenZero = $false
    $bits = 0
    foreach ($byte in $bytes) {
        for ($i = 7; $i -ge 0; $i--) {
            if (($byte -band (1 -shl $i)) -ne 0) {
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
    param([string]$Mask)
    if (-not (Test-ValidMask -Mask $Mask)) { return -1 }
    $address = [System.Net.IPAddress]::Parse($Mask)
    $bits = 0
    foreach ($byte in $address.GetAddressBytes()) {
        for ($i = 7; $i -ge 0; $i--) {
            if (($byte -band (1 -shl $i)) -ne 0) { $bits++ }
        }
    }
    return $bits
}

function Get-MatchedLocalIP {
    param([string]$ControllerIP, [int]$LastOctet)
    if (-not (Test-ValidIP $ControllerIP)) { return $null }
    $parts = $ControllerIP.Split('.')
    $base = $parts[0] + '.' + $parts[1] + '.' + $parts[2] + '.'
    $octet = $LastOctet
    if ($octet -lt 1 -or $octet -gt 254) { $octet = 87 }
    if (($base + $octet) -eq $ControllerIP) {
        $octet++
        if ($octet -gt 254) { $octet = 1 }
    }
    return [pscustomobject]@{
        IP = $base + $octet
        Mask = $(if ($ControllerIP -like '169.254.*') { '255.255.0.0' } else { '255.255.255.0' })
    }
}

function New-NetIPSwitchDefaultConfig {
    return [ordered]@{
        lastMac = ''
        preferDescription = ''
        nicknames = @{}
        tsharkPath = ''
        npcapDevice = ''
        sniffSeconds = 30
        myLastOctet = 87
        beckhoffOuis = @('000105')
        sweepExtraPrefixes = @()
        lastControllerIp = ''
        lastControllerMac = ''
        language = ''
    }
}

function Initialize-NetIPSwitchState {
    param([string]$AppDir, [string]$StateRoot = '')
    if (-not $AppDir) { throw (L 'common.appdir_empty') }
    if (-not $StateRoot) {
        $StateRoot = Join-Path ([Environment]::GetFolderPath('CommonApplicationData')) 'NetIPSwitch'
    }
    $logDir = Join-Path $StateRoot 'logs'
    New-Item -ItemType Directory -Path $logDir -Force | Out-Null
    $state = @{
        AppDir = $AppDir
        StateRoot = $StateRoot
        ConfigFile = Join-Path $StateRoot 'config.json'
        PresetFile = Join-Path $StateRoot 'presets.json'
        LogDirectory = $logDir
        LogFile = Join-Path $logDir ('netip-' + (Get-Date -Format 'yyyyMMdd') + '.log')
        DefaultConfigFile = Join-Path $AppDir 'assets\config.default.json'
        DefaultPresetFile = Join-Path $AppDir 'assets\presets.default.json'
    }
    foreach ($pair in @(
        @((Join-Path $AppDir 'config.json'), $state.ConfigFile),
        @((Join-Path $AppDir 'presets.json'), $state.PresetFile)
    )) {
        if ((Test-Path -LiteralPath $pair[0]) -and -not (Test-Path -LiteralPath $pair[1])) {
            Copy-Item -LiteralPath $pair[0] -Destination $pair[1]
            Write-NetIPSwitchLog -State $state -Message ('已迁移旧配置：' + $pair[0])
        }
    }
    return $state
}

function Write-NetIPSwitchLog {
    param($State, [string]$Level = 'INFO', [string]$Message)
    if (-not $State -or -not $State.LogFile) { return }
    try {
        $line = '[{0}] [{1}] {2}' -f (Get-Date -Format 'yyyy-MM-dd HH:mm:ss.fff'), $Level, $Message
        [System.IO.File]::AppendAllText($State.LogFile, $line + [Environment]::NewLine, [System.Text.Encoding]::UTF8)
    } catch { }
}

function Read-NetIPSwitchJson {
    param([string]$Path)
    return (Get-Content -LiteralPath $Path -Raw -Encoding UTF8 -ErrorAction Stop | ConvertFrom-Json -ErrorAction Stop)
}

function Get-NetIPSwitchConfig {
    param($State)
    $config = New-NetIPSwitchDefaultConfig
    $path = $(if (Test-Path -LiteralPath $State.ConfigFile) { $State.ConfigFile } else { $State.DefaultConfigFile })
    if (-not $path -or -not (Test-Path -LiteralPath $path)) { return $config }
    try {
        $json = Read-NetIPSwitchJson $path
    } catch {
        Write-NetIPSwitchLog -State $State -Level 'ERROR' -Message (L 'common.config_read_failed' @($_.Exception.Message))
        return $config
    }

    foreach ($key in @('lastMac', 'preferDescription', 'tsharkPath', 'npcapDevice', 'lastControllerIp', 'lastControllerMac', 'language')) {
        if ($json.PSObject.Properties.Name -contains $key) { $config[$key] = [string]$json.$key }
    }
    foreach ($key in @('sniffSeconds', 'myLastOctet')) {
        if ($json.PSObject.Properties.Name -contains $key) { $config[$key] = [int]$json.$key }
    }
    if ($json.beckhoffOuis) { $config.beckhoffOuis = @($json.beckhoffOuis) }
    if ($json.sweepExtraPrefixes) { $config.sweepExtraPrefixes = @($json.sweepExtraPrefixes) }
    if ($json.nicknames) {
        $config.nicknames = @{}
        foreach ($property in $json.nicknames.PSObject.Properties) {
            $key = Normalize-Mac $property.Name
            if ($key) { $config.nicknames[$key] = [string]$property.Value }
        }
    }
    $config.lastMac = Normalize-Mac $config.lastMac
    $config.lastControllerMac = Normalize-Mac $config.lastControllerMac
    if ($config.sniffSeconds -lt 30) { $config.sniffSeconds = 30 }
    if ($config.myLastOctet -lt 1 -or $config.myLastOctet -gt 254) { $config.myLastOctet = 87 }
    return $config
}

function Save-NetIPSwitchConfig {
    param($State, $Config)
    $clone = [ordered]@{}
    foreach ($key in $Config.Keys) { $clone[$key] = $Config[$key] }
    $clone.lastMac = Normalize-Mac $clone.lastMac
    $clone.lastControllerMac = Normalize-Mac $clone.lastControllerMac
    $nicknames = [ordered]@{}
    foreach ($key in @($clone.nicknames.Keys)) {
        $normalized = Normalize-Mac $key
        if ($normalized) { $nicknames[$normalized] = $clone.nicknames[$key] }
    }
    $clone.nicknames = $nicknames
    $json = $clone | ConvertTo-Json -Depth 5
    $temp = $State.ConfigFile + '.tmp'
    try {
        [System.IO.File]::WriteAllText($temp, $json + [Environment]::NewLine, [System.Text.UTF8Encoding]::new($false))
        if (Test-Path -LiteralPath $State.ConfigFile) {
            [System.IO.File]::Replace($temp, $State.ConfigFile, $State.ConfigFile + '.bak')
        } else {
            [System.IO.File]::Move($temp, $State.ConfigFile)
        }
    } catch {
        if (Test-Path -LiteralPath $temp) { Remove-Item -LiteralPath $temp -Force -ErrorAction SilentlyContinue }
        Write-NetIPSwitchLog -State $State -Level 'ERROR' -Message (L 'common.config_save_failed' @($_.Exception.Message))
        throw
    }
}

function Get-NetIPSwitchPresets {
    param($State)
    $path = $(if (Test-Path -LiteralPath $State.PresetFile) { $State.PresetFile } else { $State.DefaultPresetFile })
    if ($path -and (Test-Path -LiteralPath $path)) {
        try {
            $items = @(Read-NetIPSwitchJson $path)
            if ($items.Count -gt 0) { return $items }
        } catch {
            Write-NetIPSwitchLog -State $State -Level 'ERROR' -Message (L 'common.preset_read_failed' @($_.Exception.Message))
        }
    }
    return @(
        [pscustomobject]@{ name = '169.254 (PLC/链路本地)'; prefix = '169.254.'; mask = '255.255.0.0'; gateway = '' },
        [pscustomobject]@{ name = '192.168 (内网/调试)'; prefix = '192.168.'; mask = '255.255.255.0'; gateway = '' }
    )
}

function Resolve-NetIPSwitchLanguage {
    param([string]$Configured = '')
    if ($Configured -in @('zh-CN', 'en-US')) { return $Configured }
    $culture = [System.Globalization.CultureInfo]::CurrentUICulture.Name
    if ($culture -like 'zh-*') { return 'zh-CN' }
    return 'en-US'
}

function Initialize-NetIPSwitchLocalization {
    param([string]$AppDir, [string]$Language = '')
    $script:NetIPSwitchLanguages = @{}
    foreach ($name in @('zh-CN', 'en-US')) {
        $path = Join-Path $AppDir ('assets\lang\' + $name + '.json')
        $json = Read-NetIPSwitchJson $path
        $strings = @{}
        foreach ($property in $json.PSObject.Properties) { $strings[$property.Name] = [string]$property.Value }
        $script:NetIPSwitchLanguages[$name] = $strings
    }
    $script:NetIPSwitchLanguage = Resolve-NetIPSwitchLanguage $Language
}

function Set-NetIPSwitchLanguage {
    param([string]$Language)
    $resolved = Resolve-NetIPSwitchLanguage $Language
    $script:NetIPSwitchLanguage = $resolved
    return $resolved
}

function L {
    param([string]$Key, [object[]]$Arguments = @())
    $format = $null
    if ($script:NetIPSwitchLanguages -and $script:NetIPSwitchLanguages.ContainsKey($script:NetIPSwitchLanguage)) {
        $table = $script:NetIPSwitchLanguages[$script:NetIPSwitchLanguage]
        if ($table.ContainsKey($Key)) { $format = $table[$Key] }
    }
    if (-not $format) { return $Key }
    if ($Arguments.Count -eq 0) { return $format }
    return [string]::Format([System.Globalization.CultureInfo]::CurrentCulture, $format, $Arguments)
}

Export-ModuleMember -Function @(
    'Normalize-Mac', 'Test-ValidIP', 'Test-ValidMask', 'Convert-PrefixToMask', 'Convert-MaskToPrefix',
    'Get-MatchedLocalIP', 'New-NetIPSwitchDefaultConfig', 'Initialize-NetIPSwitchState', 'Write-NetIPSwitchLog',
    'Get-NetIPSwitchConfig', 'Save-NetIPSwitchConfig', 'Get-NetIPSwitchPresets',
    'Resolve-NetIPSwitchLanguage', 'Initialize-NetIPSwitchLocalization', 'Set-NetIPSwitchLanguage', 'L'
)
