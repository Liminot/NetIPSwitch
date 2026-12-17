function Show-NetIPSwitchMainForm {
    param($State, $Config)

    Add-Type -AssemblyName System.Windows.Forms
    Add-Type -AssemblyName System.Drawing
    [System.Windows.Forms.Application]::EnableVisualStyles()

    $form = New-Object System.Windows.Forms.Form
    $form.Text = (L 'app.title')
    $form.Icon = New-Object System.Drawing.Icon -ArgumentList @((Join-Path $State.AppDir 'assets\NetIPSwitch.ico'))
    $form.Font = New-Object System.Drawing.Font -ArgumentList @('Microsoft YaHei UI', 9)
    $form.StartPosition = 'CenterScreen'
    $form.FormBorderStyle = 'FixedDialog'
    $form.MaximizeBox = $false
    $form.MinimizeBox = $false
    $form.ClientSize = New-Object System.Drawing.Size -ArgumentList @(560, 360)

    $main = New-Object System.Windows.Forms.GroupBox
    $main.Text = (L 'app.main_group')
    $main.Location = New-Object System.Drawing.Point -ArgumentList @(12, 10)
    $main.Size = New-Object System.Drawing.Size -ArgumentList @(536, 230)
    $form.Controls.Add($main)

    $label = New-Object System.Windows.Forms.Label
    $label.Text = (L 'adapter.label')
    $label.Location = New-Object System.Drawing.Point -ArgumentList @(14, 23)
    $label.Size = New-Object System.Drawing.Size -ArgumentList @(70, 20)
    $main.Controls.Add($label)

    $cmbAdapter = New-Object System.Windows.Forms.ComboBox
    $cmbAdapter.Location = New-Object System.Drawing.Point -ArgumentList @(88, 20)
    $cmbAdapter.Size = New-Object System.Drawing.Size -ArgumentList @(340, 26)
    $cmbAdapter.DropDownStyle = 'DropDownList'
    $cmbAdapter.DisplayMember = 'Text'
    $main.Controls.Add($cmbAdapter)

    $btnRefresh = New-Object System.Windows.Forms.Button
    $btnRefresh.Text = (L 'adapter.refresh')
    $btnRefresh.Location = New-Object System.Drawing.Point -ArgumentList @(438, 19)
    $btnRefresh.Size = New-Object System.Drawing.Size -ArgumentList @(80, 28)
    $main.Controls.Add($btnRefresh)

    $lblDesc = New-Object System.Windows.Forms.Label
    $lblDesc.Location = New-Object System.Drawing.Point -ArgumentList @(14, 55)
    $lblDesc.Size = New-Object System.Drawing.Size -ArgumentList @(504, 20)
    $lblDesc.ForeColor = [System.Drawing.Color]::DimGray
    $main.Controls.Add($lblDesc)

    $lblCurrent = New-Object System.Windows.Forms.Label
    $lblCurrent.Text = (L 'adapter.current_reading')
    $lblCurrent.Location = New-Object System.Drawing.Point -ArgumentList @(14, 84)
    $lblCurrent.Size = New-Object System.Drawing.Size -ArgumentList @(504, 20)
    $main.Controls.Add($lblCurrent)

    $lblFound = New-Object System.Windows.Forms.Label
    $lblFound.Text = (L 'controller.not_found')
    $lblFound.Location = New-Object System.Drawing.Point -ArgumentList @(14, 112)
    $lblFound.Size = New-Object System.Drawing.Size -ArgumentList @(504, 38)
    $main.Controls.Add($lblFound)

    $lblDependency = New-Object System.Windows.Forms.Label
    $lblDependency.Location = New-Object System.Drawing.Point -ArgumentList @(14, 151)
    $lblDependency.Size = New-Object System.Drawing.Size -ArgumentList @(504, 20)
    $main.Controls.Add($lblDependency)

    $btnDiscover = New-Object System.Windows.Forms.Button
    $btnDiscover.Text = (L 'action.discover')
    $btnDiscover.Font = New-Object System.Drawing.Font -ArgumentList @('Microsoft YaHei UI', 11, [System.Drawing.FontStyle]::Bold)
    $btnDiscover.Location = New-Object System.Drawing.Point -ArgumentList @(14, 181)
    $btnDiscover.Size = New-Object System.Drawing.Size -ArgumentList @(504, 38)
    $btnDiscover.BackColor = [System.Drawing.Color]::FromArgb(0, 102, 153)
    $btnDiscover.ForeColor = [System.Drawing.Color]::White
    $btnDiscover.FlatStyle = 'Flat'
    $main.Controls.Add($btnDiscover)

    $advanced = New-Object System.Windows.Forms.Panel
    $advanced.Location = New-Object System.Drawing.Point -ArgumentList @(12, 282)
    $advanced.Size = New-Object System.Drawing.Size -ArgumentList @(536, 326)
    $advanced.BorderStyle = 'FixedSingle'
    $advanced.Visible = $false
    $form.Controls.Add($advanced)

    $chkVirtual = New-Object System.Windows.Forms.CheckBox
    $chkVirtual.Text = (L 'adapter.show_virtual')
    $chkVirtual.Location = New-Object System.Drawing.Point -ArgumentList @(10, 8)
    $chkVirtual.Size = New-Object System.Drawing.Size -ArgumentList @(125, 22)
    $advanced.Controls.Add($chkVirtual)

    $chkRemember = New-Object System.Windows.Forms.CheckBox
    $chkRemember.Text = (L 'adapter.remember')
    $chkRemember.Checked = $true
    $chkRemember.Location = New-Object System.Drawing.Point -ArgumentList @(145, 8)
    $chkRemember.Size = New-Object System.Drawing.Size -ArgumentList @(130, 22)
    $advanced.Controls.Add($chkRemember)

    $btnRename = New-Object System.Windows.Forms.Button
    $btnRename.Text = (L 'adapter.rename')
    $btnRename.Location = New-Object System.Drawing.Point -ArgumentList @(400, 5)
    $btnRename.Size = New-Object System.Drawing.Size -ArgumentList @(120, 27)
    $advanced.Controls.Add($btnRename)

    $presetLabel = New-Object System.Windows.Forms.Label
    $presetLabel.Text = (L 'preset.label')
    $presetLabel.Location = New-Object System.Drawing.Point -ArgumentList @(10, 40)
    $presetLabel.Size = New-Object System.Drawing.Size -ArgumentList @(100, 20)
    $advanced.Controls.Add($presetLabel)

    $presets = New-Object System.Windows.Forms.FlowLayoutPanel
    $presets.Location = New-Object System.Drawing.Point -ArgumentList @(10, 62)
    $presets.Size = New-Object System.Drawing.Size -ArgumentList @(510, 54)
    $presets.WrapContents = $true
    $presets.AutoScroll = $true
    $advanced.Controls.Add($presets)

    $rbDhcp = New-Object System.Windows.Forms.RadioButton
    $rbDhcp.Text = (L 'network.dhcp')
    $rbDhcp.Location = New-Object System.Drawing.Point -ArgumentList @(10, 123)
    $rbDhcp.Size = New-Object System.Drawing.Size -ArgumentList @(240, 22)
    $advanced.Controls.Add($rbDhcp)

    $rbStatic = New-Object System.Windows.Forms.RadioButton
    $rbStatic.Text = (L 'network.static')
    $rbStatic.Checked = $true
    $rbStatic.Location = New-Object System.Drawing.Point -ArgumentList @(10, 149)
    $rbStatic.Size = New-Object System.Drawing.Size -ArgumentList @(240, 22)
    $advanced.Controls.Add($rbStatic)

    $uiFieldLabels = @{}
    function New-UiField {
        param([string]$Key, [int]$X, [int]$Y, [int]$Width)
        $fieldLabel = New-Object System.Windows.Forms.Label
        $fieldLabel.Text = L $Key
        $fieldLabel.Location = New-Object System.Drawing.Point -ArgumentList @($X, ($Y + 3))
        $fieldLabel.Size = New-Object System.Drawing.Size -ArgumentList @(70, 20)
        $advanced.Controls.Add($fieldLabel)
        $uiFieldLabels[$Key] = $fieldLabel
        $textBox = New-Object System.Windows.Forms.TextBox
        $textBox.Location = New-Object System.Drawing.Point -ArgumentList @(($X + 72), $Y)
        $textBox.Size = New-Object System.Drawing.Size -ArgumentList @($Width, 23)
        $advanced.Controls.Add($textBox)
        return $textBox
    }

    $txtIP = New-UiField -Key 'field.ip' -X 10 -Y 180 -Width 150
    $txtMask = New-UiField -Key 'field.mask' -X 10 -Y 211 -Width 150
    $txtGateway = New-UiField -Key 'field.gateway' -X 10 -Y 242 -Width 150
    $txtDns1 = New-UiField -Key 'field.dns1' -X 280 -Y 180 -Width 100
    $txtDns2 = New-UiField -Key 'field.dns2' -X 280 -Y 211 -Width 100

    $note = New-Object System.Windows.Forms.Label
    $note.Text = (L 'network.optional')
    $note.ForeColor = [System.Drawing.Color]::DimGray
    $note.Location = New-Object System.Drawing.Point -ArgumentList @(280, 244)
    $note.Size = New-Object System.Drawing.Size -ArgumentList @(220, 20)
    $advanced.Controls.Add($note)

    $btnApply = New-Object System.Windows.Forms.Button
    $btnApply.Text = (L 'action.apply')
    $btnApply.Location = New-Object System.Drawing.Point -ArgumentList @(10, 281)
    $btnApply.Size = New-Object System.Drawing.Size -ArgumentList @(170, 30)
    $advanced.Controls.Add($btnApply)

    $btnNcpa = New-Object System.Windows.Forms.Button
    $btnNcpa.Text = (L 'action.open_ncpa')
    $btnNcpa.Location = New-Object System.Drawing.Point -ArgumentList @(190, 281)
    $btnNcpa.Size = New-Object System.Drawing.Size -ArgumentList @(170, 30)
    $advanced.Controls.Add($btnNcpa)

    $btnAdvanced = New-Object System.Windows.Forms.Button
    $btnAdvanced.Text = (L 'action.advanced_expand')
    $btnAdvanced.Location = New-Object System.Drawing.Point -ArgumentList @(12, 250)
    $btnAdvanced.Size = New-Object System.Drawing.Size -ArgumentList @(150, 28)
    $form.Controls.Add($btnAdvanced)

    $btnDiagnostics = New-Object System.Windows.Forms.Button
    $btnDiagnostics.Text = (L 'action.diagnostics')
    $btnDiagnostics.Location = New-Object System.Drawing.Point -ArgumentList @(322, 250)
    $btnDiagnostics.Size = New-Object System.Drawing.Size -ArgumentList @(110, 28)
    $form.Controls.Add($btnDiagnostics)

    $btnClose = New-Object System.Windows.Forms.Button
    $btnClose.Text = (L 'action.exit')
    $btnClose.Location = New-Object System.Drawing.Point -ArgumentList @(442, 250)
    $btnClose.Size = New-Object System.Drawing.Size -ArgumentList @(106, 28)
    $form.Controls.Add($btnClose)

    $languageLabel = New-Object System.Windows.Forms.Label
    $languageLabel.Text = 'Language'
    $languageLabel.Location = New-Object System.Drawing.Point -ArgumentList @(166, 255)
    $languageLabel.Size = New-Object System.Drawing.Size -ArgumentList @(52, 20)
    $form.Controls.Add($languageLabel)

    $cmbLanguage = New-Object System.Windows.Forms.ComboBox
    $cmbLanguage.Location = New-Object System.Drawing.Point -ArgumentList @(220, 250)
    $cmbLanguage.Size = New-Object System.Drawing.Size -ArgumentList @(94, 26)
    $cmbLanguage.DropDownStyle = 'DropDownList'
    $cmbLanguage.DisplayMember = 'Text'
    foreach ($item in @(
        [pscustomobject]@{ Code = 'zh-CN'; Text = '简体中文' },
        [pscustomobject]@{ Code = 'en-US'; Text = 'English' }
    )) { [void]$cmbLanguage.Items.Add($item) }
    $currentLanguage = Resolve-NetIPSwitchLanguage ([string]$Config.language)
    $cmbLanguage.SelectedItem = @($cmbLanguage.Items | Where-Object { $_.Code -eq $currentLanguage })[0]
    $form.Controls.Add($cmbLanguage)

    $statusStrip = New-Object System.Windows.Forms.StatusStrip
    $lblStatus = New-Object System.Windows.Forms.ToolStripStatusLabel
    $lblStatus.Text = (L 'status.ready')
    $lblStatus.Spring = $true
    $lblStatus.TextAlign = 'MiddleLeft'
    [void]$statusStrip.Items.Add($lblStatus)
    $statusStrip.SizingGrip = $false
    $form.Controls.Add($statusStrip)
    $script:NetIPSwitchStatusLabel = $lblStatus

    $script:SuppressAdapterSelection = $false
    $script:LastController = $null

    function Set-UiStatus {
        param([string]$Text)
        $script:NetIPSwitchStatusLabel.Text = $Text
        [System.Windows.Forms.Application]::DoEvents()
    }

    function Update-DependencyStatus {
        $dependency = Get-NetIPSwitchDependencyStatus -Configured ([string]$Config.tsharkPath)
        if ($dependency.TsharkPath) { $Config.tsharkPath = $dependency.TsharkPath }
        $lblDependency.Text = L 'dependency.label' @($dependency.Message)
        $lblDependency.ForeColor = $(if ($dependency.Ready) { [System.Drawing.Color]::DarkGreen } else { [System.Drawing.Color]::Firebrick })
    }

    function Sync-UiInputs {
        $enabled = $rbStatic.Checked
        foreach ($control in @($txtIP, $txtMask, $txtGateway, $txtDns1, $txtDns2)) { $control.Enabled = $enabled }
    }

    function Apply-UiLanguage {
        $form.Text = L 'app.title'
        $main.Text = L 'app.main_group'
        $label.Text = L 'adapter.label'
        $btnRefresh.Text = L 'adapter.refresh'
        $lblCurrent.Text = L 'adapter.current_reading'
        $btnDiscover.Text = L 'action.discover'
        $chkVirtual.Text = L 'adapter.show_virtual'
        $chkRemember.Text = L 'adapter.remember'
        $btnRename.Text = L 'adapter.rename'
        $presetLabel.Text = L 'preset.label'
        $rbDhcp.Text = L 'network.dhcp'
        $rbStatic.Text = L 'network.static'
        foreach ($key in $uiFieldLabels.Keys) { $uiFieldLabels[$key].Text = L $key }
        $note.Text = L 'network.optional'
        $btnApply.Text = L 'action.apply'
        $btnNcpa.Text = L 'action.open_ncpa'
        $btnAdvanced.Text = $(if ($advanced.Visible) { L 'action.advanced_collapse' } else { L 'action.advanced_expand' })
        $btnDiagnostics.Text = L 'action.diagnostics'
        $btnClose.Text = L 'action.exit'
        $languageLabel.Text = 'Language'
        foreach ($item in $cmbAdapter.Items) { $item.Text = Get-AdapterDisplayText -Adapter $item -Config $Config }
        $cmbAdapter.Refresh()
        $script:NetIPSwitchStatusLabel.Text = L 'status.ready'
        $lblFound.Text = $(if ($script:LastController) {
            L 'discovery.controller_label' @($script:LastController.IP, $script:LastController.Mac, $script:LastController.How)
        } else { L 'controller.not_found' })
        if ($cmbAdapter.SelectedItem) {
            $info = Get-AdapterInfo -Index ([int]$cmbAdapter.SelectedItem.Index)
            $lblCurrent.Text = L 'adapter.current_value' @($info.IP, $info.Mask, $info.Dhcp)
        }
        Update-DependencyStatus
    }

    function Update-UiAdapterInfo {
        param($Item, [switch]$Force)
        if (-not $Item) { return }
        $info = Get-AdapterInfo -Index ([int]$Item.Index) -Force:$Force
        $lblDesc.Text = [string]$info.Desc + '  |  ' + [string]$info.Mac
        $lblCurrent.Text = L 'adapter.current_value' @($info.IP, $info.Mask, $info.Dhcp)
        $txtIP.Text = $(if ($info.IP -ne (L 'network.no_value')) { $info.IP } else { '' })
        $txtMask.Text = $info.Mask
        $txtGateway.Text = $info.Gateway
        $dns = @()
        if ($info.DNS) { $dns = @($info.DNS -split ',' | ForEach-Object { $_.Trim() } | Where-Object { $_ }) }
        $txtDns1.Text = $(if ($dns.Count -gt 0) { $dns[0] } else { '' })
        $txtDns2.Text = $(if ($dns.Count -gt 1) { $dns[1] } else { '' })
        if ($info.Dhcp -eq (L 'network.dhcp_auto')) { $rbDhcp.Checked = $true } else { $rbStatic.Checked = $true }
        Sync-UiInputs
    }

    function Reload-UiAdapters {
        param([string]$SelectMac = '')
        $script:SuppressAdapterSelection = $true
        try {
            $cards = @(Get-AdapterList -IncludeVirtual ([bool]$chkVirtual.Checked) -Config $Config)
            $cmbAdapter.Items.Clear()
            foreach ($card in $cards) { [void]$cmbAdapter.Items.Add($card) }
            if ($cards.Count -eq 0) {
                Set-UiStatus (L 'status.no_adapter')
                return
            }
            $target = $null
            $reason = ''
            if ($SelectMac) {
                $normalized = Normalize-Mac $SelectMac
                $target = @($cards | Where-Object { (Normalize-Mac $_.Mac) -eq $normalized } | Select-Object -First 1)[0]
                if ($target) { $reason = L 'status.current_adapter' @($target.Name, $(if ($target.Status -eq 'Up') { L 'status.connected' } else { L 'status.disconnected' })) }
            }
            if (-not $target) {
                $pick = Select-PreferredAdapter -Adapters $cards -Config $Config
                if ($pick) { $target = $pick.Item; $reason = $pick.Reason }
            }
            if ($target) { $cmbAdapter.SelectedItem = $target } else { $cmbAdapter.SelectedIndex = 0 }
            if ($reason) { Set-UiStatus $reason }
        } finally {
            $script:SuppressAdapterSelection = $false
        }
        Update-UiAdapterInfo -Item $cmbAdapter.SelectedItem -Force
    }

    function Set-UiBusy {
        param([bool]$Busy)
        $btnDiscover.Enabled = -not $Busy
        $btnApply.Enabled = -not $Busy
        $btnRefresh.Enabled = -not $Busy
        $btnAdvanced.Enabled = -not $Busy
        $form.UseWaitCursor = $Busy
        [System.Windows.Forms.Application]::DoEvents()
    }

    function Save-UiSelection {
        if ($chkRemember.Checked -and $cmbAdapter.SelectedItem) {
            $Config.lastMac = [string]$cmbAdapter.SelectedItem.Mac
        }
        Save-NetIPSwitchConfig -State $State -Config $Config
    }

    function Invoke-UiStaticConfiguration {
        param($Selected, [string]$IP, [string]$Mask, [string]$Gateway, [string]$Dns1, [string]$Dns2, [string]$ControllerIP = '')
        if (-not (Test-ValidIP $IP)) { [void][System.Windows.Forms.MessageBox]::Show((L 'input.invalid_ip'), (L 'input.error')); return $false }
        if (-not (Test-ValidMask $Mask)) { [void][System.Windows.Forms.MessageBox]::Show((L 'input.invalid_mask'), (L 'input.error')); return $false }
        foreach ($value in @($Gateway, $Dns1, $Dns2)) {
            if ($value -and -not (Test-ValidIP $value)) { [void][System.Windows.Forms.MessageBox]::Show((L 'input.invalid_gateway_dns' @($value)), (L 'input.error')); return $false }
        }
        $old = Get-AdapterInfo -Index ([int]$Selected.Index)
        $message = (L 'label.adapter') + ': ' + $Selected.Name + [Environment]::NewLine +
            (L 'label.current_address') + ': ' + $old.IP + [Environment]::NewLine +
            (L 'label.new_address') + ': ' + $IP + ' / ' + $Mask + [Environment]::NewLine +
            (L 'label.gateway') + ': ' + $(if ($Gateway) { $Gateway } else { L 'value.empty' }) + [Environment]::NewLine + [Environment]::NewLine + (L 'confirm.apply_question')
        if ([System.Windows.Forms.MessageBox]::Show($message, (L 'confirm.network_title'), 'YesNo', 'Question') -ne 'Yes') {
            Set-UiStatus (L 'status.cancelled')
            return $false
        }
        try {
            Set-UiStatus (L 'status.applying' @($Selected.Name, $IP))
            Set-StaticIPv4 -Index ([int]$Selected.Index) -IP $IP -Mask $Mask -Gateway $Gateway -Dns1 $Dns1 -Dns2 $Dns2
            Save-UiSelection
            Start-Sleep -Milliseconds 500
            Update-UiAdapterInfo -Item $Selected -Force
            Write-NetIPSwitchLog -State $State -Message ('静态地址已应用：' + $Selected.Name + ' = ' + $IP + '/' + $Mask)
            if ($ControllerIP) {
                $ping = Test-ControllerConnection -IPAddress $ControllerIP -LocalIP $IP
                if ($ping.Success) {
                    Set-UiStatus (L 'status.controller_reachable' @($IP, $ControllerIP))
                } else {
                    $reasonText = Get-PingReasonText -Reason $ping.Reason
                    Write-NetIPSwitchLog -State $State -Level 'WARN' -Message ('控制器 Ping 失败：目标=' + $ControllerIP + '；Reason=' + $ping.Reason + '；Status=' + $ping.Status + '；Attempts=' + $ping.Attempts)
                    Set-UiStatus (L 'status.ping_failed' @($reasonText))
                }
            } else {
                Set-UiStatus (L 'status.apply_done' @($Selected.Name, $IP))
            }
            return $true
        } catch {
            Write-NetIPSwitchLog -State $State -Level 'ERROR' -Message ('地址应用失败：' + $_.Exception.ToString())
            [void][System.Windows.Forms.MessageBox]::Show((L 'error.apply_failed' @($_.Exception.Message, $State.LogFile)), (L 'error.title'), 'OK', 'Error')
            Set-UiStatus (L 'status.apply_rollback')
            Update-UiAdapterInfo -Item $Selected -Force
            return $false
        }
    }

    function Invoke-UiAdsRoute {
        param([string]$ControllerIP)
        if ($script:AdsJob) {
            Set-UiStatus (L 'ads.working')
            return $true
        }
        $capability = Get-NetIPSwitchAdsCapability -AppDir $State.AppDir
        if (-not $capability.Available) {
            Set-UiStatus (L 'ads.unavailable_status')
            [void][System.Windows.Forms.MessageBox]::Show(
                $capability.Message,
                (L 'ads.unavailable_title'), 'OK', 'Information')
            return $false
        }
        $answer = [System.Windows.Forms.MessageBox]::Show(
            (L 'ads.confirm_message' @($ControllerIP)),
            (L 'ads.confirm_title'), 'YesNo', 'Question')
        if ($answer -ne 'Yes') { Set-UiStatus (L 'ads.skipped'); return $false }
        $credentialInfo = Show-NetIPSwitchCredentialDialog -ControllerIP $ControllerIP
        if (-not $credentialInfo) { Set-UiStatus (L 'ads.cancelled'); return $false }
        Set-UiBusy $true
        Set-UiStatus (L 'ads.working')
        $script:AdsStopwatch = [System.Diagnostics.Stopwatch]::StartNew()
        $script:AdsJob = Start-Job -ScriptBlock {
            param($IP, $Credential, $SelfSigned, $AppDir)
            Set-ExecutionPolicy -Scope Process -ExecutionPolicy Bypass -Force
            Import-Module (Join-Path $AppDir 'src\modules\NetIPSwitch.Common.psm1') -Force -DisableNameChecking
            Import-Module (Join-Path $AppDir 'src\modules\NetIPSwitch.Ads.psm1') -Force -DisableNameChecking
            Initialize-NetIPSwitchLocalization -AppDir $AppDir
            Add-NetIPSwitchStaticAdsRoute -ControllerIP $IP -Credential $Credential -SelfSigned $SelfSigned -AppDir $AppDir
        } -ArgumentList $ControllerIP, $credentialInfo.Credential, $credentialInfo.SelfSigned, $State.AppDir
        try {
            $script:AdsTimer = New-Object System.Windows.Forms.Timer
            $script:AdsTimer.Interval = 250
            $script:AdsTimer.Add_Tick({
                if (-not $script:AdsJob) {
                    Close-NetIPSwitchAdsResources -Timer $script:AdsTimer -Job $null
                    $script:AdsTimer = $null
                    Set-UiBusy $false
                    return
                }
                if ($form.IsDisposed) {
                    Close-NetIPSwitchAdsResources -Timer $script:AdsTimer -Job $script:AdsJob
                    $script:AdsTimer = $null
                    $script:AdsJob = $null
                    return
                }
                $timedOut = $false
                if ($script:AdsJob.State -in @('NotStarted', 'Running')) {
                    if ($script:AdsStopwatch.Elapsed.TotalSeconds -lt 90) {
                        $script:NetIPSwitchStatusLabel.Text = (L 'ads.working') + ' (' + [int]$script:AdsStopwatch.Elapsed.TotalSeconds + 's)'
                        return
                    }
                    $timedOut = $true
                    Stop-Job -Job $script:AdsJob -ErrorAction SilentlyContinue
                }
                $script:AdsTimer.Stop()
                try {
                    if ($timedOut) {
                        Write-NetIPSwitchLog -State $State -Level 'WARN' -Message ('ADS 路由操作超时：状态未知；可能已经添加；重新执行时会先检查并复用完全匹配的路由。目标=' + $ControllerIP + '；已等待=90s')
                        Set-UiStatus (L 'ads.timeout_unknown_status')
                        [void][System.Windows.Forms.MessageBox]::Show(
                            (L 'ads.timeout_unknown_message' @($State.LogFile)),
                            (L 'ads.timeout_unknown_title'), 'OK', 'Warning')
                        return
                    }
                    if ($script:AdsJob.State -in @('Completed', 'Failed')) {
                        $route = Receive-Job -Job $script:AdsJob -ErrorAction Stop
                    } elseif ($script:AdsJob.State -eq 'Stopped') {
                        throw (L 'ads.timeout')
                    } else {
                        throw (L 'ads.error_status')
                    }
                    if ($route.State -eq 'Verified') {
                        $messageKey = $(if ($route.RouteReused) { 'ads.complete_message_reused' } else { 'ads.complete_message' })
                        Write-NetIPSwitchLog -State $State -Message ('ADS 静态路由已验证：' + $route.Name + '；NetId=' + $route.NetId + '；Security=' + $route.Security + '；IsSecure=' + $route.IsSecure + '；Reused=' + $route.RouteReused + '；Created=' + $route.RouteCreated + '；Verified=' + $route.RouteVerified)
                        Set-UiStatus (L 'ads.ready' @($route.Name, $route.NetId))
                        [void][System.Windows.Forms.MessageBox]::Show(
                            (L $messageKey @($route.Name, $route.NetId)),
                            (L 'ads.complete_title'), 'OK', 'Information')
                    } elseif ($route.State -eq 'VerificationFailed') {
                        $attempts = [int]$route.VerificationAttempts
                        $detail = [string]$route.Verification.Error
                        if (-not $detail -and $route.Verification.Results) { $detail = ($route.Verification.Results | ConvertTo-Json -Compress -Depth 3) }
                        Write-NetIPSwitchLog -State $State -Level 'WARN' -Message ('ADS 路由验证失败：' + $route.Name + '；NetId=' + $route.NetId + '；State=' + $route.State + '；Attempts=' + $attempts + '；Detail=' + $detail)
                        Set-UiStatus (L 'ads.verify_failed_status')
                        [void][System.Windows.Forms.MessageBox]::Show(
                            (L 'ads.verify_failed_message' @($route.Name, $route.NetId, $attempts, $State.LogFile)),
                            (L 'ads.verify_failed_title'), 'OK', 'Warning')
                    } else {
                        throw (L 'ads.error_status')
                    }
                } catch {
                    Write-NetIPSwitchLog -State $State -Level 'ERROR' -Message ('ADS 路由失败：' + $_.Exception.ToString() + [Environment]::NewLine + $_.InvocationInfo.PositionMessage + [Environment]::NewLine + $_.ScriptStackTrace)
                    [void][System.Windows.Forms.MessageBox]::Show((L 'ads.error_message' @($_.Exception.Message, $State.LogFile)), (L 'ads.error_title'), 'OK', 'Error')
                    Set-UiStatus (L 'ads.error_status')
                } finally {
                    Close-NetIPSwitchAdsResources -Timer $script:AdsTimer -Job $script:AdsJob
                    $script:AdsJob = $null
                    $script:AdsStopwatch.Stop()
                    $script:AdsTimer = $null
                    Set-UiBusy $false
                }
            })
            $script:AdsTimer.Start()
            return $true
        } catch {
            Close-NetIPSwitchAdsResources -Timer $script:AdsTimer -Job $script:AdsJob
            $script:AdsTimer = $null
            $script:AdsJob = $null
            Set-UiBusy $false
            Set-UiStatus (L 'ads.error_status')
            throw
        }
    }

    $btnAdvanced.Add_Click({
        $advanced.Visible = -not $advanced.Visible
        if ($advanced.Visible) {
            $form.ClientSize = New-Object System.Drawing.Size -ArgumentList @(560, 700)
            $btnAdvanced.Text = (L 'action.advanced_collapse')
        } else {
            $form.ClientSize = New-Object System.Drawing.Size -ArgumentList @(560, 360)
            $btnAdvanced.Text = (L 'action.advanced_expand')
        }
        $y = $form.ClientSize.Height - 82
        $btnAdvanced.Location = New-Object System.Drawing.Point -ArgumentList @(12, $y)
        $languageLabel.Location = New-Object System.Drawing.Point -ArgumentList @(166, ($y + 5))
        $cmbLanguage.Location = New-Object System.Drawing.Point -ArgumentList @(220, $y)
        $btnDiagnostics.Location = New-Object System.Drawing.Point -ArgumentList @(322, $y)
        $btnClose.Location = New-Object System.Drawing.Point -ArgumentList @(442, $y)
        $btnAdvanced.BringToFront()
        $languageLabel.BringToFront()
        $cmbLanguage.BringToFront()
        $btnDiagnostics.BringToFront()
        $btnClose.BringToFront()
        $workArea = [System.Windows.Forms.Screen]::FromHandle($form.Handle).WorkingArea
        $formLeft = [Math]::Max($workArea.Left, [Math]::Min($form.Left, $workArea.Right - $form.Width))
        $formTop = [Math]::Max($workArea.Top, [Math]::Min($form.Top, $workArea.Bottom - $form.Height))
        $form.Location = New-Object System.Drawing.Point -ArgumentList @($formLeft, $formTop)
    })

    $cmbAdapter.Add_SelectedIndexChanged({
        if (-not $script:SuppressAdapterSelection -and $cmbAdapter.SelectedItem) {
            Update-UiAdapterInfo -Item $cmbAdapter.SelectedItem
            Set-UiStatus (L 'status.current_adapter' @($cmbAdapter.SelectedItem.Name, $(if ($cmbAdapter.SelectedItem.Status -eq 'Up') { L 'status.connected' } else { L 'status.disconnected' })))
        }
    })
    $rbDhcp.Add_CheckedChanged({ Sync-UiInputs })
    $rbStatic.Add_CheckedChanged({ Sync-UiInputs })
    $cmbLanguage.Add_SelectedIndexChanged({
        if (-not $cmbLanguage.SelectedItem) { return }
        try {
            $language = Set-NetIPSwitchLanguage ([string]$cmbLanguage.SelectedItem.Code)
            $Config.language = $language
            Save-NetIPSwitchConfig -State $State -Config $Config
            Apply-UiLanguage
        } catch {
            Write-NetIPSwitchLog -State $State -Level 'ERROR' -Message ('Language save failed: ' + $_.Exception.ToString())
        }
    })
    $btnRefresh.Add_Click({ Reload-UiAdapters })
    $chkVirtual.Add_CheckedChanged({ Reload-UiAdapters -SelectMac ([string]$cmbAdapter.SelectedItem.Mac) })
    $btnClose.Add_Click({ $form.Close() })
    $btnDiagnostics.Add_Click({ Start-Process -FilePath 'explorer.exe' -ArgumentList ('"{0}"' -f $State.LogDirectory) })

    foreach ($preset in (Get-NetIPSwitchPresets -State $State)) {
        $button = New-Object System.Windows.Forms.Button
        $button.Text = [string]$preset.prefix
        $button.Size = New-Object System.Drawing.Size -ArgumentList @(112, 25)
        $button.Tag = $preset
        $button.Add_Click({
            $item = $this.Tag
            $rbStatic.Checked = $true
            $txtIP.Text = [string]$item.prefix
            $txtMask.Text = [string]$item.mask
            if ($item.gateway) { $txtGateway.Text = [string]$item.gateway }
            $txtIP.Focus()
            $txtIP.SelectionStart = $txtIP.Text.Length
        })
        [void]$presets.Controls.Add($button)
    }

    $btnNcpa.Add_Click({
        try { Start-Process 'explorer.exe' -ArgumentList 'shell:::{7007ACC7-3202-11D1-AAD2-00805FC1270E}' }
        catch { Start-Process 'control.exe' -ArgumentList 'ncpa.cpl' }
    })

    $btnRename.Add_Click({
        $selected = $cmbAdapter.SelectedItem
        if (-not $selected) { return }
        Add-Type -AssemblyName Microsoft.VisualBasic
        $name = [Microsoft.VisualBasic.Interaction]::InputBox((L 'adapter.rename_prompt'), (L 'adapter.rename_title'), [string]$selected.Name)
        if (-not $name -or $name.Trim() -eq $selected.Name) { return }
        try {
            Rename-NetAdapter -InputObject (Get-NetAdapter -InterfaceIndex ([int]$selected.Index) -ErrorAction Stop) -NewName $name.Trim() -ErrorAction Stop
            $Config.nicknames[(Normalize-Mac $selected.Mac)] = $name.Trim()
            Save-NetIPSwitchConfig -State $State -Config $Config
            Reload-UiAdapters -SelectMac ([string]$selected.Mac)
        } catch {
            Write-NetIPSwitchLog -State $State -Level 'ERROR' -Message ('网卡重命名失败：' + $_.Exception.ToString())
            [void][System.Windows.Forms.MessageBox]::Show((L 'error.rename_failed' @($_.Exception.Message)), (L 'error.title'), 'OK', 'Error')
        }
    })

    $btnApply.Add_Click({
        $selected = $cmbAdapter.SelectedItem
        if (-not $selected) { return }
        Set-UiBusy $true
        try {
            if ($rbDhcp.Checked) {
                if ([System.Windows.Forms.MessageBox]::Show((L 'confirm.dhcp' @($selected.Name)), (L 'confirm.network_title'), 'YesNo', 'Question') -ne 'Yes') { return }
                try {
                    Set-DhcpIPv4 -Index ([int]$selected.Index)
                    Save-UiSelection
                    Start-Sleep -Milliseconds 800
                    Update-UiAdapterInfo -Item $selected -Force
                    Set-UiStatus (L 'status.dhcp_done')
                } catch {
                    Write-NetIPSwitchLog -State $State -Level 'ERROR' -Message ('DHCP 切换失败：' + $_.Exception.ToString())
                    [void][System.Windows.Forms.MessageBox]::Show((L 'error.dhcp_failed' @($_.Exception.Message)), (L 'error.title'), 'OK', 'Error')
                }
            } else {
                [void](Invoke-UiStaticConfiguration -Selected $selected -IP $txtIP.Text.Trim() -Mask $txtMask.Text.Trim() -Gateway $txtGateway.Text.Trim() -Dns1 $txtDns1.Text.Trim() -Dns2 $txtDns2.Text.Trim())
            }
        } finally {
            Set-UiBusy $false
        }
    })

    $btnDiscover.Add_Click({
        $selected = $cmbAdapter.SelectedItem
        if (-not $selected) { [void][System.Windows.Forms.MessageBox]::Show((L 'hint.select_adapter'), (L 'hint.title')); return }
        $adsStarted = $false
        Set-UiBusy $true
        try {
            $progressHandler = {
                param($Stage, $Text)
                $script:NetIPSwitchStatusLabel.Text = $Text
                [System.Windows.Forms.Application]::DoEvents()
            }
            $result = Find-BeckhoffController -Adapter $selected -Config $Config -Progress $progressHandler
            foreach ($entry in $result.Diagnostics) { Write-NetIPSwitchLog -State $State -Message $entry }
            Update-DependencyStatus
            if ($result.Controllers.Count -eq 0) {
                $lblFound.Text = (L 'controller.not_found')
                $lblFound.ForeColor = [System.Drawing.Color]::DimGray
                $detail = ($result.Diagnostics -join [Environment]::NewLine)
                [void][System.Windows.Forms.MessageBox]::Show(
                    (L 'discovery.not_found_message' @($detail)),
                    (L 'discovery.not_found_title'), 'OK', 'Information')
                Set-UiStatus (L 'discovery.not_found_hint')
                return
            }
            $controller = $result.Controllers[0]
            if ($result.Controllers.Count -gt 1) {
                $items = @($result.Controllers | ForEach-Object {
                    [pscustomobject]@{ Text = ('{0}   MAC {1}   [{2}]' -f $_.IP, $_.Mac, $_.How); IP = $_.IP; Mac = $_.Mac; How = $_.How }
                })
                $controller = Show-NetIPSwitchSelectDialog -Items $items
                if (-not $controller) { Set-UiStatus (L 'status.controller_cancelled'); return }
            }
            $matched = Get-MatchedLocalIP -ControllerIP $controller.IP -LastOctet ([int]$Config.myLastOctet)
            if (-not $matched) { throw (L 'error.match_local_ip') }
            $Config.lastControllerIp = [string]$controller.IP
            $Config.lastControllerMac = [string]$controller.Mac
            Save-NetIPSwitchConfig -State $State -Config $Config
            $script:LastController = $controller
            $lblFound.Text = L 'discovery.controller_label' @($controller.IP, $controller.Mac, $controller.How)
            $lblFound.ForeColor = [System.Drawing.Color]::DarkGreen
            $applied = Invoke-UiStaticConfiguration -Selected $selected -IP $matched.IP -Mask $matched.Mask -Gateway '' -Dns1 '' -Dns2 '' -ControllerIP ([string]$controller.IP)
            if ($applied) { $adsStarted = [bool](Invoke-UiAdsRoute -ControllerIP ([string]$controller.IP)) }
        } catch {
            Write-NetIPSwitchLog -State $State -Level 'ERROR' -Message ('发现流程失败：' + $_.Exception.ToString() + [Environment]::NewLine + $_.InvocationInfo.PositionMessage + [Environment]::NewLine + $_.ScriptStackTrace)
            [void][System.Windows.Forms.MessageBox]::Show((L 'status.discovery_failed') + ': ' + $_.Exception.Message + [Environment]::NewLine + (L 'app.log_path' @($State.LogFile)), (L 'error.title'), 'OK', 'Error')
            Set-UiStatus (L 'status.discovery_failed')
        } finally {
            if (-not $adsStarted) { Set-UiBusy $false }
        }
    })

    $form.Add_FormClosing({
        Close-NetIPSwitchAdsResources -Timer $script:AdsTimer -Job $script:AdsJob
        $script:AdsTimer = $null
        $script:AdsJob = $null
    })
    Update-DependencyStatus
    $form.Add_Shown({ Reload-UiAdapters })
    [void]$form.ShowDialog()
    $form.Dispose()
}

