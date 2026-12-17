# NetIPSwitch

“倍福控制器连接工具”的开发与构建仓库。目标平台为 Windows 10/11 x64，运行时使用 Windows PowerShell 5.1，无需安装 PowerShell 7。

## 用户交付

当前开发版本输出 `dist/NetIPSwitch-Setup-2.2.0.exe`。安装包内嵌经过签名验证的官方 Wireshark 安装器，并私有内置 TcXaeMgmt 7.0.270；不捆绑 TwinCAT XAR/XAE 或 TcpIpRouter，目标机需已有 TwinCAT 3 Router/TcSysSrv。安装器与主程序读取 Wireshark 卸载注册表的 `InstallLocation`（HKLM32/HKLM64），支持自定义目录及含中文或空格的路径；已有 Wireshark 但组件不完整时先确认，避免无提示降级。缺少 tshark/Npcap 时，安装阶段必须完成官方图形向导，否则应用安装中止。

2.1.0 增加应用内中英文即时切换，以及通过倍福官方 `TcXaeMgmt` 添加并验证静态双向 ADS 路由。2.2.0 完成 ADS 可靠性收尾、Ping 可读诊断和 Wireshark 注册表自定义路径/降级确认。语言偏好保存在 ProgramData；ADS 凭据只保存在内存中，不写配置或日志。

## 源码结构

- `src/Launcher.cs`：内嵌图标的原生启动器；桌面快捷方式指向编译后的 `NetIPSwitch.exe`。
- `src/NetIPSwitch.ps1`：应用入口、管理员提权和模块加载。
- `src/modules/NetIPSwitch.Common.psm1`：IP/MAC、配置迁移、预设、原子保存与日志。
- `src/modules/NetIPSwitch.Network.psm1`：CIM 网卡快照、有线优先选择、静态地址/DHCP、回滚和 Ping。
- `src/modules/NetIPSwitch.Discovery.psm1`：ARP 缓存、网段扫描、广播、30 秒 tshark ARP/NBNS 嗅探和统一发现接口。NBNS 支持 TC2 的链路本地广播；`Find-TsharkPath` 按配置、Wireshark 卸载注册表 `InstallLocation`（HKLM32/HKLM64）、LocalAppData、固定目录、PATH 顺序检测。
- `src/modules/NetIPSwitch.Ads.psm1`：TcXaeMgmt 检测、静态双向路由和 Test-AdsRoute 验证。
- `src/ui/MainForm.ps1`：主流程界面；手动网络设置默认折叠，支持中英文即时切换。
- `assets/lang/`：键名一致的 `zh-CN.json` 与 `en-US.json`。
- `assets/`：无本机路径和设备历史的默认资源；`NetIPSwitch.png`/`NetIPSwitch.ico` 为抽象 CX 系列控制器与绿色链路图标，ICO 含 16–256 px 七种尺寸。
- `tests/SelfTest.ps1`：无第三方框架的回归测试。

ADS 路由使用 fail-closed 本机查询、`Name+Address+NetId` 精确复用和仅验证重试；验证失败返回 `VerificationFailed`，不重复 Add。90 秒超时标记为状态未知，下次执行先查询并复用完全匹配的路由。

用户状态位于 `%ProgramData%\NetIPSwitch`，日志位于其 `logs` 子目录。旧安装目录配置只在目标配置不存在时迁移。

## 自测

```bat
powershell -NoProfile -ExecutionPolicy Bypass -File tests\SelfTest.ps1
pwsh -NoProfile -ExecutionPolicy Bypass -File tests\SelfTest.ps1
```

追加 `-IncludeLive` 可执行本机只读网卡枚举和 tshark/Npcap 检测。失败返回非零退出码。含中文的 PowerShell 文件必须为 UTF-8 BOM。

## 构建

构建输入：

- `tools/InnoSetup6/ISCC.exe`，或系统安装的 Inno Setup 6；
- Windows 自带的 .NET Framework 4.x C# 编译器，用于生成带图标的启动器；
- `vendor/ChineseSimplified.isl`；
- `vendor/Wireshark-*-x64.exe`，必须具有 Wireshark Foundation 的有效 Authenticode 签名；
- `vendor/TcXaeMgmt/7.0.270/`，来自倍福官方 TcXaeMgmt 7.0.270 NuGet 包，构建时验证 `TwinCAT.Management.dll` 签名；该二进制输入与 Wireshark 一样保留本地，不进入 Git。

```bat
powershell -NoProfile -ExecutionPolicy Bypass -File build.ps1
```

构建只编译并验证，不修改源码编码。输出为 `dist/NetIPSwitch-Setup-2.2.0.exe`，不会再生成双文件交付集。

## 验收与版本

按 `ACCEPTANCE.md` 完成干净 VM、依赖取消、真实控制器、升级/卸载和回滚验收。2026-12-11 已在开发机完成真实控制器（TC2 兼容认证）静态 ADS 路由验收（`Access=Configured`、`IsOnlineNow=True`，独立 `Test-AdsRoute` Ok/27.4ms；Windows PowerShell 5.1 与 pwsh 自测均 38/38）；2.2.0 安装包已构建，干净 Windows 10/11 x64 VM 实机安装仍待验收；Wireshark 自定义路径/降级确认已由自动化与模拟测试覆盖，故障机实机安装仍待验收。主分支为 `main`，公开仓库为 <https://github.com/Liminot/NetIPSwitch>；发布版本使用 Git 标签管理，构建产物不进入源码历史。

设计见 `docs/superpowers/specs/2026-12-09-single-setup-refactor-design.md`，实施步骤见 `docs/superpowers/plans/2026-12-09-netipswitch-refactor.md`。
