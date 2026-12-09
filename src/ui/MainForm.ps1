function Show-NetIPSwitchMainForm {
    param($State, $Config)

    Add-Type -AssemblyName System.Windows.Forms
    Add-Type -AssemblyName System.Drawing
    [System.Windows.Forms.Application]::EnableVisualStyles()

    $form = New-Object System.Windows.Forms.Form
    $form.Text = '倍福控制器连接工具'
    $form.Icon = New-Object System.Drawing.Icon -ArgumentList @((Join-Path $State.AppDir 'assets\NetIPSwitch.ico'))
    $form.Font = New-Object System.Drawing.Font -ArgumentList @('Microsoft YaHei UI', 9)
    $form.StartPosition = 'CenterScreen'
    $form.FormBorderStyle = 'FixedDialog'
    $form.MaximizeBox = $false
    $form.MinimizeBox = $false
    $form.ClientSize = New-Object System.Drawing.Size -ArgumentList @(560, 360)

    $main = New-Object System.Windows.Forms.GroupBox
    $main.Text = '控制器连接'
    $main.Location = New-Object System.Drawing.Point -ArgumentList @(12, 10)
    $main.Size = New-Object System.Drawing.Size -ArgumentList @(536, 230)
    $form.Controls.Add($main)

    $label = New-Object System.Windows.Forms.Label
    $label.Text = '连接网卡'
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
    $btnRefresh.Text = '刷新'
    $btnRefresh.Location = New-Object System.Drawing.Point -ArgumentList @(438, 19)
    $btnRefresh.Size = New-Object System.Drawing.Size -ArgumentList @(80, 28)
    $main.Controls.Add($btnRefresh)

    $lblDesc = New-Object System.Windows.Forms.Label
    $lblDesc.Location = New-Object System.Drawing.Point -ArgumentList @(14, 55)
    $lblDesc.Size = New-Object System.Drawing.Size -ArgumentList @(504, 20)
    $lblDesc.ForeColor = [System.Drawing.Color]::DimGray
    $main.Controls.Add($lblDesc)

    $lblCurrent = New-Object System.Windows.Forms.Label
    $lblCurrent.Text = '本机地址：读取中…'
    $lblCurrent.Location = New-Object System.Drawing.Point -ArgumentList @(14, 84)
    $lblCurrent.Size = New-Object System.Drawing.Size -ArgumentList @(504, 20)
    $main.Controls.Add($lblCurrent)

    $lblFound = New-Object System.Windows.Forms.Label
    $lblFound.Text = '控制器：未发现'
    $lblFound.Location = New-Object System.Drawing.Point -ArgumentList @(14, 112)
    $lblFound.Size = New-Object System.Drawing.Size -ArgumentList @(504, 38)
    $main.Controls.Add($lblFound)

    $lblDependency = New-Object System.Windows.Forms.Label
    $lblDependency.Location = New-Object System.Drawing.Point -ArgumentList @(14, 151)
    $lblDependency.Size = New-Object System.Drawing.Size -ArgumentList @(504, 20)
    $main.Controls.Add($lblDependency)

    $btnDiscover = New-Object System.Windows.Forms.Button
    $btnDiscover.Text = '发现并连接'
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
    $chkVirtual.Text = '显示虚拟网卡'
    $chkVirtual.Location = New-Object System.Drawing.Point -ArgumentList @(10, 8)
    $chkVirtual.Size = New-Object System.Drawing.Size -ArgumentList @(125, 22)
    $advanced.Controls.Add($chkVirtual)

    $chkRemember = New-Object System.Windows.Forms.CheckBox
    $chkRemember.Text = '记住这张网卡'
    $chkRemember.Checked = $true
    $chkRemember.Location = New-Object System.Drawing.Point -ArgumentList @(145, 8)
    $chkRemember.Size = New-Object System.Drawing.Size -ArgumentList @(130, 22)
    $advanced.Controls.Add($chkRemember)

    $btnRename = New-Object System.Windows.Forms.Button
    $btnRename.Text = '重命名网卡…'
    $btnRename.Location = New-Object System.Drawing.Point -ArgumentList @(400, 5)
    $btnRename.Size = New-Object System.Drawing.Size -ArgumentList @(120, 27)
    $advanced.Controls.Add($btnRename)

    $presetLabel = New-Object System.Windows.Forms.Label
    $presetLabel.Text = '常用网段'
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
    $rbDhcp.Text = '自动获得 IP 地址 (DHCP)'
    $rbDhcp.Location = New-Object System.Drawing.Point -ArgumentList @(10, 123)
    $rbDhcp.Size = New-Object System.Drawing.Size -ArgumentList @(240, 22)
    $advanced.Controls.Add($rbDhcp)

    $rbStatic = New-Object System.Windows.Forms.RadioButton
    $rbStatic.Text = '手动指定以下地址'
    $rbStatic.Checked = $true
    $rbStatic.Location = New-Object System.Drawing.Point -ArgumentList @(10, 149)
    $rbStatic.Size = New-Object System.Drawing.Size -ArgumentList @(240, 22)
    $advanced.Controls.Add($rbStatic)

    function New-UiField {
        param([string]$Text, [int]$X, [int]$Y, [int]$Width)
        $fieldLabel = New-Object System.Windows.Forms.Label
        $fieldLabel.Text = $Text
        $fieldLabel.Location = New-Object System.Drawing.Point -ArgumentList @($X, ($Y + 3))
        $fieldLabel.Size = New-Object System.Drawing.Size -ArgumentList @(70, 20)
        $advanced.Controls.Add($fieldLabel)
        $textBox = New-Object System.Windows.Forms.TextBox
        $textBox.Location = New-Object System.Drawing.Point -ArgumentList @(($X + 72), $Y)
        $textBox.Size = New-Object System.Drawing.Size -ArgumentList @($Width, 23)
        $advanced.Controls.Add($textBox)
        return $textBox
    }

    $txtIP = New-UiField -Text 'IP 地址' -X 10 -Y 180 -Width 150
    $txtMask = New-UiField -Text '子网掩码' -X 10 -Y 211 -Width 150
    $txtGateway = New-UiField -Text '默认网关' -X 10 -Y 242 -Width 150
    $txtDns1 = New-UiField -Text '首选 DNS' -X 280 -Y 180 -Width 100
    $txtDns2 = New-UiField -Text '备用 DNS' -X 280 -Y 211 -Width 100

    $note = New-Object System.Windows.Forms.Label
    $note.Text = '网关与 DNS 可留空'
    $note.ForeColor = [System.Drawing.Color]::DimGray
    $note.Location = New-Object System.Drawing.Point -ArgumentList @(280, 244)
    $note.Size = New-Object System.Drawing.Size -ArgumentList @(220, 20)
    $advanced.Controls.Add($note)

    $btnApply = New-Object System.Windows.Forms.Button
    $btnApply.Text = '应用网络设置'
    $btnApply.Location = New-Object System.Drawing.Point -ArgumentList @(10, 281)
    $btnApply.Size = New-Object System.Drawing.Size -ArgumentList @(130, 30)
    $advanced.Controls.Add($btnApply)

    $btnNcpa = New-Object System.Windows.Forms.Button
    $btnNcpa.Text = '打开网络连接'
    $btnNcpa.Location = New-Object System.Drawing.Point -ArgumentList @(150, 281)
    $btnNcpa.Size = New-Object System.Drawing.Size -ArgumentList @(130, 30)
    $advanced.Controls.Add($btnNcpa)

    $btnAdvanced = New-Object System.Windows.Forms.Button
    $btnAdvanced.Text = '手动网络设置 ▾'
    $btnAdvanced.Location = New-Object System.Drawing.Point -ArgumentList @(12, 250)
    $btnAdvanced.Size = New-Object System.Drawing.Size -ArgumentList @(150, 28)
    $form.Controls.Add($btnAdvanced)

    $btnDiagnostics = New-Object System.Windows.Forms.Button
    $btnDiagnostics.Text = '诊断信息'
    $btnDiagnostics.Location = New-Object System.Drawing.Point -ArgumentList @(322, 250)
    $btnDiagnostics.Size = New-Object System.Drawing.Size -ArgumentList @(110, 28)
    $form.Controls.Add($btnDiagnostics)

    $btnClose = New-Object System.Windows.Forms.Button
    $btnClose.Text = '退出'
    $btnClose.Location = New-Object System.Drawing.Point -ArgumentList @(442, 250)
    $btnClose.Size = New-Object System.Drawing.Size -ArgumentList @(106, 28)
    $form.Controls.Add($btnClose)

    $statusStrip = New-Object System.Windows.Forms.StatusStrip
    $lblStatus = New-Object System.Windows.Forms.ToolStripStatusLabel
    $lblStatus.Text = '就绪'
    $lblStatus.Spring = $true
    $lblStatus.TextAlign = 'MiddleLeft'
    [void]$statusStrip.Items.Add($lblStatus)
    $statusStrip.SizingGrip = $false
    $form.Controls.Add($statusStrip)
    $script:NetIPSwitchStatusLabel = $lblStatus

    $script:SuppressAdapterSelection = $false

    function Set-UiStatus {
        param([string]$Text)
        $script:NetIPSwitchStatusLabel.Text = $Text
        [System.Windows.Forms.Application]::DoEvents()
    }

    function Update-DependencyStatus {
        $dependency = Get-NetIPSwitchDependencyStatus -Configured ([string]$Config.tsharkPath)
        if ($dependency.TsharkPath) { $Config.tsharkPath = $dependency.TsharkPath }
        $lblDependency.Text = '嗅探组件：' + $dependency.Message
        $lblDependency.ForeColor = $(if ($dependency.Ready) { [System.Drawing.Color]::DarkGreen } else { [System.Drawing.Color]::Firebrick })
    }

    function Sync-UiInputs {
        $enabled = $rbStatic.Checked
        foreach ($control in @($txtIP, $txtMask, $txtGateway, $txtDns1, $txtDns2)) { $control.Enabled = $enabled }
    }

    function Update-UiAdapterInfo {
        param($Item, [switch]$Force)
        if (-not $Item) { return }
        $info = Get-AdapterInfo -Index ([int]$Item.Index) -Force:$Force
        $lblDesc.Text = [string]$info.Desc + '  |  ' + [string]$info.Mac
        $lblCurrent.Text = '本机地址：' + $info.IP + $(if ($info.Mask) { ' / ' + $info.Mask } else { '' }) + '  |  ' + $info.Dhcp
        $txtIP.Text = $(if ($info.IP -ne '(无)') { $info.IP } else { '' })
        $txtMask.Text = $info.Mask
        $txtGateway.Text = $info.Gateway
        $dns = @()
        if ($info.DNS) { $dns = @($info.DNS -split ',' | ForEach-Object { $_.Trim() } | Where-Object { $_ }) }
        $txtDns1.Text = $(if ($dns.Count -gt 0) { $dns[0] } else { '' })
        $txtDns2.Text = $(if ($dns.Count -gt 1) { $dns[1] } else { '' })
        if ($info.Dhcp -like '自动*') { $rbDhcp.Checked = $true } else { $rbStatic.Checked = $true }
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
                Set-UiStatus '未检测到网卡，请展开手动网络设置并勾选“显示虚拟网卡”'
                return
            }
            $target = $null
            $reason = ''
            if ($SelectMac) {
                $normalized = Normalize-Mac $SelectMac
                $target = @($cards | Where-Object { (Normalize-Mac $_.Mac) -eq $normalized } | Select-Object -First 1)[0]
                if ($target) { $reason = '当前网卡：' + $target.Name + '（' + $(if ($target.Status -eq 'Up') { '已连接' } else { '已断开' }) + '）' }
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
        if (-not (Test-ValidIP $IP)) { [void][System.Windows.Forms.MessageBox]::Show('IP 地址格式不正确。', '输入错误'); return $false }
        if (-not (Test-ValidMask $Mask)) { [void][System.Windows.Forms.MessageBox]::Show('子网掩码不正确。', '输入错误'); return $false }
        foreach ($value in @($Gateway, $Dns1, $Dns2)) {
            if ($value -and -not (Test-ValidIP $value)) { [void][System.Windows.Forms.MessageBox]::Show('网关或 DNS 地址格式不正确：' + $value, '输入错误'); return $false }
        }
        $old = Get-AdapterInfo -Index ([int]$Selected.Index)
        $message = '网卡：' + $Selected.Name + [Environment]::NewLine +
            '当前地址：' + $old.IP + [Environment]::NewLine +
            '新地址：' + $IP + ' / ' + $Mask + [Environment]::NewLine +
            '网关：' + $(if ($Gateway) { $Gateway } else { '(空)' }) + [Environment]::NewLine + [Environment]::NewLine + '是否应用？'
        if ([System.Windows.Forms.MessageBox]::Show($message, '确认网络修改', 'YesNo', 'Question') -ne 'Yes') {
            Set-UiStatus '已取消'
            return $false
        }
        try {
            Set-UiStatus ('正在把 ' + $Selected.Name + ' 设置为 ' + $IP + '…')
            Set-StaticIPv4 -Index ([int]$Selected.Index) -IP $IP -Mask $Mask -Gateway $Gateway -Dns1 $Dns1 -Dns2 $Dns2
            Save-UiSelection
            Start-Sleep -Milliseconds 500
            Update-UiAdapterInfo -Item $Selected -Force
            Write-NetIPSwitchLog -State $State -Message ('静态地址已应用：' + $Selected.Name + ' = ' + $IP + '/' + $Mask)
            if ($ControllerIP) {
                $ping = Test-ControllerConnection -IPAddress $ControllerIP
                if ($ping.Success) {
                    Set-UiStatus ('完成：本机 ' + $IP + '，控制器 ' + $ControllerIP + ' 可达')
                } else {
                    Set-UiStatus ('地址已应用；控制器 Ping 未响应（' + $ping.Status + '），可继续用 TwinCAT 验证')
                }
            } else {
                Set-UiStatus ('完成：' + $Selected.Name + ' = ' + $IP)
            }
            return $true
        } catch {
            Write-NetIPSwitchLog -State $State -Level 'ERROR' -Message ('地址应用失败：' + $_.Exception.ToString())
            [void][System.Windows.Forms.MessageBox]::Show('应用失败：' + $_.Exception.Message + [Environment]::NewLine + '已尝试恢复原配置。日志：' + $State.LogFile, '错误', 'OK', 'Error')
            Set-UiStatus '应用失败，已尝试恢复原配置'
            Update-UiAdapterInfo -Item $Selected -Force
            return $false
        }
    }

    $btnAdvanced.Add_Click({
        $advanced.Visible = -not $advanced.Visible
        if ($advanced.Visible) {
            $form.ClientSize = New-Object System.Drawing.Size -ArgumentList @(560, 700)
            $btnAdvanced.Text = '收起手动网络设置 ▴'
        } else {
            $form.ClientSize = New-Object System.Drawing.Size -ArgumentList @(560, 360)
            $btnAdvanced.Text = '手动网络设置 ▾'
        }
        $y = $form.ClientSize.Height - 82
        $btnAdvanced.Location = New-Object System.Drawing.Point -ArgumentList @(12, $y)
        $btnDiagnostics.Location = New-Object System.Drawing.Point -ArgumentList @(322, $y)
        $btnClose.Location = New-Object System.Drawing.Point -ArgumentList @(442, $y)
        $btnAdvanced.BringToFront()
        $btnDiagnostics.BringToFront()
        $btnClose.BringToFront()
    })

    $cmbAdapter.Add_SelectedIndexChanged({
        if (-not $script:SuppressAdapterSelection -and $cmbAdapter.SelectedItem) {
            Update-UiAdapterInfo -Item $cmbAdapter.SelectedItem
            Set-UiStatus ('当前网卡：' + $cmbAdapter.SelectedItem.Name + '（' + $(if ($cmbAdapter.SelectedItem.Status -eq 'Up') { '已连接' } else { '已断开' }) + '）')
        }
    })
    $rbDhcp.Add_CheckedChanged({ Sync-UiInputs })
    $rbStatic.Add_CheckedChanged({ Sync-UiInputs })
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
        $name = [Microsoft.VisualBasic.Interaction]::InputBox('为网卡设置固定名称，例如 PLC调试口。', '重命名网卡', [string]$selected.Name)
        if (-not $name -or $name.Trim() -eq $selected.Name) { return }
        try {
            Rename-NetAdapter -InputObject (Get-NetAdapter -InterfaceIndex ([int]$selected.Index) -ErrorAction Stop) -NewName $name.Trim() -ErrorAction Stop
            $Config.nicknames[(Normalize-Mac $selected.Mac)] = $name.Trim()
            Save-NetIPSwitchConfig -State $State -Config $Config
            Reload-UiAdapters -SelectMac ([string]$selected.Mac)
        } catch {
            Write-NetIPSwitchLog -State $State -Level 'ERROR' -Message ('网卡重命名失败：' + $_.Exception.ToString())
            [void][System.Windows.Forms.MessageBox]::Show('重命名失败：' + $_.Exception.Message, '错误', 'OK', 'Error')
        }
    })

    $btnApply.Add_Click({
        $selected = $cmbAdapter.SelectedItem
        if (-not $selected) { return }
        Set-UiBusy $true
        try {
            if ($rbDhcp.Checked) {
                if ([System.Windows.Forms.MessageBox]::Show('将把「' + $selected.Name + '」切换为 DHCP，是否继续？', '确认网络修改', 'YesNo', 'Question') -ne 'Yes') { return }
                try {
                    Set-DhcpIPv4 -Index ([int]$selected.Index)
                    Save-UiSelection
                    Start-Sleep -Milliseconds 800
                    Update-UiAdapterInfo -Item $selected -Force
                    Set-UiStatus '已切换为 DHCP'
                } catch {
                    Write-NetIPSwitchLog -State $State -Level 'ERROR' -Message ('DHCP 切换失败：' + $_.Exception.ToString())
                    [void][System.Windows.Forms.MessageBox]::Show('DHCP 切换失败：' + $_.Exception.Message, '错误', 'OK', 'Error')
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
        if (-not $selected) { [void][System.Windows.Forms.MessageBox]::Show('请先选择连接控制器的网卡。', '提示'); return }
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
                $lblFound.Text = '控制器：未发现'
                $lblFound.ForeColor = [System.Drawing.Color]::DimGray
                $detail = ($result.Diagnostics -join [Environment]::NewLine)
                [void][System.Windows.Forms.MessageBox]::Show(
                    '未发现倍福控制器。请确认网线、网卡和控制器电源，并在嗅探阶段插拔网线或重启控制器。' + [Environment]::NewLine + [Environment]::NewLine + $detail,
                    '未发现设备', 'OK', 'Information')
                Set-UiStatus '未发现控制器；可展开手动网络设置先配置 169.254 地址'
                return
            }
            $controller = $result.Controllers[0]
            if ($result.Controllers.Count -gt 1) {
                $items = @($result.Controllers | ForEach-Object {
                    [pscustomobject]@{ Text = ('{0}   MAC {1}   [{2}]' -f $_.IP, $_.Mac, $_.How); IP = $_.IP; Mac = $_.Mac; How = $_.How }
                })
                $controller = Show-NetIPSwitchSelectDialog -Items $items
                if (-not $controller) { Set-UiStatus '已取消选择控制器'; return }
            }
            $matched = Get-MatchedLocalIP -ControllerIP $controller.IP -LastOctet ([int]$Config.myLastOctet)
            if (-not $matched) { throw '无法根据控制器地址推算本机地址。' }
            $Config.lastControllerIp = [string]$controller.IP
            $Config.lastControllerMac = [string]$controller.Mac
            Save-NetIPSwitchConfig -State $State -Config $Config
            $lblFound.Text = '控制器：' + $controller.IP + '  |  ' + $controller.Mac + '  |  ' + $controller.How
            $lblFound.ForeColor = [System.Drawing.Color]::DarkGreen
            [void](Invoke-UiStaticConfiguration -Selected $selected -IP $matched.IP -Mask $matched.Mask -Gateway '' -Dns1 '' -Dns2 '' -ControllerIP ([string]$controller.IP))
        } catch {
            Write-NetIPSwitchLog -State $State -Level 'ERROR' -Message ('发现流程失败：' + $_.Exception.ToString() + [Environment]::NewLine + $_.InvocationInfo.PositionMessage + [Environment]::NewLine + $_.ScriptStackTrace)
            [void][System.Windows.Forms.MessageBox]::Show('发现流程失败：' + $_.Exception.Message + [Environment]::NewLine + '日志：' + $State.LogFile, '错误', 'OK', 'Error')
            Set-UiStatus '发现流程失败'
        } finally {
            Set-UiBusy $false
        }
    })

    Update-DependencyStatus
    $form.Add_Shown({ Reload-UiAdapters })
    [void]$form.ShowDialog()
    $form.Dispose()
}

function Show-NetIPSwitchSelectDialog {
    param([object[]]$Items)
    $dialog = New-Object System.Windows.Forms.Form
    $dialog.Text = '选择要连接的控制器'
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
    $ok.Text = '连接'
    $ok.DialogResult = 'OK'
    $ok.Location = New-Object System.Drawing.Point -ArgumentList @(324, 196)
    $ok.Size = New-Object System.Drawing.Size -ArgumentList @(88, 30)
    $dialog.Controls.Add($ok)
    $cancel = New-Object System.Windows.Forms.Button
    $cancel.Text = '取消'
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