function Show-NetIPSwitchCredentialDialog {
    param([string]$ControllerIP)
    $dialog = New-Object System.Windows.Forms.Form
    $dialog.Text = L 'credential.title'
    $dialog.StartPosition = 'CenterParent'
    $dialog.FormBorderStyle = 'FixedDialog'
    $dialog.MaximizeBox = $false
    $dialog.MinimizeBox = $false
    $dialog.ClientSize = New-Object System.Drawing.Size -ArgumentList @(410, 250)
    $dialog.Font = New-Object System.Drawing.Font -ArgumentList @('Microsoft YaHei UI', 9)

    $title = New-Object System.Windows.Forms.Label
    $title.Text = $ControllerIP
    $title.Location = New-Object System.Drawing.Point -ArgumentList @(14, 12)
    $title.Size = New-Object System.Drawing.Size -ArgumentList @(380, 22)
    $dialog.Controls.Add($title)
    $userLabel = New-Object System.Windows.Forms.Label
    $userLabel.Text = L 'credential.username'
    $userLabel.Location = New-Object System.Drawing.Point -ArgumentList @(14, 45)
    $userLabel.Size = New-Object System.Drawing.Size -ArgumentList @(90, 20)
    $dialog.Controls.Add($userLabel)
    $user = New-Object System.Windows.Forms.TextBox
    $user.Text = 'Administrator'
    $user.Location = New-Object System.Drawing.Point -ArgumentList @(108, 42)
    $user.Size = New-Object System.Drawing.Size -ArgumentList @(286, 24)
    $dialog.Controls.Add($user)
    $passwordLabel = New-Object System.Windows.Forms.Label
    $passwordLabel.Text = L 'credential.password'
    $passwordLabel.Location = New-Object System.Drawing.Point -ArgumentList @(14, 78)
    $passwordLabel.Size = New-Object System.Drawing.Size -ArgumentList @(90, 20)
    $dialog.Controls.Add($passwordLabel)
    $password = New-Object System.Windows.Forms.TextBox
    $password.UseSystemPasswordChar = $true
    $password.Location = New-Object System.Drawing.Point -ArgumentList @(108, 75)
    $password.Size = New-Object System.Drawing.Size -ArgumentList @(286, 24)
    $dialog.Controls.Add($password)
    $selfSigned = New-Object System.Windows.Forms.CheckBox
    $selfSigned.Text = L 'credential.selfsigned'
    $selfSigned.Checked = $false
    $selfSigned.Location = New-Object System.Drawing.Point -ArgumentList @(14, 110)
    $selfSigned.Size = New-Object System.Drawing.Size -ArgumentList @(380, 40)
    $dialog.Controls.Add($selfSigned)
    $note = New-Object System.Windows.Forms.Label
    $note.Text = L 'credential.note'
    $note.Location = New-Object System.Drawing.Point -ArgumentList @(14, 151)
    $note.Size = New-Object System.Drawing.Size -ArgumentList @(380, 36)
    $note.ForeColor = [System.Drawing.Color]::DimGray
    $dialog.Controls.Add($note)
    $ok = New-Object System.Windows.Forms.Button
    $ok.Text = L 'credential.ok'
    $ok.DialogResult = 'OK'
    $ok.Location = New-Object System.Drawing.Point -ArgumentList @(206, 202)
    $ok.Size = New-Object System.Drawing.Size -ArgumentList @(90, 30)
    $dialog.Controls.Add($ok)
    $cancel = New-Object System.Windows.Forms.Button
    $cancel.Text = L 'action.cancel'
    $cancel.DialogResult = 'Cancel'
    $cancel.Location = New-Object System.Drawing.Point -ArgumentList @(304, 202)
    $cancel.Size = New-Object System.Drawing.Size -ArgumentList @(90, 30)
    $dialog.Controls.Add($cancel)
    $dialog.AcceptButton = $ok
    $dialog.CancelButton = $cancel
    $result = $dialog.ShowDialog()
    if ($result -eq 'OK' -and -not $user.Text.Trim()) {
        [void][System.Windows.Forms.MessageBox]::Show((L 'credential.username_required'), (L 'input.error'))
        $result = 'Cancel'
    }
    $selected = $null
    if ($result -eq 'OK') {
        $selected = [pscustomobject]@{
            Credential = New-Object System.Management.Automation.PSCredential -ArgumentList @($user.Text.Trim(), (ConvertTo-SecureString $password.Text -AsPlainText -Force))
            SelfSigned = [bool]$selfSigned.Checked
        }
    }
    $dialog.Dispose()
    return $selected
}

