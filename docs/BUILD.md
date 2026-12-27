# 自己编译 Overtime

公开仓库只提供相对正版 v2.1.2 脚本的差异补丁。先从自己的正版副本恢复原始脚本，
再应用补丁；公开树生成时会验证每个补丁都能重建出与开发工作区逐字节相同的文件。
补丁数量以 VERSION.txt 与构建输出为准。

## 前置

- Windows、PowerShell 5.1、Git。
- 正版 Machine Party v2.1.2，原始 PCK 的 SHA-256：
  `326CC3988D3AC554D1F288BED89B1F89D450F78EC9D4470F88558975753DFA8E`。
- GDRE Tools v2.6.4，完整解压到 `tools/gdre/`，保留 `gdre_tools.exe`、`gdre_tools.pck`
  及随包 DLL，不能只复制 exe。不同反编译器版本可能产生不同源码。
- 安装器编译器（二选一）：
  - **推荐（默认）**：Visual Studio / Build Tools 附带的现代 `MSBuild.exe`（Roslyn）与 `.NET Framework 4.7.2` Targeting Pack，编译标准工程 `installer/OvertimeInstaller.sln`（启用 `<Deterministic>true</Deterministic>`，跨目录逐字节确定性一致）；
  - **兜底**：若本机未装 MSBuild / 4.7.2 Targeting Pack，`tools/build_installer.ps1` 自动回退至 Windows 自带的 `C:\Windows\Microsoft.NET\Framework64\v4.0.30319\csc.exe`。
- Godot 编辑器版用于解析探针及 MPML 打包。本机验证版本为 4.7.2；
  游戏补丁字节码仍由 GDRE 以 **4.5.2** 格式生成。

## 安装器构建

```powershell
tools\gdre\gdre_tools.exe --headless --recover="<游戏目录>\Machine Party.pck" --output="src"
powershell -File tools\apply_patches.ps1
powershell -File tools\build.ps1 -CompileOnly
powershell -File tools\build_installer.ps1
```

`-CompileOnly` 只生成 `patch_gdc/`，不会安装或改动游戏 PCK。
不要公开 `src/`、`patch/` 或原版资源。

安装器默认输出 `dist/overtime-<mod版本>-launcher-<程序版本>/`：

| 文件 | 用途 |
| --- | --- |
| overtime_launcher.exe | 普通用户权限的窗口程序，支持中英文 |
| overtime_install.exe | 同一核心实现的命令行程序 |
| overtime_payload.zip | 外置补丁清单及编译后脚本，必须与所用 exe 放在一起 |
| BUILDINFO.json | 源文件、字节码、程序及补丁包哈希和构建参数记录 |
| SHA256SUMS.txt | 两个程序和补丁包的 SHA-256 |
| Machine-Party-Overtime-<版本>.zip | 玩家包：窗口程序、补丁包、说明和校验记录 |
| Machine-Party-Overtime-<版本>-CLI.zip | 对应命令行包 |

程序不再嵌入 Mod 版本与字节码。缓存键包含编译模式（`msbuild-roslyn` / `netfx4-csc`）、源码、工程文件、图标、manifest、编译器、引用程序集和实际编译参数。
构建从暂存快照编译；检查输入未变化、补丁包已验证后，才原子发布缓存目录。
现代 MSBuild/Roslyn 模式已开启 `<Deterministic>true</Deterministic>` 与路径映射；若回退至旧版 `csc.exe`，跨机器重编仍不保证逐字节相同。
公开仓库提供 [Windows 构建工作流](../.github/workflows/build-installer.yml)。涉及安装器的推送会运行两次独立编译并比较输出，随后运行安装器测试。常规推送不提交签名申请。签名另需配置和审批，详见[代码签名政策](../CODE_SIGNING_POLICY.md)。
### 正式构建的来源核对

在干净的公开仓库中检出已审核的完整提交，用该提交的补丁重新生成脚本并完成上方编译。将事先核对的 40 位提交号设置为环境变量 `OVERTIME_SOURCE_COMMIT`。应用补丁的脚本、编译结果和最终载荷会分别与 `patches/SOURCES.json`、`patch_gdc/compiled-sources.json` 及候选清单比对。仅做来源复核时也可以单独使用 `-ExpectedSourceCommit`。

若要发布已签名安装器，请在发布前手动运行签名工作流，提供审核过的 `source_commit` 并选择正式策略。普通推送、PR 和发布事件都不会申请签名。使用已验证的构建产物组装 ZIP，再独立核对候选目录。

```powershell
powershell -File tools\build_installer.ps1 -RuntimeDir "<已签名exe目录>" -RequireSigned -ExpectedSignerThumbprint $env:SIGNPATH_SIGNER_THUMBPRINT -ExpectedSourceCommit $env:OVERTIME_SOURCE_COMMIT
powershell -File tools\test_installer_distribution.ps1 -Directory "<候选目录>" -RequireSigned -ExpectedSignerThumbprint $env:SIGNPATH_SIGNER_THUMBPRINT -ExpectedSourceCommit $env:OVERTIME_SOURCE_COMMIT
```

