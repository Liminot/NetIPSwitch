# NetIPSwitch 项目约定

## 目标

交付 `NetIPSwitch-Setup-2.1.0.exe`，帮助 Windows 10/11 x64 用户发现倍福控制器、配置本机 IPv4、验证连通，并通过 TcXaeMgmt 添加静态双向 ADS 路由。应用支持中英文即时切换。内部项目名保持 NetIPSwitch。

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
- 配置和日志写入 `%ProgramData%\NetIPSwitch`，源码不得带入本机路径或真实设备历史。
- UI 默认突出“发现并连接”，手动网络设置折叠保留。
- ADS 范围仅限静态双向路由与验证，不读取控制器变量或程序；不做自动更新，不绕过 SmartScreen/UAC。
- ADS 路由发现使用定向 `Get-AdsRoute -All -Address <IP> -Force`，不得回退到广播扫描；`NetId` 跨 `Start-Job` 边界时按字符串传递，不得强制转换为反序列化类型。
- ADS 凭据不得写入配置或日志；界面文案使用 `assets/lang` 中的固定键，不新增散落的中文硬编码。

## 命令

```bat
powershell -NoProfile -ExecutionPolicy Bypass -File tests\SelfTest.ps1
pwsh -NoProfile -ExecutionPolicy Bypass -File tests\SelfTest.ps1
powershell -NoProfile -ExecutionPolicy Bypass -File build.ps1
```

## 版本管理

主分支为 `main`，公开远端为 `https://github.com/Liminot/NetIPSwitch`。版本使用 Git 标签管理；`v2.0.0` 在新机器实际使用验收后创建。构建产物和大型工具二进制不进入源码历史。公开历史已移除原始 `config.json` 中的真实设备与本机状态。

## 当前状态

2026-12-09：稳定版本为 `v2.0.0`；当前分支 `feature/static-ads-route`。2.1.0 正在加入中英文即时切换和静态双向 ADS 路由；自动化结果与实机验收状态以 `ACCEPTANCE.md` 为准。

2026-12-11：开发机真实控制器（TC2 兼容认证）静态 ADS 路由已验收（Access=Configured、IsOnlineNow=True、TC2Unencrypted；独立 Test-AdsRoute Ok/27.4ms；名称/IP/NetId 不记录）；Windows PowerShell 5.1 与 pwsh 自测均 13/13；`dist/NetIPSwitch-Setup-2.1.0.exe` 已构建（111,116,855 bytes，SHA256 82117B1095BA3693536CD050F2DB7B6096998D0B6940B0EB72CFB15D9A2FFBD7）。功能分支 `feature/static-ads-route` 已提交并推送（尚未发布）；干净 Windows 10/11 x64 VM 实机安装、升级/卸载验收仍待完成。
