# 1.8-dev 验证记录 / Verification

[开发预览](PREVIEW_1.8.md) · [构建说明](BUILD.md) · [English](#english)

2026-12-27 记录。游戏基线为 Steam v2.1.2，开发标识为 `overtime-1.8-dev`，安装器为 `1.8.0`，MPML 为 `1.8.0-dev`。当前稳定下载仍是 [1.7](https://github.com/DarkJadeStone/MachineParty-Overtime/releases/tag/v1.7)。

### 已验证的场景

| 场景 | 本地结果 |
| --- | --- |
| 从公开补丁重建 | 76 份差异补丁逐一应用，重建脚本与零售版隔离测试使用的源码逐字节一致。 |
| 中途加入 | 两名玩家进入 DVD Roomba，第三人在说明页关闭后才完成报到。前两端正常开局，第三端没有进入本局或占用分数栏。等待端此前产生的 53 条运行时错误降至 0。 |
| 准备与断线 | Godot 4.5.2 和 4.8 分别通过四端 100 项、八端 140 项本机回环检查，覆盖掉线重算和下一次说明页接纳。 |
| 安装与还原 | 在原版 PCK 副本上安装、检查状态并卸载。还原后 SHA-256 与安装前相同。安装器与 MPML 的 76 份脚本清单一致。 |
| Windows 安装器 | 从公开候选源码运行 58 项核心、6 项图形界面及 1 项命令行检查，全部通过。 |

本地共通过 20 套回归。表中包括部分分项和补充检查，计数有重叠。零售版隔离进程覆盖启动、本地八席、双端开局和三端迟到。退出时仍有少量资源清理诊断。联机测试使用本机回环，手柄输入为模拟输入。

### 可以自行复核的内容

Windows 下可在仓库根目录运行下方命令。安装器测试使用临时文件，无需游戏包。重建游戏脚本需要自行按[构建说明](BUILD.md)准备正版游戏资源。完整多人测试场景及原始游戏文件不随公开仓库分发。

```powershell
powershell -NoProfile -File tools/test_installer_payload.ps1
```

### 仍待验证

尚未完成跨机 Steam 多人整局、多实体手柄对局、MPML 实际加载与共存、正式签名包和开启 Defender 的下载验收。玩家报告的黑屏尚未在真实现场复现。同房必须使用同一份开发构建，不与 1.7 混用。签名状态见[代码签名政策](../CODE_SIGNING_POLICY.md)。

## English

This record covers the 2026-12-27 development build for Steam v2.1.2. Stable downloads still point to [1.7](https://github.com/DarkJadeStone/MachineParty-Overtime/releases/tag/v1.7). Use the same development build on every peer.

- All 76 public patches reproduced the scripts used in isolated retail tests byte for byte. The installer and MPML script manifests matched.
- Two players started DVD Roomba while a third finished joining after the briefing closed. The waiting player stayed out of the round and off the scoreboard. The waiting process logged zero runtime errors, down from 53.
- The four-peer and eight-peer loopback scenarios passed 100 and 140 checks respectively on each of Godot 4.5.2 and 4.8. Separate tests covered admission at the next briefing.
- Installing and uninstalling on a copy of the retail PCK restored the original SHA-256. All 65 Windows installer checks passed. The PowerShell command above runs those checks on temporary files without a game installation.

The 20 local suites overlap with these results. Retail runs used simulated controllers and local networking. Some resource diagnostics remain on shutdown. The full test fixtures and original game files are outside the public repository. Multi-PC Steam matches, physical controllers, live MPML coexistence and downloaded signed builds with Defender enabled still need testing. The reported black screen remains unreproduced. See the [code signing policy](../CODE_SIGNING_POLICY.md).
