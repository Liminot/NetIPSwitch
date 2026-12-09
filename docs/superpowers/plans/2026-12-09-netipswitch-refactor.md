# NetIPSwitch Refactor Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** 将 NetIPSwitch 重构为模块化 PowerShell 应用，并构建内嵌 Wireshark/Npcap 的单文件安装包。

**Architecture:** 唯一入口加载 Common、Network、Discovery 和 MainForm。发现与网卡逻辑通过明确对象交互，UI 只负责交互；配置和日志进入 ProgramData；Inno Setup 在应用安装前强制验证嗅探依赖。

**Tech Stack:** Windows PowerShell 5.1、PowerShell 7、WinForms、CIM、Windows NetTCPIP、tshark、Inno Setup 6、本地 Git。

## Global Constraints

- 中文 PowerShell 文件使用 UTF-8 BOM，兼容 PowerShell 5.1。
- 保留现有四阶段发现和静态 IP 失败回滚。
- 默认界面为“主流程 + 高级折叠”，显示名称“倍福控制器连接工具”。
- 配置不写源码目录；默认资源不得包含真实 MAC、IP 或本机 tshark 路径。
- 只交付一个 Setup.exe；Npcap 使用 Wireshark 官方向导，不静默安装。
- 只使用本地 Git；大型二进制、构建产物和日志不进入仓库。

---

### Task 1: 基线、清理与项目文档

**Files:** `.gitignore`、`AGENTS.md`、`docs/superpowers/specs/2026-12-09-single-setup-refactor-design.md`

- [ ] 初始化 main，提交当前源码并创建 `v1.0.0-baseline`。
- [ ] 删除 `build-artifacts/`、`build.log`、下载分片、续传脚本和重复 EXE。
- [ ] 记录项目结构、约束和构建命令。
- [ ] 提交：`docs: record single-setup refactor design`。

### Task 2: 通用模块与可执行自测

**Files:** `src/modules/NetIPSwitch.Common.psm1`、`assets/config.default.json`、`assets/presets.default.json`、`tests/SelfTest.ps1`

**Interfaces:** `Normalize-Mac`、`Test-ValidIP`、`Test-ValidMask`、`Convert-PrefixToMask`、`Convert-MaskToPrefix`、`Get-MatchedLocalIP`、`Initialize-NetIPSwitchState`、`Get-NetIPSwitchConfig`、`Save-NetIPSwitchConfig`、`Write-NetIPSwitchLog`。

- [ ] 先写 IP/掩码/MAC、地址推算、默认配置净化和损坏 JSON 测试；在缺少模块时运行并确认失败。
- [ ] 迁移纯函数，配置目录固定为 `%ProgramData%\NetIPSwitch`，旧 `{app}` 配置仅在目标不存在时复制。
- [ ] 保存 JSON 使用同目录临时文件后替换；失败抛出异常并写日志。
- [ ] 在 5.1/7 运行 `tests/SelfTest.ps1`，全部断言通过且失败时退出码非零。
- [ ] 提交：`refactor: extract common state and validation module`。

### Task 3: 网卡与发现模块

**Files:** `src/modules/NetIPSwitch.Network.psm1`、`src/modules/NetIPSwitch.Discovery.psm1`、`tests/SelfTest.ps1`

**Interfaces:** Network 提供 `Get-AdapterList`、`Get-AdapterInfo`、`Select-PreferredAdapter`、`Set-StaticIPv4`、`Set-DhcpIPv4`、`Test-ControllerConnection`。Discovery 提供 `Find-TsharkPath`、`Test-NpcapAvailable`、`Find-BeckhoffController -Adapter -Config -Progress <scriptblock>`。

- [ ] 添加 OUI、ARP 行解析、MAC 去重和首选网卡 fixture 测试，确认新接口缺失时失败。
- [ ] 原样迁移 CIM 快照、静态/DHCP 应用和回滚；所有命令保留 InterfaceIndex 和 SourceIP 限定。
- [ ] 将四阶段编排移入 `Find-BeckhoffController`，返回 `Controllers`、`Diagnostics`；进度回调接收阶段编号和中文状态。
- [ ] 对 tshark 不存在、无接口和超时返回诊断，不把进程失败当作“无设备”。
- [ ] 运行双运行时自测和本机只读网卡/tshark 检测。
- [ ] 提交：`refactor: separate network and controller discovery`。

### Task 4: 唯一入口与折叠主界面

**Files:** `src/NetIPSwitch.ps1`、`src/ui/MainForm.ps1`

**Interfaces:** 入口支持 `-SelfTest` 并调用测试；`Show-NetIPSwitchMainForm` 使用模块接口，无网络实现。

- [ ] 入口导入模块、处理 UAC 并传递 `-WindowStyle Hidden`；移除 BAT/VBS、快捷方式自愈和 PWSh7 强制切换。
- [ ] 主界面显示网卡、摘要、主按钮和状态；高级区默认折叠，展开后保留全部手动功能。
- [ ] 主按钮统一调用发现、选择、确认、应用和 Ping；操作期间禁用冲突按钮，finally 恢复。
- [ ] 添加“诊断信息”打开日志目录；所有错误显示网卡/目标地址和日志路径。
- [ ] 对入口和 UI 做双运行时语法检查；启动本机界面验证布局与交互。
- [ ] 提交：`feat: streamline controller connection workflow`。

### Task 5: 单文件安装器与可重复构建

**Files:** `installer.iss`、`build.ps1`

- [ ] 保留 AppId，版本 2.0.0，打包 src/assets/README.txt；快捷方式直接调用入口。
- [ ] Wireshark 使用 `{tmp}`/`dontcopy` 内嵌，`PrepareToInstall` 中 `ExtractTemporaryFile`、`Exec` 等待并重新检测；失败返回非空错误文本。
- [ ] 语言文件直接引用 vendor；构建检查其存在及 Wireshark 签名 Valid。
- [ ] 删除旧外部 Wireshark `[Run]`、双文件复制和源码 BOM 修改逻辑。
- [ ] 运行 `powershell -NoProfile -ExecutionPolicy Bypass -File build.ps1`，得到 `dist/NetIPSwitch-Setup-2.0.0.exe`。
- [ ] 提交：`build: embed Wireshark into single setup`。

### Task 6: 文档、验收与发布状态

**Files:** `README.md`、`README.txt`、`ACCEPTANCE.md`、`安装器计划.md`、`AGENTS.md`

- [ ] 用户说明只保留一个安装包、SmartScreen/UAC、Npcap 向导和一键连接。
- [ ] 开发文档记录模块接口、双运行时测试、构建和本地 Git 流程。
- [ ] 验收覆盖干净 VM、依赖取消中止、真实控制器、回滚、升级、卸载和非系统盘 tshark。
- [ ] 检查 `git status`、无新临时文件、双运行时测试和构建通过。
- [ ] 提交文档与修复；完整实机验收后创建 `v2.0.0`，否则明确保留未验收项，不提前打发布标签。
