# Machine Party Overtime 1.8

**Steam v2.1.2 · Windows · 全房间请一起更新到 1.8**

普通玩家下载 **`Machine-Party-Overtime-1.8.zip`**。完全退出游戏，解压整个压缩包，让 `overtime_launcher.exe` 与 `overtime_payload.zip` 保持在同一目录。运行启动器并核对游戏路径，启用或升级后从 Steam 启动。主菜单应显示 `v2.1.2+overtime-1.8`。请保留游戏目录中的还原记录。

### 这一版改了什么

- 中途加入错过说明页时，等到下一次说明页再入场。等待玩家不会提前出现在本轮计分板上。
- 重开时忽略上一轮迟到的加载回报。已经排队的重连玩家若再次掉线，保留待恢复的分数。
- 修复猎鸭换轮时没有候选猎人导致的卡局、列车竞速和残骸平台连续受击后的动作与碰撞，以及碎骨者的投掷问题。减少雷区重复同步。
- 调整本地八席大厅的座位、镜头和名牌。安装器在升级、卸载及写入失败时增加还原检查。

### 下载选择

| 用途 | 文件 |
| --- | --- |
| 普通玩家 | `Machine-Party-Overtime-1.8.zip` |
| 命令行安装 | `Machine-Party-Overtime-1.8-CLI.zip` |
| 已有兼容的 MPML 加载器 | `Machine-Party-Overtime-1.8-MPML.zip` |

只选一种安装方式。MPML 用户先还原原版，再把压缩包中的 `overtime` 文件夹放到游戏的 `mods` 下。不要与直接安装叠加。GitHub 自动生成的 Source code 压缩包不用于安装。

### 已知限制

**两个 Windows 程序均未签名。** 可用同一发行页的 `SHA256SUMS.txt` 核对下载文件。哈希只能用于比对文件内容。请保持系统防护开启。若遇告警，请参考[告警说明](https://github.com/DarkJadeStone/MachineParty-Overtime/blob/v1.8/docs/SAFETY.md)。

本次离线复核通过加载与重连 158 项、小游戏 85 项及安装器 70 项检查。尚未完成跨机 Steam 整局、多人实体手柄、MPML 实际共存和启用 Defender 的下载验收。此前报告的黑屏未在真实现场复现。若重连因版本不符被拒，再次加入时仍可能丢失原分数，请在开局前统一版本。1.7 和 1.8-dev 无法与本版同房。

[安装与还原](https://github.com/DarkJadeStone/MachineParty-Overtime/blob/v1.8/docs/INSTALL.md) · [更新日志](https://github.com/DarkJadeStone/MachineParty-Overtime/blob/v1.8/docs/CHANGELOG.md) · [反馈问题](https://github.com/DarkJadeStone/MachineParty-Overtime/issues)

## English

For **Machine Party v2.1.2 on Steam for Windows**. Everyone in the room needs `v2.1.2+overtime-1.8`. Update together before playing. Older releases and development builds are incompatible.

Download **`Machine-Party-Overtime-1.8.zip`**, close the game, extract the entire archive and keep the launcher beside `overtime_payload.zip`. Check the game folder in the launcher, enable or update Overtime, then start the game through Steam. Keep the restore record. The CLI archive is for command-line use. If you use a compatible MPML loader, restore the original game first and use only the MPML archive.

This update improves late joins, restart timing, queued reconnects, local lobby seating and installer recovery. It fixes a Duck Hunt round transition, repeated hit recovery and Spine Breaker throws, and reduces redundant updates in Exploding Collar Race.

**Both Windows executables are unsigned.** Compare downloads against `SHA256SUMS.txt` and keep system protection enabled. Offline checks passed for loading and reconnects (158), minigame behavior (85) and the installer (70). Full multi-PC Steam matches, physical controller sessions, live MPML coexistence and downloads with Defender enabled remain unverified. The reported black screen remains unreproduced. A rejected reconnect due to a version mismatch may leave the player's score unavailable on the next attempt.

[Installation guide](https://github.com/DarkJadeStone/MachineParty-Overtime/blob/v1.8/docs/INSTALL.md) · [Signing policy](https://github.com/DarkJadeStone/MachineParty-Overtime/blob/v1.8/CODE_SIGNING_POLICY.md) · [Report an issue](https://github.com/DarkJadeStone/MachineParty-Overtime/issues)