本地编译和指定 `-RuntimeDir` 都会核对两个程序的产品名、原始文件名、程序集名及产品、文件和程序集版本。外部目录中的 `SHA256SUMS.txt` 必须为普通文件，每个程序各有一条匹配记录。
`-RequireSigned` 要求保留同一份 CI 签名产物中的两个 exe、签名后的 `SHA256SUMS.txt` 和 `SOURCE_COMMIT.txt`，并检查两个程序的 Authenticode 签名均为 `Valid`。校验和用于检查文件配对，签名另行验证。
请提前将独立确认的正式签名证书指纹放到本机环境变量 `SIGNPATH_SIGNER_THUMBPRINT`，格式为 40 个十六进制字符。构建和发行复核使用同一预期指纹，可追加 `-ExpectedSignerSubject` 匹配完整主体。不要从待验包中读取预期指纹。证书轮换后须重新确认。
未指定审核提交的开发包在 `sourceCommit` 中标注 `dirty`、`unverified` 或 `unavailable`。只有来源复核通过时才记录确认的提交号与 `sourceVerified=true`。复用签名程序需要安装器目录及工作流内容一致，两次提交均须在本地可查。

公开的 `BUILDINFO.json` 通过 `allExecutablesSigned` 表示两个签名是否有效，通过 `signerVerified` 表示是否核对了指定签名者。包含本机路径的系统诊断仅在本地详细日志中显示。本地未签名构建标为 `allExecutablesSigned: false`。
`-ForceRebuild` 跳过本地缓存读取，但不替换已有的有效缓存。
`-Out` 必须为空目录或匹配本版本的候选目录；遇到无关文件、链接目录或候选哈希不符会拒绝覆盖。

补丁 ZIP 的条目顺序和时间固定。清单记录每个资源路径、大小及 SHA-256。
构建拒绝缺失或早于源码的字节码，并通过真实 CLI 的 `--verify-package` 验证候选包。
记录的源文件和字节码哈希用于追溯内容，不代替对编译器或构建环境的信任。
单个 exe 不是完整发行包。

```powershell
powershell -File tools\test_installer_payload.ps1
powershell -File tools\test_installer_build.ps1
powershell -File tools\test_installer_distribution.ps1 -Directory "<上面的输出目录>"
```

测试覆盖坏包拒绝、安装/还原、写入失败回滚、GUI 后台检测和构建期间输入变化。正式发布前还需在目标 Windows
环境实际下载、解压、安装与还原，并运行完整多人回归。
构建 MPML 后可为发行检查追加 `-MpmlDirectory "<overtime文件夹>"`，逐项核对两条路线的字节码一致。

## 运行时解析检查

```powershell
powershell -File tools\parsecheck.ps1 -Godot "D:\Godot\godot.exe" -Pck "<测试用已打补丁的 PCK>"
```

该探针不启动完整游戏，不能替代真实多人测试。未实例化的 autoload、Steam 扩展和重复类身份
会产生噪音；输出会列出无法判定的脚本。给它旧 PCK 时，新方法依赖也可能无法解析。
构建成功仅说明字节码生成成功，不代表关卡运行正确。

## MPML 备选包

这是另一条安装路线：先还原原版 PCK，再使用独立安装的兼容 MPML。
不要叠加 PCK 安装器与 MPML 覆盖包。项目不分发加载器本身。

保留一份原版数据包为 `game_test/Machine Party.pck.orig` 后运行：

```powershell
powershell -File tools\build_mpml_mod.ps1 -Godot "D:\Godot\godot.exe"
```

包内包含 `mod.json`、独立适配层 `main.gd`、原始脚本 MD5 清单和覆盖 ZIP。
加载前先验证覆盖 ZIP 的大小与 SHA-256，再验证原游戏文件，最后挂载。
这是内容一致性检查，不是签名认证。
MPML 构建失败应保留上一份完整输出；构建路径与日志以脚本输出为准。
`-Out` 指定模组目录，例如 `dist/mpml/overtime`；外层发行 ZIP、构建锁与临时目录位于其父目录。
建议每个候选使用独立父目录。重建前会核对已有外层 ZIP 与所选模组目录逐文件一致，
拒绝覆盖同名无关 ZIP 或含无关文件的目录。

## 发布检查

当前 1.8 程序**未签名，未取得 Defender 检测通过结论**。构建不会禁用防护、添加排除项或申请管理员权限。
代码签名及时间戳应使用项目合法持有的证书，由发布环境执行；签名之后必须重新计算校验记录并打包，
再对最终下载文件测试。不能把签名前的哈希用于签名后的 exe。

保留固定项目名与发布者信息。发生具名病毒误报时，将最终文件和检测名称提交微软复核；
SmartScreen 的下载/应用信誉提示另行记录，不能把两者混成同一个问题。
不要通过改名、加壳、加密载荷或要求玩家关闭防护处理误报。

## 可选的展示素材重建

展示图片的可编辑 SVG 和导出 PNG 位于 `images/`。可选素材工具为 `tools/build_branding.ps1`
（Windows 的 Impact / Microsoft YaHei / Consolas 字体）与 `tools/render_branding.cjs`（Node.js + sharp）。
普通源码编译使用已经提供的图片，不需要安装这些额外素材依赖。

## 常见错误

- 字节码过期：先跑 `build.ps1 -CompileOnly`；不要手动修改时间戳绕过检查。
- 补丁打不上：核对游戏、GDRE 版本和 LF 行尾；`apply_patches.ps1` 已关闭 Git 自动行尾转换。
- 脚本基名冲突：GDRE 输出不保留目录，同名会覆盖；构建会拒绝，先解决冲突。
- 缺少补丁包：完整解压 ZIP，不能只下载或复制 exe。
- 生成公开树时输出目录已存在：用新的 `-Out` 路径。工具不会删除现有 Git 仓库或覆盖其工作。
