# Code Signing Policy

[中文说明](#中文说明)

**Current status.** The 1.7 installers and current development builds are unsigned. The project plans to apply for the [SignPath Foundation program](https://signpath.org/terms.html). If approved, the following credit will apply to participating builds.

> Free code signing provided by [SignPath.io](https://signpath.io/), certificate by [SignPath Foundation](https://signpath.org/).

## Scope of Signed Artifacts

Only the standalone, MIT-licensed Windows offline installer binaries compiled from `installer/` in this public repository are eligible for code signing:

- `overtime_launcher.exe` (Windows Forms GUI launcher)
- `overtime_install.exe` (Command-line installer)

Game mod script diffs (`patches/`), compiled GDScript bytecode (`overtime_payload.zip`), and MPML packages are never embedded inside the signed executables. Mod-only updates reuse the same unchanged, signed installer executables alongside a transparent external `overtime_payload.zip`.

The release and test workflows use separate, independently confirmed certificate thumbprints. Packaging and distribution checks require a valid signature on each executable and the expected thumbprint. Reconfirm the thumbprint when renewing a certificate. Only release credentials qualify for publication. Check `signerVerified` separately from `allExecutablesSigned` in `BUILDINFO.json`.

## Build Provenance

All signed binaries are built exclusively on GitHub-hosted `windows-latest` runners via `.github/workflows/build-installer.yml` directly from commits in this public repository (`DarkJadeStone/MachineParty-Overtime`), with deterministic MSBuild compilation (`<Deterministic>true</Deterministic>`) and automated payload/GUI test execution before signing submission.

Signing is a manual pre-release step. A maintainer selects the reviewed commit and explicitly requests signing. The default policy is for testing. Production signing requires `main` or a version tag. Pushes, pull requests and publication events do not request signatures. Verify both executables and the CI source receipt before assembling the final downloads.

## Team Roles and Responsibilities

- **Project Owner / Maintainer / Approver:** [@DarkJadeStone](https://github.com/DarkJadeStone)
- **Committers & Reviewers:** Repository maintainers with write access to `DarkJadeStone/MachineParty-Overtime`.
- All project team members must use multi-factor authentication for GitHub and SignPath access. The maintainer must confirm this before enabling signing.
- A team member must review changes proposed by outside contributors. A trusted maintainer must approve each production signing request for a tagged release or an audited release commit on `main`.

## Privacy Policy

`overtime_launcher.exe` and `overtime_install.exe` are strictly offline local utilities:

- **Zero network connectivity:** The installer source (`installer/Installer.cs`) contains no HTTP, socket, telemetry, update-checker, or analytics code (`System.Net` is not referenced).
- **No user data collection:** No personal information, hardware identifiers, game logs, or usage statistics are transmitted off the user's device.
- **Local-only files accessed:** The installer reads Steam library metadata from the local Windows Registry and `libraryfolders.vdf` solely to locate `Machine Party.pck`, writes patch/restore data (`overtime_restore.dat`) inside the user-selected game folder, and writes local diagnostic logs to `%TEMP%\overtime_install.log`.

## Verification & Pre-Onboarding Builds

Users can inspect the Authenticode signature in Windows File Properties (**Digital Signatures**) and verify post-signing SHA-256 digests against `SHA256SUMS.txt` and `BUILDINFO.json`. Local developer builds or releases published prior to SignPath Foundation onboarding activation remain **unsigned** and are explicitly marked as `allExecutablesSigned: false` in `BUILDINFO.json`.

---

## 中文说明

1.7 安装器和当前开发构建均未签名。项目计划申请 [SignPath Foundation 开源签名计划](https://signpath.org/terms.html)。获批后仅对符合本政策的安装器申请签名。

正式签名在发布前由维护者手动申请，并核对审核过的完整提交号。默认策略为测试，正式策略仅接受主分支或版本标签。推送、PR 和发布事件均不会自动申请签名。

正式和测试策略分别使用经独立确认的签名证书指纹。证书轮换时须重新确认。正式打包和复核要求两个程序的签名有效且指纹与正式证书一致。查看 `BUILDINFO.json` 时需分别核对签名状态 `allExecutablesSigned` 与签名者核验结果 `signerVerified`。

- **签名范围**：仅限由本公开仓库 `installer/` 源码在 GitHub 官方 `windows-latest` 构建环境中编译产生的 `overtime_launcher.exe` 与 `overtime_install.exe`。游戏脚本补丁以独立外置包 `overtime_payload.zip` 分发，不嵌入已签名程序。
- [@DarkJadeStone](https://github.com/DarkJadeStone) 负责发布签名审批。有写入权限的维护者负责代码和构建脚本审核，外部贡献须经团队成员审查。所有团队成员使用 GitHub 与 SignPath 时均须启用多因素认证。启用签名前应核实设置，每次正式签名须单独审批。
- **隐私政策**：安装器为纯离线本地工具，**零网络请求、零遥测、零数据收集与上传**；仅读取本机 Steam 安装路径用于定位游戏目录，并在玩家确认后修改所选目录的 `Machine Party.pck`、写入 `overtime_restore.dat` 及本地日志 `%TEMP%\overtime_install.log`。
- **未签名前口径**：在 SignPath Foundation 审批与 CI 签名正式启用前，或本地自行编译的产物仍为**未签名**状态，具体以随包 `BUILDINFO.json` 与文件属性「数字签名」为准。
