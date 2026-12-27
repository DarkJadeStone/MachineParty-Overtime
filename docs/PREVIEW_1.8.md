# 1.8 开发预览 / Development preview

本页存档的开发版本为 `v2.1.2+overtime-1.8-dev`。参见[正式版发行说明](RELEASE_1.8.md)。查看[已验证场景与限制](VERIFICATION_1.8-dev.md)。

## 当前已合入 1.8-dev 的主要改动（共 76 份脚本补丁 + 安装器 1.8.0）

中途加入若错过本次游戏说明，将等到下次说明页再入场。等待期间不会占用当前局的席位或计分。列车竞速和残骸平台可连续显示受击和恢复动作。凿刻考验的观战视角在松键、暂停或窗口失焦时停止旋转。联机请使用同一份开发构建。

本轮补充修复了初次加载期间有人加入导致的等待、重连时重复发送加载通知和关卡结束时列表同步参数不匹配的问题。猎鸭双猎人局中，最后一名未确认的猎人离开后，房主会重新检查剩余玩家的确认状态。雷区项圈提示保留更新频率限制，并可靠发送状态变化和复位消息。

使用旧整包备份还原时，安装器会核对当前游戏包、备份与补丁。无法确认对应关系时会停止写入。请保留原有还原记录和匹配的补丁包。

- **联机准备、加载与本地大厅**：初次加载掉线重算、小游戏按有效参与者确认加载、说明页代次化准备同步、修复 `Minigame._ready()` 首帧跨端 RPC 报错，并包含 PR #4 的本地八席大厅双排座位与名牌排版修复。
- **碎骨者（回应玩家“蜘蛛偶尔扔不出去”反馈）**：修复投掷后碰撞例外未真正等待计时器即清空引发的秒重附，增加服务端 120 ms 投掷宽限、单调令牌与贴墙射线刷新，扩展目标重派保护至 `Thrown` 状态。
- **扫雷 / 雷区（回应玩家“6 人局多人卡顿”反馈）**：声呐每轮每雷单次触发（隔离 8 人实测两轮 `ping_rpc` 6,832 → 16）、邻近/引爆广播改 `active` 门禁与 20 Hz 节流（倒计时与闲置 RPC 960/s → 0）、关闭远端无意义物理步进、消除死亡音效嵌套广播，并修复血迹曲线空点越界错误。
- **多关卡掉线软锁与网络/性能清扫**：集中修复餐桌礼仪、吸烟小憩、人工筛选、凿刻考验、猎鸭、内部暗手、切关/重开投票、电扶梯、残骸平台、叉车认证、枪械工厂、列车竞速等 12+ 处的掉线卡死、重复结算、嵌套 RPC 扇出、高频空转广播与烟雾粒子泄漏。
- **桌面安装器 1.8.0 重构与签名准备**：从旧版裸 `csc.exe` 迁至标准 `.NET Framework 4.7.2` MSBuild/Roslyn 确定性工程（`OvertimeInstaller.sln`）、补齐图标并清理 CLI 残留旧命令名；新增 GitHub Actions 公开构建与 SignPath Foundation 开源代码签名工作流及 [代码签名政策](../CODE_SIGNING_POLICY.md)，本地打包支持 `-RuntimeDir` / `-RequireSigned`。

同一房间必须使用完全相同的版本。1.8-dev 与正式 1.7 不互通；MPML 元数据为 `1.8.0-dev`。

隔离回归、零售 PCK 安装还原与字节码编译不能代替真实多机 Steam 联机、多物理手柄硬件、真实 MPML 共存或开启 Defender 后的实机验收。此前玩家反馈的黑屏原因尚未在实机复现，不能宣称已定位该现场根因；代码签名需待 SignPath Foundation 审批与 CI 签名正式生效。

---

The archived development build was `v2.1.2+overtime-1.8-dev`. See the [final release notes](RELEASE_1.8.md#english). See [test results and limitations](VERIFICATION_1.8-dev.md#english).

## Changes currently in 1.8-dev (76 script patches + installer 1.8.0)

Players who miss the briefing wait for the next one without taking a seat or appearing on the scoreboard. Repeated hits and recoveries now play in Train Race and Junk Platform. The spectator camera in Chisel Gauntlet stops when input is released, the game pauses or the window loses focus. Use the same development build on all peers.

Players joining during initial loading no longer hold up the starting group. Reconnects receive one load notification, and the game accepts the shorter playlist update sent at the end of a minigame. In two-hunter Duck Hunt rounds, the host rechecks the remaining players when a hunter leaves before confirming. Minefield collar warnings and resets now use reliable delivery with the existing rate limit.

Before restoring a legacy full backup, the installer checks that the current game data, backup and patch payload match. If it cannot establish a match, it leaves the files untouched. Keep your restore record and matching payload.

- **Multiplayer loading, readiness & local lobby**: disconnect handling during initial loading, participant-based minigame load gates, generational briefing readiness sync, `Minigame._ready()` first-frame RPC fix, and PR #4's two-row local 8-seat lobby layout.
- **Spine Breaker (player-reported occasional failed spider throw)**: fixed missing `.timeout` causing immediate re-attachment after throw, added a 120 ms server attach grace window, monotonic attach/throw tokens, forced wall raycast updates, and extended target-reassignment protection to `Thrown`.
- **Exploding Collar Race (player-reported 6-player lag)**: deduplicated sonar mine pings per sweep (8p 2-sweep `ping_rpc`: 6,832 → 16 in isolated benchmarks), gated and throttled proximity/detonation RPCs (960/s → 0 idle/countdown), disabled redundant remote physics loops, removed nested death-sound broadcasts, and guarded empty blood-trail curves.
- **Disconnect softlock & network/perf sweep**: fixed disconnect softlocks, duplicate round endings, nested RPC fanouts, high-frequency idle broadcasts, and particle leaks across 12+ minigames and core round/vote paths.
- **Desktop installer 1.8.0 refactor and signing plans**: migrated from legacy bare `csc.exe` to deterministic MSBuild/Roslyn `.NET Framework 4.7.2` projects (`OvertimeInstaller.sln`), added an application icon, cleaned up legacy `mp8_install.exe` CLI text, added `-RuntimeDir` / `-RequireSigned` packaging, GitHub Actions CI, and a public [Code Signing Policy](../CODE_SIGNING_POLICY.md) for SignPath Foundation onboarding.

Every peer in a room must use the same version (`overtime-1.8-dev` / MPML `1.8.0-dev`); it is incompatible with release 1.7.

Isolated regression suites, retail PCK install/restore tests, and bytecode compilation do not replace real multi-PC Steam sessions, physical multi-controller testing, live MPML coexistence, or enabled-Defender download testing. The previously reported player black screen remains unreproduced, and Authenticode signing takes effect only after SignPath Foundation onboarding is active.
