# NetIPSwitch 2.2.0 验收清单

## 1. 构建与自动化

- [x] Windows PowerShell 5.1：`tests/SelfTest.ps1` 全部通过，退出码 0。（2026-12-17，38/38）
- [x] PowerShell 7：同一自测全部通过，退出码 0。（2026-12-17，38/38）
- [x] `-IncludeLive` 能枚举真实网卡，并报告本机 tshark/Npcap 状态。
- [x] `build.ps1` 验证全部 PowerShell 源码为 UTF-8 BOM、语法错误为 0。
- [x] Wireshark 安装包签名有效且签名者为 Wireshark Foundation。
- [x] 只生成并分发 `dist/NetIPSwitch-Setup-2.2.0.exe`（111,123,767 bytes；SHA256 `434A0CE015FC379479AE18D992FC0E08935150E00507CD90E56EEDEBEDB0D722`），无需同目录 Wireshark。
- [x] 2026-12-17 构建 2.2.0 通过：ISCC 压缩 555 个文件，包含修复后的 `NetIPSwitch.Ads.psm1`、`NetIPSwitch.Network.psm1`、`NetIPSwitch.Discovery.psm1`、`MainForm.ps1`、中英文语言文件、更新后的 `README.txt` 和 `vendor\TcXaeMgmt\7.0.270`（含 `net462\TwinCAT.Management.dll`、`net462\System.Buffers.dll`）；安装器 Pascal 编译通过。
- [ ] 2.2.0 安装包在干净 Windows 10/11 x64 VM 实机安装尚未执行。
- [x] 默认资源不包含本机 tshark 路径、真实网卡 MAC 或历史控制器地址。
- [x] 新控制器图标已复看 16/24/32/48/64/128/256 px，Setup.exe 提取图标与源图一致。

## 2. 干净 Windows 10/11 x64 VM

- [ ] 只复制一个 Setup.exe 即可开始安装，中文向导无乱码。
- [ ] SmartScreen 和 UAC 文案与 README.txt 一致。
- [ ] 无 Wireshark/Npcap 时自动运行内嵌官方向导。
- [ ] 取消 Wireshark 或未安装 Npcap 时，应用安装中止，不显示成功完成页。
- [ ] 完成组件安装后重新运行 Setup，可以完成应用安装。
- [ ] 桌面只显示“倍福控制器连接工具”新快捷方式，旧 NetIPSwitch 快捷方式被清理。
- [ ] 启动无持续控制台窗口，UAC 后主界面中文正常。
- [ ] 默认只显示主流程；点击展开后高级面板完整，再点击可收起，反复三次均正常。

## 3. 真实网卡与倍福控制器

- [x] 初始只有 WLAN 时插入有线网卡，点击“刷新”后自动选择已连接有线网卡。（本机实测：以太网 2）
- [x] 状态栏同步显示当前有线网卡，不保留“无已连接的有线网卡”旧文字。
- [ ] ARP 缓存命中时能返回正确控制器 IP/MAC。
- [ ] ARP 缓存为空时，Ping 网段扫描及广播探测能运行且不修改其他网卡。
- [ ] 前三阶段未命中时进入第四阶段，界面明确显示 30 秒倒计时提示语义。
- [ ] 第四阶段实际等待 30 秒；提示期间插拔网线或重启控制器可被动识别 OUI 000105。
- [ ] tshark 正常输出 `Capturing on ...` 不会被误报为启动失败。
- [ ] TC2 发出 NBNS Registration 广播时，能从 `ip.src` 读取 169.254 地址，源 MAC 非 00:01:05 时不误报。
- [ ] 单台控制器显示发现方式，自动计算同网段本机地址并避开控制器地址。
- [ ] 多台控制器时选择目标后才应用地址。
- [ ] 确认框包含网卡、本机旧地址、新地址和掩码；取消时不改配置。
- [ ] 应用后 `ipconfig` 与界面一致，Ping 或 TwinCAT 连通验证符合实际结果。
- [x] Ping 诊断：`LocalIP` 同网段等待（最多约 2 秒）、默认 5 次重试与 `timeout/unreachable/send_failed/no_reply` 分类；失败状态栏只显示翻译文案，原始异常写 WARN 日志。（2026-12-11，自动化 38/38）
- [x] 开发机真实控制器 Ping 成功（`Reason=ok`、`Attempts=1`、`Status=Success`）；不可达地址分类为 `timeout`（`Attempts=5`、`Status=TimedOut`），界面文案“请求超时”。（2026-12-11，实机只读）
- [ ] 静态地址应用失败时恢复原手动地址/网关，原 DHCP 网卡恢复 DHCP。
- [ ] DHCP 切换只 release/renew 目标网卡，不影响 Wi-Fi/VPN。
- [ ] 手动设置区可反复展开/收起，静态 IP、DHCP、DNS、预设和虚拟网卡功能可用。

## 4. 已有依赖、升级与卸载

- [ ] 已装 tshark/Npcap 的电脑跳过 Wireshark 向导。
- [ ] Wireshark 位于非系统盘时仍能自动定位 tshark。
- [x] 安装器与主程序读取 Wireshark 卸载注册表 `HKLM32`/`HKLM64` 的 `InstallLocation`；模拟含中文与空格的自定义目录可定位 `tshark.exe`；主程序显式配置优先、默认配置 `tsharkPath` 为空。
- [x] 已注册 Wireshark 但依赖不完整时，安装器在 `ExtractTemporaryFile`/`Exec` 前 Yes/No 确认，拒绝则中止；完整就绪直接跳过，不提示卸载新版。
- [x] 缺失组件提示区分缺 tshark、缺 Npcap、两者；Npcap 已存在时不再要求勾选 Install Npcap，并带退出码辅助诊断。
- [ ] 故障机（Wireshark 5.0.0、自定义中文+空格路径、Npcap 1.89）实机安装复测尚未执行。
- [ ] 从 1.0.0 覆盖升级时，旧安装目录配置迁移到 ProgramData，历史偏好保留。
- [ ] 已有 ProgramData 配置时不会被旧配置覆盖。
- [ ] 2.0.0 再次覆盖升级保留配置、日志和预设。
- [ ] 卸载删除程序和快捷方式，保留 `%ProgramData%\NetIPSwitch`。
- [ ] 重新安装后沿用保留配置。

