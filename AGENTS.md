# NetIPSwitch 项目约定

## 目标

交付 `NetIPSwitch-Setup-2.2.0.exe`，帮助 Windows 10/11 x64 用户发现倍福控制器、配置本机 IPv4、验证连通，并通过 TcXaeMgmt 添加静态双向 ADS 路由。应用支持中英文即时切换。内部项目名保持 NetIPSwitch。

## 结构

- `src/Launcher.cs`：内嵌图标的原生启动器，编译为 `NetIPSwitch.exe`。
- `src/NetIPSwitch.ps1`：应用入口、提权和启动。
- `src/modules/`：通用、网卡、发现、ADS 路由四个 PowerShell 模块。
- `src/ui/MainForm.ps1`：WinForms 界面、语言切换与事件。
- `assets/`：默认配置、预设、图标及中英文语言资源。
- `tests/SelfTest.ps1`：无第三方框架的自测，失败返回非零。
- `installer.iss`、`build.ps1`：Inno Setup 单文件安装包构建。
- `vendor/`：本地构建输入；EXE 不纳入 Git。

## 核心约束

- 兼容 Windows PowerShell 5.1；含中文的 `.ps1`/`.psm1` 必须保存为 UTF-8 BOM。
- 保留 ARP 缓存、Ping 扫描、广播探测、tshark ARP/NBNS 嗅探顺序及静态 IP 失败回滚；NBNS 用于 TC2，仍按 Beckhoff OUI 过滤。
- tshark 与 Npcap 必须在安装后可用；缺失时运行官方 Wireshark 图形安装器，失败则中止安装。
- tshark 路径检测顺序：显式配置（有效时最高）→ Wireshark 卸载注册表 `InstallLocation`（HKLM32/WOW6432Node 后 HKLM64）→ LocalAppData/固定目录/PATH；不得硬编码本机路径。
- 已注册 Wireshark 但依赖不完整时，安装器必须先 Yes/No 确认再运行内嵌向导；完整则直接跳过；缺失提示区分 tshark/Npcap/两者，Npcap 已存在时不得要求勾选 Install Npcap。
- 配置和日志写入 `%ProgramData%\NetIPSwitch`，源码不得带入本机路径或真实设备历史。
- UI 默认突出“发现并连接”，手动网络设置折叠保留。
- ADS 范围仅限静态双向路由与验证，不读取控制器变量或程序；不做自动更新，不绕过 SmartScreen/UAC。
- 目标客户已安装 TwinCAT XAR/XAE；2.2.0 不捆绑 XAR/XAE 或 TcpIpRouter，缺少 Router 只提示，网络功能继续可用。
- ADS 结果状态为 `Verified` / `VerificationFailed`；`VerificationFailed` 必须保留 `RouteCreated=true`、`RouteVerified=false`，只重试验证，不重复 `Add-AdsRoute`。
- ADS 路由查询必须 fail-closed：一次 `Get-AdsRoute -ErrorAction Stop` 取本机已注册路由；查询失败禁止 Add。
- 只有 `Name+Address+NetId` 完全匹配才复用；多条/部分匹配或 `IsSecure` 不一致必须冲突；`RouteCreated` 仅在本次 Add 成功时为 true，复用为 false 且 `RouteReused=true`。
- 90 秒超时标记为状态未知，不写普通 timeout；下次执行先 fail-closed 查询并精确复用。
- ADS 路由发现使用定向 `Get-AdsRoute -All -Address <IP> -Force`，不得回退到广播扫描；`NetId` 跨 `Start-Job` 边界时按字符串传递，不得强制转换为反序列化类型。
- ADS 凭据不得写入配置或日志；界面文案使用 `assets/lang` 中的固定键，不新增散落的中文硬编码。

## 命令

```bat
powershell -NoProfile -ExecutionPolicy Bypass -File tests\SelfTest.ps1
pwsh -NoProfile -ExecutionPolicy Bypass -File tests\SelfTest.ps1
powershell -NoProfile -ExecutionPolicy Bypass -File build.ps1
```

## 版本管理

主分支为 `main`，公开远端为 `https://github.com/Liminot/NetIPSwitch`。版本使用 Git 标签管理；历史标签保留，版本号与标签只增不减，不重用已发布版本。构建产物和大型工具二进制不进入源码历史。公开历史已移除原始 `config.json` 中的真实设备与本机状态。

