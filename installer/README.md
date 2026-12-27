# Machine Party — Overtime Offline Installer (1.8.0)

Free, unofficial community mod installer for **Machine Party v2.1.2 (Steam)**.
Online lobbies require the exact same complete Mod version on every player's machine
(check the bottom-right corner of the main menu; do not mix different releases, `-dev` builds, or forks).
联机双方必须在主菜单右下角显示完全一致的 Mod 版本；不要与旧版、`-dev` 测试版或其他 fork 混连。

## Install / 安装

1. Exit the game completely. / 完全退出游戏。
2. Extract **the entire downloaded ZIP** to a folder. Keep `overtime_launcher.exe` and
   `overtime_payload.zip` together. Do not run the exe inside the archive.
   / 将下载的 ZIP **完整解压**到文件夹，让程序和补丁包放在一起。不要直接在压缩包里运行。
3. Run `overtime_launcher.exe`, select Chinese or English, check the game directory, then
   choose **Enable Overtime**. / 运行启动器，选择语言，核对游戏目录后点击「启用 Overtime」。
4. Start the game normally from Steam. Everyone joining an online lobby needs the **same
   complete Mod version**. / 照常从 Steam 启动游戏；联机双方必须使用完全相同的 Mod 版本。

Without the payload, detection remains available. Uninstall requires a verifiable restore record. A legacy full backup alone requires the matching payload.
To enable or upgrade, re-extract the complete archive; a missing or damaged package is
rejected before modifying an existing installation.
缺少补丁包时仍可检查状态。安装器能核实还原记录和当前游戏包时，可直接卸载。仅有旧版整包备份时需要匹配的补丁包。启用或升级请重新完整解压。

## Windows security & code signing / Windows 安全提示与代码签名

The program and payload are separate, inspectable files. Mod-only updates reuse an
unchanged launcher executable. The launcher requests normal user privileges (`asInvoker`)
and does not download executable code, make network requests, install background services,
add startup tasks, or change Defender settings. Enabling the mod still modifies your
selected game's `Machine Party.pck` data file.
程序与补丁数据分开，只有 Mod 变化时可复用同一个启动器。启动器使用普通用户权限、零网络请求，不下载并运行程序，
不安装后台服务、不添加开机启动、不修改 Defender 设置。启用 Mod 仍然需要修改所选游戏的 PCK 数据包。

Official signed releases follow the repository's `CODE_SIGNING_POLICY.md`
(built on GitHub-hosted runners; free code signing via SignPath.io with a certificate by
SignPath Foundation once onboarding is active). Local or pre-signing builds remain **unsigned**;
check `BUILDINFO.json` and Windows File Properties -> Digital Signatures for the exact signing
status of your copy. Packaging or signing does not guarantee every antivirus product will never
flag a file. If Windows reports a named threat, record the threat name, filename, and SHA-256
for the project issue; do not disable protection or add exclusions.
正式签名发行遵循公开仓库的 `CODE_SIGNING_POLICY.md`（经 GitHub Actions 公开构建；SignPath Foundation 审批生效后启用免费开源代码签名）。
本地自编或签名前的构建仍为**未签名**；请以 `BUILDINFO.json` 及 Windows 文件属性「数字签名」为准。
若出现具体病毒名称，请记录名称、被拦文件及 SHA-256 并反馈，不要关闭防护或添加排除项。

`SHA256SUMS.txt` and `BUILDINFO.json` describe the build contents. Hashes detect a mismatch;
they are not a publisher signature or an antivirus certificate.
这两个文件用于核对构建内容；哈希不是发布者签名，也不是安全认证。

## Restore / 还原

Choose **Switch to vanilla** to restore and verify the recorded pre-install PCK. A forced install can have a modified baseline. Keep
`overtime_restore.dat` beside the installed PCK. It records the original index and length
needed to undo the patch. Do not delete it while the mod is installed.
点击「切回原版」后，程序会还原并校验安装前的 PCK。若强制安装时使用的包已被修改，还原目标也是当时的输入包。启用期间请保留游戏目录的 `overtime_restore.dat`。

Without a restore record, a legacy `Machine Party.pck.vanilla` backup also requires
the matching payload. If the current PCK cannot be verified, keep the files and use
the matching installer or Steam's file verification.
只有旧版整包备份时，还需要与已安装版本匹配的补丁包。当前 PCK 无法核实时，程序会保留文件。
请使用对应的安装包，或通过 Steam 验证游戏文件。

An interrupted write can be recovered using this record. On a failed upgrade, recovery
returns to the validated original game data; it does not promise to reinstall the old mod.
If recovery cannot be verified, the launcher reports the failure and retains evidence.
写入中断可用还原记录恢复。升级失败时回滚目标是校验过的原始游戏数据，不保证重新装回旧版 Mod。
无法验证恢复结果时会明确报错并保留故障记录。

Steam updates or “Verify integrity” can replace the PCK. Unknown game builds are rejected.
Use **Browse** to choose the directory containing `Machine Party.pck`; do not run as
administrator to work around a package or version error.
Steam 更新或验证文件可能替换 PCK。不匹配的游戏版本会被拒绝。找不到游戏时用「浏览」选择 PCK
所在文件夹；不要为了绕过补丁包或版本错误而以管理员身份运行。

## Options / 可选方式

- **Play** asks Steam to start the game; the launcher can then close.
  /「启动游戏」交给 Steam 启动，启动器无需常驻。
- **Install log / Game log** open local logs; nothing is uploaded automatically.
  / 安装日志、游戏日志只在本机打开，不会自动上传。
- The separate `-CLI.zip` archive is the **command-line installer** (`overtime_install.exe`),
  not an in-game console. It installs the exact same `overtime_payload.zip` and supports
  `--verify-package`, `--status`, `--uninstall`, `--game`, `--no-pause`, and `--help`.
  Do not use `--force` for normal installations.
  / 单独的 `-CLI.zip` 是**命令行安装器**（`overtime_install.exe`），不是游戏内控制台；它安装的补丁包与窗口版完全相同，
  支持 `--verify-package`、`--status`、`--uninstall`、`--game`、`--no-pause`、`--help` 等参数，正常安装不要使用 `--force`。
- The separate **MPML** overlay package is an alternative installation route. Restore
  vanilla before switching routes, and do not install both over the same PCK.
  / MPML 覆盖包是另一种安装方式，切换前先还原，不能与 PCK 安装器叠加使用。

The source release contains diffs against scripts extracted from your own legitimate copy,
plus the independent installer and build tools. No original art or sound assets are included.
参考 NotAsher999 与 JaredMerritt 的 fork 中的功能方向、问题定位和修复思路，在本项目主线中重写实现；
已阅读对方实现，不宣称严格净室开发。具体来源见仓库 docs/CREDITS.md。公开源码通过差异补丁发布，需自行从正版提取
原始脚本；包内不附带原版美术与音频资源。

Not affiliated with or endorsed by Machine Party's developer or publisher.
非官方第三方修改，未获游戏开发商或发行商背书。禁止将免费 Mod 冒充收费产品。
