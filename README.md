# NetIPSwitch — 倍福控制器现场 IP 工具

一键改本机 IPv4，并自动发现同网段的 Beckhoff 控制器（OUI `00:01:05`）。

## 便携使用（U 盘）

把整个文件夹拷到 U 盘即可，无安装步骤：

| 文件 | 作用 |
|------|------|
| `NetIPSwitch.bat` | 启动入口（优先 PowerShell 7） |
| `NetIPSwitch.ps1` | 主程序 |
| `Install-Shortcut.bat` | 在当前用户桌面创建快捷方式（自动绑定本目录） |
| `presets.json` | 常用网段预设 |
| `config.json` | 本机状态/偏好（可随 U 盘带走） |

**桌面快捷方式**

程序启动时会自检：桌面上的 `NetIPSwitch.lnk` 不存在、或它指向的 pwsh 已经失效（PowerShell 升级换目录）时，自动重建一个。
不想要这个行为，在 `config.json` 里加 `"autoShortcut": false`。

**性能**

- 网卡清单与 IP/掩码/网关/DNS 一次性全量取（直查 CIM 类），按 `ifIndex` 建快照；
  切换网卡只是查字典，不再每次去打 WMI。
- 相比逐项 `Get-Net*`（本机冷启动每个模块 2 秒以上），首次加载从 ~8 秒降到 ~1.5 秒，切换网卡从 ~4.5 秒降到 1 毫秒内。
- 「显示虚拟网卡」仍走官方 `Get-NetAdapter`（含 WAN Miniport 等隐藏适配器），首次勾选会慢 2~3 秒。

**依赖**

- Windows 10/11，运行时需**管理员**（改 IP / 部分发现功能）
- 可选：Wireshark 的 `tshark.exe`（嗅探发现）。查找顺序：
  1. `config.json` 里的 `tsharkPath`（若路径仍存在）
  2. 本目录 / `Tools\` / `Wireshark\` 下的 `tshark.exe`
  3. 宿主机 `C:\Program Files\Wireshark\` 或 PATH

**典型流程**

1. 双击 `NetIPSwitch.bat`（或桌面快捷方式），允许 UAC
2. 选中接 PLC 的有线网卡
3. 点「发现控制器」→ 确认后自动填入同网段本机 IP 并应用
4. 打开 TwinCAT / 浏览器连控制器

找不到设备时：插拔网线或给控制器上电（制造 link-up），再点一次「发现控制器」。根治办法是在 TwinCAT 里给控制器配固定 IP，不要依赖 169.254。

## 自测

```bat
powershell -NoProfile -ExecutionPolicy Bypass -File NetIPSwitch.ps1 -SelfTest
```

不需要管理员；用于检查网卡枚举、OUI、tshark 接口匹配等。
