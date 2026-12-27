<p align="center"><a href="README.md">简体中文</a> · English</p>

> **Overtime 1.8** · [Release notes and known limits](docs/RELEASE_1.8.md#english) · Both Windows installers are unsigned.

![Machine Party Overtime 1.8 — Double the players. Fill the floor.](images/overtime-banner-en.png)

<p align="center"><strong>Eight players, with arenas, mechanics and scoring adapted together.</strong></p>

<p align="center">
  <a href="https://github.com/DarkJadeStone/MachineParty-Overtime/releases/tag/v1.8"><img src="images/download-en.png" width="220" alt="Download the complete Overtime 1.8 installer package"></a>
</p>

<p align="center">
  <a href="https://github.com/DarkJadeStone/MachineParty-Overtime/releases/tag/v1.8">Downloads</a> ·
  <a href="https://www.bilibili.com/video/BV1Lo8b6QEh7/">Gameplay video ↗</a> ·
  <a href="docs/INSTALL.md#english-quick-start">Installation</a> ·
  <a href="README.md">简体中文</a>
</p>

<p align="center">Free · Legitimate game required · Matching versions for every player<br>For Machine Party <strong>v2.1.2 on Steam</strong> · <a href="docs/SAFETY.md#english">Download blocked? Read the security notes</a></p>

| Eight online players | Expanded local play | Install and restore |
| --- | --- | --- |
| More lobby seats, spawn positions and scoring slots | Local 5–8 player support and paired seats | Offline installation with verified restoration |

## Get playing

1. Get **`Machine-Party-Overtime-1.8.zip`** from the [1.8 release](https://github.com/DarkJadeStone/MachineParty-Overtime/releases/tag/v1.8) and extract the entire archive.
2. **Quit the game completely.** Run `overtime_launcher.exe`, check the selected game folder and enable or upgrade Overtime.
3. Make sure your friends have the same version, then start through Steam. The main menu should show **`v2.1.2+overtime-1.8`**.

> Keep `overtime_payload.zip` beside the executable. Do not forward just the exe or run it inside the archive.
> Upgrading does not require uninstalling first. The launcher does not need to stay open.

[Install, upgrade, restore and troubleshoot →](docs/INSTALL.md#english-quick-start)

## What's new in 1.8

- **Mid-session joins.** Players who miss a briefing wait for the next one without blocking the round or appearing on its scoreboard.
- **Restarts and reconnects.** Late loading reports from a previous round are ignored. Players who disconnect again while queued keep their pending score.
- **Minigames.** Duck Hunt can finish if the last eligible hunter leaves. We also fixed repeated hits in Train Race and Junk Platform and reduced redundant updates in Exploding Collar Race.
- **Local play.** The eight-seat lobby now keeps players on their chairs and names clear of readiness indicators.
- **Installation.** The installer checks the restore record before upgrades and can roll back an interrupted write when it can verify the original data.

<details>
<summary>See Sunset, Aurora and Twilight</summary>

![Front and back previews of the three suits on the actual game model](images/11_mixed_suits.png)

Rendered with the original model and materials. In-game lighting affects their appearance.

</details>

See the [1.8 release notes](docs/RELEASE_1.8.md) and [per-minigame changes](docs/MINIGAMES.en.md).

## More seats for more friends

| Eight lobby seats | Eight escalator lanes |
| --- | --- |
| ![In-game lobby capture from the existing online eight-player mod](images/01_lobby_8seats.png) | ![In-game escalator arena capture from the existing online eight-player mod](images/04_escalator_pit_8lanes.png) |

Existing online gameplay captures retain the game's low-resolution look. They do not document physical-controller acceptance for 1.8.

## Pick your installation route

| Your use case | Package |
| --- | --- |
| Normal installation and restoration | **`Machine-Party-Overtime-1.8.zip`** |
| Command-line installer (not an in-game console) | `Machine-Party-Overtime-1.8-CLI.zip` |
| A compatible MPML loader is already installed | `Machine-Party-Overtime-1.8-MPML.zip` |

The MPML route and direct PCK patching are alternatives. **Do not stack them.** Restore vanilla before switching.
Other mods replacing the same scripts can conflict. The loader itself is not bundled; see [installation details](docs/INSTALL.md#english-quick-start).
GitHub's automatic **Source code** archives are not player installers.

## Before downloading and playing

- **Versions must match.** Do not mix 1.8 with 1.7, 1.8-dev, vanilla or forks. Restore vanilla to play with unmodded friends.
- **Test coverage.** Multi-PC Steam matches, full physical controller sessions and MPML coexistence still need confirmation. See [known limitations](docs/RELEASE_1.8.md#english).
- **Windows detections are not proven resolved.** The executables are unsigned. Repackaging does not guarantee Defender acceptance. Keep protection enabled and follow the [security notes](docs/SAFETY.md#english).

<details>
<summary>How do I check my download?</summary>

Get `SHA256SUMS.txt` from the same release, then compare the filename and SHA-256:

```powershell
Get-FileHash .\Machine-Party-Overtime-1.8.zip -Algorithm SHA256
```

Hashes identify file contents. They are not publisher signatures or antivirus certificates.

</details>

## Documentation and feedback

[Install and upgrade](docs/INSTALL.md#english-quick-start) · [Changelog](docs/CHANGELOG.md) · [Build from source](docs/BUILD.md) · [Code Signing Policy](CODE_SIGNING_POLICY.md) · [Report a problem](https://github.com/DarkJadeStone/MachineParty-Overtime/issues) · [Credits](docs/CREDITS.md)

Please include the game/Mod versions, player count, online/local mode and when the problem happens. The launcher opens the game log folder; reports are still welcome when logs are unavailable.

The repository contains diff patches against scripts from your own legitimate game copy (exact count in `VERSION.txt`), plus this project's installer, adapter and build tools.
Original PCKs, artwork, audio and complete decompiled scripts are not distributed. [Build instructions →](docs/BUILD.md)

[Code signing policy](CODE_SIGNING_POLICY.md) · The 1.8 installers are unsigned. The project plans to apply for SignPath Foundation support.

An unofficial community mod, not affiliated with or endorsed by the game's developer or publisher. Please support the original game.
Original contributions use the [MIT license](LICENSE); the game's content belongs to its respective rights holders.
