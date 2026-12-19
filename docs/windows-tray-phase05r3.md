# Phase 05-R3：安装目录归属判断修正（0.1.4 源码，未部署）

> 第三轮定向复审修复。**范围控制**：只改 `scripts/install-windows.ps1` 的安装目录归属预检与 `tests/windows/test-install-migration.ps1`（新增 T16），以及文档同步。**未改**已通过的托盘实现、模块化架构、应用源码、安装/回滚其余逻辑；未升版本（仍 0.1.4）；未生成/发布新 EXE/APK/安装包；未安装/部署；未读写真实数据（生产仍 0.1.3 旧界面，真实 history 未动）。
>
> 基线：`d1db9cb`（06-R2）→ 本提交（05-R3）；06-R3 仅设计，为另一个独立提交。隔离验证沿用阶段 05-R 的 `%LOCALAPPDATA%\LanClipTrayAB\phase05r\artifact\LanClip.exe`（0.1.4 + 05-R；旧界面，仅测试用，不是交付 EXE）。

## 1. 问题

上一版预检（`scripts/install-windows.ps1` 当前第 265–274 行块）：

```powershell
$installFiles = @(Get-ChildItem -LiteralPath $installFull -Recurse -File -Force -ErrorAction Stop)
$isLanClipInstall = (Test-Path ... 'lanclip-installed.flag') -or ($installFiles.Count -eq 0)
```

`-Recurse -File` 只统计**文件**：一个没有合法安装标记、但包含**空子目录**（或仅隐藏目录）的非 LanClip 目录会被算作 0 文件，从而被误判为“空安装目录”并允许替换。空目录的定义必须是**没有任何子项**（文件或目录、隐藏或可见），而不仅是“没有文件”。

## 2. 修正（`scripts/install-windows.ps1`）

```powershell
if ($env:LANCLIP_TEST_FAIL_INSTALL_ENUM -eq '1') { throw 'injected failure enumerating install directory (test hook)' }
$installChildren = @(Get-ChildItem -LiteralPath $installFull -Force -ErrorAction Stop)
$hasInstallMarker = Test-Path -LiteralPath (Join-Path $installFull 'lanclip-installed.flag')
$isLanClipInstall = $hasInstallMarker -or ($installChildren.Count -eq 0)
if (-not $isLanClipInstall) { throw "InstallDir exists and is not a LanClip install (contains $($installChildren.Count) direct child item(s) and no installed marker); refusing to replace: $installFull" }
```

- **直接子项检查**：去掉 `-File` 与 `-Recurse`，只枚举安装目录的直接子项；`-Force` 包括隐藏文件和隐藏目录；`-ErrorAction Stop` 使读取/枚举失败直接抛出（测试钩子 `LANCLIP_TEST_FAIL_INSTALL_ENUM` 在枚举前确定性模拟失败）。
- **没有合法安装标记的已有目录**：只有 `$installChildren.Count -eq 0`（真正没有任何子项）才允许替换；空子目录、隐藏文件、隐藏空目录都计为子项 → 拒绝。
- **有合法 marker** 的旧 LanClip 安装保持原升级逻辑；非空但带 marker 的目录仍允许按既有升级流程替换（旧安装备份等逻辑未变）。
- 未改回滚、空目录删除、数据迁移、构建脚本或应用代码。

## 3. T16 负向测试（`tests/windows/test-install-migration.ps1`）

新增 `T16a/T16b/T16c`，在隔离 `case16` 下分别构造三种**非 LanClip 且无 marker** 的安装目录：

| 用例 | 目录内容 | 断言 |
|---|---|---|
| **T16a** | 仅含空子目录 `empty-sub` | 安装被拒绝（非 0；输出 `not a LanClip install` 且 `contains 1 direct child item`）；`empty-sub` 仍存在且为空；**原目录结构逐项不变**；无 `LanClip.exe`、无 staging/rollback/failed 残留、无 `backups` 目录；`Before/After` 完整快照相等 |
| **T16b** | 仅含隐藏文件 `hidden-file.txt`（Hidden 属性） | 拒绝；隐藏文件仍存在且 Hidden 属性保留；结构不变；无残留/ backups |
| **T16c** | 仅含隐藏空子目录 `hidden-empty-sub`（Hidden 属性） | 拒绝；隐藏目录仍存在且 Hidden 属性保留；结构不变；无残留/ backups |

`Get-StructureSnapshot` 对 `case16` 做递归快照：相对路径 + 类型（D/F）+ 文件属性整数 + 文件 SHA-256；每例在运行安装器前后比较，证明**原目录结构、隐藏属性与文件内容均未改变**，且没有产生安装半成品、回滚目录、staging、failed 或 backups 等残留。`Set-TestHiddenAttribute` 仅用 `[IO.File]::SetAttributes` 在测试构造的隔离目录内设置 Hidden 属性（不修改 ACL/权限、不触碰真实目录）。

T16 是负向测试：修复前的 `-Recurse -File` 逻辑会把 T16a（仅空子目录）误判为空目录并继续安装；现在被拒绝且无任何改动。原有负向/边界测试均保留：T13（安装目录枚举失败注入，非交互）、T11e（非交互并发写入）、T14/T15（回滚 marker 当前/备份）、T12（malformed 当前 marker）等。

## 4. 验证结果（05-R3，隔离）

| 套件 | 结果 |
|---|---|
| `tests/windows/test-install-migration.ps1 -SourceDir <phase05r artifact>`（PS5.1） | **97/97**（T0–T16；含新增 T16a–c 6 条断言） |
| 既有 T13 安装目录枚举失败 | 仍通过（`-ErrorAction Stop` + 注入钩子） |
| 既有 T11e 非交互并发写入、T11a–d 空目录安全 | 仍通过 |
| 既有 T14/T15 回滚 A/B marker、T10 同目录回滚、T12 malformed marker | 仍通过 |
| 其余 05-R2 回归（未改代码） | 托盘 HWND 33/33、托盘注册 41/41、单测 38/38、marker 17/17、build 安全 23/23（本轮前次运行；本轮仅动安装器归属预检与安装测试） |

完整安装套件 T0–T16 全部通过（97/97），包含原有安装迁移测试回归。无新增构建产物；隔离验证 exe 哈希未变（`C150C14E…`，旧界面，仅测试用）。

## 5. 范围/未验证

- 未改应用/托盘/Android；未升版本；未生成新 EXE/APK/安装包；未安装/部署；未写真实数据；生产 0.1.3 未动。
- 目录读取失败由确定性的环境变量钩子模拟（不修改 ACL/权限）；Windows 上未通过真实 ACL 制造读失败。
- T16 只验证“无 marker 的非 LanClip 目录”；带合法 marker 的旧 LanClip 安装升级/回滚路径保持原有测试（T6/T10/T14 等）通过。
