# NetIPSwitch 1.0.0 安装包验收清单

> 逐项勾选。除「构建机」一节外，均在**干净虚拟机**中执行。
> 建议快照：装好系统后先打一个快照，便于反复测试安装/升级/卸载。

## 0. 构建机验证（出包前）

- [ ] 已手动运行 `vendor\innosetup-6.7.4.exe` 安装 Inno Setup 6（仅构建机需要）。
- [ ] `vendor\` 内含官方 Wireshark x64 安装包（`Wireshark-4.6.10-x64.exe`，约 93 MB），
      `Get-AuthenticodeSignature` 状态为 Valid。
- [ ] 运行 `pwsh -NoProfile -ExecutionPolicy Bypass -File build.ps1` 成功，
      `dist\` 生成 `NetIPSwitch-Setup-1.0.0.exe` + Wireshark 安装包（双文件交付集）。
- [ ] **installer.iss 待编译验证**：本机未装 Inno Setup，iss 语法已按 Inno 6 规范编写，
      需要构建机首次 `build.ps1` 编译通过后方可视为最终验证。
- [ ] `NetIPSwitch.ps1` 为 UTF-8 带 BOM；PS 5.1 与 pwsh 7 `Parser::ParseFile` 均 0 错误（已验证）。

## 1. 干净 VM（Win10/11 x64，无 pwsh7、无 Wireshark，桥接网卡）

准备：确认 `where pwsh` 无结果、`C:\Program Files\Wireshark` 不存在、无 Npcap 服务。
把 `dist\` 的两个文件拷到 VM 同一目录。

### 1.1 安装与中文显示
- [ ] 双击 setup，SmartScreen 出现时按「更多信息 → 仍要运行」可继续。
- [ ] UAC 弹窗点「是」后进入**中文向导**，无乱码。
- [ ] 默认安装路径为 `C:\Program Files\NetIPSwitch`。
- [ ] 安装完成后目录内含 ps1/bat/vbs/README.txt/config.json/presets.json。
- [ ] 用记事本打开安装目录的 `README.txt`，中文正常无乱码。

### 1.2 缺 Wireshark 的提示
- [ ] 完成页文字提示「未检测到 Wireshark / Npcap，被动嗅探暂不可用」。
- [ ] 完成页出现「立即安装 Wireshark」复选项（因同目录存在 Wireshark 安装包）。
- [ ] 勾选后能启动同目录的 Wireshark 安装程序。
- [ ] 反向测试：把 Wireshark 安装包移走再装一次 → 完成页**仅文字提示**，无复选项。

### 1.3 启动与提权（5.1 路径）
- [ ] 双击桌面「NetIPSwitch」快捷方式：**UAC 之前无控制台黑窗口闪现**（隐藏包装器生效）。
- [ ] UAC 点「是」后工具主界面正常打开（此时仅有系统自带 PowerShell 5.1）。
- [ ] 界面所有中文（网卡名、按钮、提示）无乱码 —— 验证 5.1 按 BOM 正确解析 ps1。
- [ ] 网卡列表能正确枚举桥接网卡。

### 1.4 ARP / Ping 扫描（无 Wireshark 也可用）
- [ ] 选中桥接网卡，点「发现控制器」，ARP/Ping 扫描能运行并返回结果（或正确提示未发现）。
- [ ] 手动改 IP：填 IP/掩码/网关并应用，`ipconfig` 确认本机 IPv4 已变更。
- [ ] 预设网段（169.254 / 192.168）切换正常。

### 1.5 装 Wireshark + Npcap 后被动嗅探
- [ ] 运行 Wireshark 安装包，**勾选 Install Npcap**；装驱动时网卡短暂断开后恢复（正常）。
- [ ] 重开 NetIPSwitch，被动嗅探发现可用，能按 OUI 00:01:05 识别倍福设备。
- [ ] `config.json` 的 `tsharkPath` 为空时仍能自动探测到 `C:\Program Files\Wireshark\tshark.exe`。

## 2. 已装 Wireshark 的工程师电脑（检测跳过）

- [ ] 在已装 Wireshark + Npcap 的机器上运行 setup：完成页提示「嗅探发现可用」，
      **不出现**「立即安装 Wireshark」复选项（检测命中即跳过）。
- [ ] 工具被动嗅探直接可用。

## 3. 覆盖升级保留配置

- [ ] 先正常使用一次，修改网卡昵称 / 预设，使 `config.json`、`presets.json` 产生用户数据。
- [ ] 记录两文件内容（或哈希）。
- [ ] 再次运行 setup（同 AppId 原地升级）完成。
- [ ] 升级后 `config.json`、`presets.json` 内容与升级前**一致**（用户数据保留）。
- [ ] 程序文件（ps1/bat/vbs）被刷新为新版本。

## 4. 卸载干净、保留配置

- [ ] 通过「设置 → 应用」或控制面板卸载 NetIPSwitch。
- [ ] 卸载后程序文件（ps1/bat/vbs/README.txt）与桌面快捷方式被删除。
- [ ] `config.json`、`presets.json` **仍保留**在安装目录。
- [ ] 卸载后无残留启动项；重装后配置可继续生效。

## 5. 已知行为说明（核心未改动，验收时知悉即可）

- 工具自带「桌面快捷方式自愈」逻辑：安装版快捷方式位于公共桌面
  （`{autodesktop}` 在管理员安装模式下解析为所有用户桌面）。工具运行时会在
  **当前用户桌面**检查同名快捷方式，若不存在可能额外自建一个直连 PowerShell 的
  快捷方式（属便携版既有行为，核心未改）。请优先使用安装生成的公共桌面快捷方式。
- UAC 提权后由系统 PowerShell 宿主承载界面，提权后的宿主控制台窗口为工具既有行为，
  与隐藏包装器无关；隐藏包装器消除的是**提权前**的黑窗口闪现。