## 5. 中英文界面

- [x] 中英文 JSON 键集合一致，源码中使用的翻译键全部存在。
- [x] 语言偏好可保存并在下次启动恢复；空偏好跟随 Windows UI 语言。
- [x] 英文主界面真实渲染，网卡状态在切换后立即变为英文。
- [ ] 反复切换三次，不重启、不丢失选中网卡、手动输入、展开状态或发现结果。
- [ ] 100%、125%、150% DPI 下按钮和标签无截断。
- [ ] 控制器选择、ADS 凭据、确认框、错误消息和倒计时均有正确中英文。
- [ ] 安装向导保持中文，不混入未翻译的 Inno Setup 页面。

## 6. 静态 ADS 路由

- [x] 模拟模块验证定向发现、`Name/NetId/IPOrHostName` 参数、SelfSigned 开关和 `Test-AdsRoute -Quiet` 布尔验证；结果区分 `Verified` / `VerificationFailed`。（2026-12-11，38/38）
- [x] 本机路由查询 fail-closed：non-terminating/terminating 查询失败均停止流程，`AddCalls=0`。
- [x] 多条完全匹配、仅部分匹配或 `IsSecure` 冲突均判定冲突且不 Add；复用/添加返回实际 `Security/IsSecure/SelfSigned`。
- [x] `RouteCreated` 仅在本次 Add 成功时为 true；复用时 false、`RouteReused=true`；Verified 弹窗区分添加与复用。
- [x] `Test-AdsRoute` 测试替身强制 `-Quiet`；未传 Quiet 返回真实 PingResult 形状，测试断言 `NonQuietCalls=0`。
- [x] 验证失败返回 `VerificationFailed`、`RouteCreated=true`、`RouteVerified=false`；Add 仅 1 次，验证最多 3 次且不重复 Add。
- [x] 定向发现最多 3 次；Add 认证/通用异常立即失败且只调用 1 次；已有 `Name+Address+NetId` 完全匹配时复用，冲突明确失败且不修改或删除现有路由。
- [x] 开发机真实路由复用：`State=Verified`、`RouteCreated=false`、`RouteReused=true`、`RouteVerified=true`、`SelfSigned=false`、`IsSecure=false`、`Security=TC2Unencrypted`、`VerificationAttempts=1`、无 Add 阶段；`Test-AdsRoute -Quiet=True`。（2026-12-11，实机只读）
- [x] UI 将 `Verified` 与 `VerificationFailed` 分支分离，验证失败使用 Warning；Ads 启动后 Busy 由 AdsTimer 释放，不提前解除；90 秒超时使用 Unknown 状态与 Warning。
- [x] 资源清理 helper 行为验证：停止/释放 Timer、停止/移除真实 Job、空参数不抛错；Timer tick 处理空 Job 与已释放窗体。
- [x] ADS 测试在测试作用域 mock `Get-Service`/`Get-Process`，无 TcSysSrv 环境可运行；缺少 Router 时仅失败提示且 `AddCalls=0`。
- [ ] 未安装 TcXaeMgmt 时核心网络流程不受影响，并显示明确依赖提示。
- [ ] TC3 使用 SelfSigned 添加静态双向路由，名称和真实 AMS Net ID 返回正确。
- [x] TC2 兼容认证可添加路由；界面明确适用于隔离调试网络。（2026-12-11 11:29:21，SelfSigned=False，Security=TC2Unencrypted）
- [x] 开发机真实控制器（TC2 兼容认证；名称/IP/NetId 不记录）：应用日志 `Verified=True`，路由 `Access=Configured`、`IsOnlineNow=True`。
- [x] 独立 `Test-AdsRoute` 复核：`CommandResult=Ok`，`Latency=27.4ms`，`Method=AdsGetState`，无异常。
- [ ] 错误密码、控制器离线、路由已存在和验证失败均有可操作提示。
- [ ] 配置和日志中不出现用户名密码内容；日志只记录路由名称、NetId 和验证结果。
- [ ] 添加并验证后可用 TwinCAT 实际访问目标控制器；本次仅验证 `Test-AdsRoute`/`AdsGetState`，TwinCAT XAE 客户端未单独复测。

## 7. 完成条件

真实控制器连通和 30 秒被动嗅探必须实测。2026-12-11 已完成真实控制器静态 ADS 路由验收；2.2.0 仍需完成安装包实机安装、语言切换三次、DPI、升级/卸载及错误路径等未勾选项。未完成的项目保持未勾选；发布不改变这些验收状态。

当前结论（2026-12-17）：真实控制器静态 ADS 路由已在开发机验收通过，真实路由复用验证为 `Verified` 且未触发 Add；ADS 验证失败状态、冲突与重试路径已由自动化覆盖；Ping 诊断已加固并完成实机只读验证；安装器/主程序的 Wireshark 注册表路径检测与降级确认已由自动化与模拟测试覆盖，故障机（Wireshark 5.0.0、自定义中文+空格路径）实机安装仍待执行；`dist/NetIPSwitch-Setup-2.2.0.exe` 已构建；未完成验收项保持未勾选，不因发布而视为通过。
