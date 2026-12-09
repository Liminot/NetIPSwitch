# NetIPSwitch 项目约定

## 目标

交付一个 `NetIPSwitch-Setup-2.0.0.exe`，帮助 Windows 10/11 x64 用户发现倍福控制器、配置本机 IPv4 并验证连通。用户可见名称为“倍福控制器连接工具”，内部项目名保持 NetIPSwitch。

## 结构

- `src/Launcher.cs`：内嵌图标的原生启动器，编译为 `NetIPSwitch.exe`。
- `src/NetIPSwitch.ps1`：应用入口、提权和启动。
- `src/modules/`：通用、网卡、发现三个 PowerShell 模块。
- `src/ui/MainForm.ps1`：WinForms 界面与事件。
- `assets/`：不含个人状态的默认配置与预设。
- `tests/SelfTest.ps1`：无第三方框架的自测，失败返回非零。
- `installer.iss`、`build.ps1`：Inno Setup 单文件安装包构建。
- `vendor/`：本地构建输入；EXE 不纳入 Git。

## 核心约束

- 兼容 Windows PowerShell 5.1；含中文的 `.ps1`/`.psm1` 必须保存为 UTF-8 BOM。
- 保留 ARP 缓存、Ping 扫描、广播探测、tshark ARP/NBNS 嗅探顺序及静态 IP 失败回滚；NBNS 用于 TC2，仍按 Beckhoff OUI 过滤。
- tshark 与 Npcap 必须在安装后可用；缺失时运行官方 Wireshark 图形安装器，失败则中止安装。
- 配置和日志写入 `%ProgramData%\NetIPSwitch`，源码不得带入本机路径或真实设备历史。
- UI 默认突出“发现并连接”，手动网络设置折叠保留。
- 不扩展到 ADS/TwinCAT 内部数据读取，不做自动更新，不绕过 SmartScreen/UAC。

## 命令

```bat
powershell -NoProfile -ExecutionPolicy Bypass -File tests\SelfTest.ps1
pwsh -NoProfile -ExecutionPolicy Bypass -File tests\SelfTest.ps1
powershell -NoProfile -ExecutionPolicy Bypass -File build.ps1
```

## 版本管理

主分支为 `main`，公开远端为 `https://github.com/Liminot/NetIPSwitch`。版本使用 Git 标签管理；`v2.0.0` 在新机器实际使用验收后创建。构建产物和大型工具二进制不进入源码历史。公开历史已移除原始 `config.json` 中的真实设备与本机状态。

## 当前状态

2026-12-09：基线 `b1e4045`；当前分支 `refactor/single-file-delivery`。模块、折叠界面、单文件安装器、有线刷新、30 秒 ARP/NBNS 嗅探已实现；NBNS 支持 TC2。抽象 CX 控制器图标已应用到 Setup、窗口、卸载项和快捷方式。最终实机验收状态以 `ACCEPTANCE.md` 为准。