function Show-NetIPSwitchSelectDialog {
    param([object[]]$Items)
    $dialog = New-Object System.Windows.Forms.Form
    $dialog.Text = (L 'discovery.select_title')
    $dialog.StartPosition = 'CenterParent'
    $dialog.FormBorderStyle = 'FixedDialog'
    $dialog.MaximizeBox = $false
    $dialog.MinimizeBox = $false
    $dialog.ClientSize = New-Object System.Drawing.Size -ArgumentList @(520, 240)
    $list = New-Object System.Windows.Forms.ListBox
    $list.Location = New-Object System.Drawing.Point -ArgumentList @(12, 12)
    $list.Size = New-Object System.Drawing.Size -ArgumentList @(496, 170)
    $list.DisplayMember = 'Text'
    foreach ($item in $Items) { [void]$list.Items.Add($item) }
    if ($list.Items.Count -gt 0) { $list.SelectedIndex = 0 }
    $dialog.Controls.Add($list)
    $ok = New-Object System.Windows.Forms.Button
    $ok.Text = (L 'action.connect')
    $ok.DialogResult = 'OK'
    $ok.Location = New-Object System.Drawing.Point -ArgumentList @(324, 196)
    $ok.Size = New-Object System.Drawing.Size -ArgumentList @(88, 30)
    $dialog.Controls.Add($ok)
    $cancel = New-Object System.Windows.Forms.Button
    $cancel.Text = (L 'action.cancel')
    $cancel.DialogResult = 'Cancel'
    $cancel.Location = New-Object System.Drawing.Point -ArgumentList @(420, 196)
    $cancel.Size = New-Object System.Drawing.Size -ArgumentList @(88, 30)
    $dialog.Controls.Add($cancel)
    $dialog.AcceptButton = $ok
    $dialog.CancelButton = $cancel
    $result = $dialog.ShowDialog()
    $selected = $list.SelectedItem
    $dialog.Dispose()
    if ($result -eq 'OK') { return $selected }
    return $null
}