## 当前状态

2026-12-09：稳定版本为 `v2.0.0`；当前分支 `feature/static-ads-route`。2.1.0 正在加入中英文即时切换和静态双向 ADS 路由；自动化结果与实机验收状态以 `ACCEPTANCE.md` 为准。

2026-12-11：开发机真实控制器（TC2 兼容认证）静态 ADS 路由已验收（Access=Configured、IsOnlineNow=True、TC2Unencrypted；独立 Test-AdsRoute Ok/27.4ms；名称/IP/NetId 不记录）；Windows PowerShell 5.1 与 pwsh 自测均 38/38；`dist/NetIPSwitch-Setup-2.1.0.exe` 已构建（111,115,140 bytes，SHA256 249D6E731B2B7DCE875BF554090FE21D992CFF27706E5C8F31898410AA4E8AFC）。功能分支 `feature/static-ads-route` 已提交并推送（尚未发布）；干净 Windows 10/11 x64 VM 实机安装、升级/卸载验收仍待完成。

2026-12-11：ADS 可靠性收尾：`Test-AdsRoute` 改用 `-Quiet` 布尔结果；新增 `Verified` / `VerificationFailed` 状态，发现/验证各最多 3 次、Add 仅 1 次；`VerificationFailed` 保留 `RouteCreated=true`、`RouteVerified=false`，只重试验证。已有同名+同地址+同 NetId 路由复用，冲突不修改/删除；UI 验证失败用 Warning，Busy 由 AdsTimer 释放。自动化 38/38；开发机真实路由复用 `State=Verified`、`RouteReused=True`、`VerificationAttempts=1`、无 Add。本轮未提交。

2026-12-11：ADS 复查修复：本机查询 fail-closed、精确/多条/安全冲突、`RouteCreated` 语义、可测试资源清理、90 秒超时 Unknown；`Test-AdsRoute` 替身强制 `-Quiet`。自动化 38/38；实机复用 `State=Verified`、`RouteCreated=false`、`RouteReused=true`、`Security=TC2Unencrypted`、`IsSecure=false`、无 Add。本轮未提交。

2026-12-11：Ping 诊断加固：`Test-ControllerConnection` 支持 `LocalIP` 同网段等待（最多约 2 秒）、默认 5 次重试和 `timeout/unreachable/send_failed/no_reply` 分类；状态栏只显示翻译文案，原始异常写 WARN 日志。自动化 38/38；开发机真实控制器 Ping 成功，不可达地址分类为 `timeout`。本轮 Ping 修改未提交。

2026-12-17：Wireshark 依赖检测修复：安装器/主程序读取 HKLM32/HKLM64 `InstallLocation`，主程序 Configured 优先、默认配置 `tsharkPath` 为空；已注册但不完整时安装器先 Yes/No 确认，缺失提示区分 tshark/Npcap/两者；自动化 38/38；故障机（Wireshark 5.0.0、自定义中文+空格路径、Npcap 1.89）实机安装复测仍待执行。本轮未提交。

2026-12-17：NetIPSwitch 2.2.0 构建完成：`dist/NetIPSwitch-Setup-2.2.0.exe`（111,123,767 bytes，SHA256 434A0CE015FC379479AE18D992FC0E08935150E00507CD90E56EEDEBEDB0D722）；Windows PowerShell 5.1 与 pwsh 自测均 38/38；故障机交互安装、完整干净 VM 矩阵、TC3 SelfSigned 等验收项仍未完成，发布不改变未勾选验收状态。

2026-12-17：`v2.2.0` 已正式发布，Release 为 <https://github.com/Liminot/NetIPSwitch/releases/tag/v2.2.0>；发布合并提交 `9a707dc11b9db212e9e1d941aceb7dd550a86b42`，标签注释对象 `56a5d6bbb9f1b67a5aed757d3609ef82bfb328c5`，标签目标为发布合并提交。Release 安装包名称、大小与 SHA256 已同本地 `dist/NetIPSwitch-Setup-2.2.0.exe` 核对一致。

2026-12-18：当前 `main` 测试数据中的真实网卡 MAC、早期 TC2 示例 IP/MAC 及派生 AMS Net ID 已替换为虚构值；按用户确认保留公开 Git 历史、现有标签和 Release，不重写提交哈希。本次仅修改测试与项目记录，应用和安装包内容不变。
