# Phase 06-R3 设计评审入口（第三轮定向修订）：先看什么、需要你确认什么

> 状态：**Phase 06-R3 定向修订完成，等待你审阅**；**仍未批准/未开始阶段 07，未安装、未部署**。本轮**只做第三轮复审要求的针对性修正**：不改生产代码/应用资源/正式图标/包名/签名/安装与数据路径，未生成可交付新 EXE/APK；**已通过审查的模块化架构（双宿主/`HostSupervisor`）与托盘实现保持不变**。旧的 0.1.3/0.1.4 EXE/APK 仍是旧界面，不是本设计的交付物。
>
> 提交链（各自独立）：
> - 05 修复 `f9ae7bb` → 计划整合 `964d4be` → 初轮设计 `d1bb61e` → 05-R `13cba01` → 06-R `f289ca0` → 05-R2 `8135b69` → 06-R2 `d1db9cb` → **05-R3 `9066175`** → **06-R3（本文件随其提交，仅设计）**
> - 05-R3 代码/测试记录：[`docs/windows-tray-phase05r3.md`](../windows-tray-phase05r3.md)；05-R2：[`windows-tray-phase05r2.md`](../windows-tray-phase05r2.md)；05-R：[`windows-tray-phase05r.md`](../windows-tray-phase05r.md)。05-R3 只改安装器归属预检与安装测试，托盘/应用源码未动。

## 1. 先看这些（评审入口）

| 交付 | 入口 | 06-R3 状态 |
|---|---|---|
| **架构（R3 修订）** | [06-architecture.md](06-architecture.md)（518 行）· 协议 [transfer-contract.md](transfer-contract.md)（仅第 29 行 hash 范围澄清） | 已通过部分（模块化单体、双宿主 8765/8766 + `HostSupervisor` 故障隔离、07–12 结构、托盘实现）**不变**。**R3 核心修正**：区分**源文件版本检查**（邀请时记录/比较文件属性+身份：路径/URI、size、mtime、稳定身份；Windows 卷序列+文件 ID；Android document URI+元数据；**不是内容哈希**；**best-effort**，不能保证识别所有内容变化，原地覆盖且 size/mtime/身份不变可能漏检、不承诺/不作验收失败）与**传输完整性检查**（长度+SHA-256 只证明本次实际发送/接收/落盘字节一致未损坏；**不证明字节即邀请创建时版本，不能检测源文件内容替换，不做源指纹兜底**）。两者及读取失败是不同失败原因。 |
| **界面原型（仍 16 屏）** | [06-ui-prototypes.md](06-ui-prototypes.md)（v1.3）· [可交互 HTML](../design/phase-06/ui/ui-prototype.html) · [静态画廊](../design/phase-06/ui/overview.html) | **总览板布局修复**：`frames.css` `.b-frame-wrap>.win-frame,.b-frame-wrap>.and-frame` 的 `display:block` 改为 `display:flex`；三份内嵌 CSS 的 HTML 重新生成并逐字同步。总览板重新导出：**Windows 2880×4539**、**Android 1840×2389**。核对全部 16 页：Windows 每屏侧栏延伸到底；Android 底栏/操作栏贴底、中间独立滚动、安全区；总览每格与单屏 1:1 画面一致（容差比较）。R2 的固定底栏、A4 预计需预留约 77 MB、A5/W4/W5 数值、角标/TTL/离线等**保留**。 |
| **图标（A–F，不变）** | [06-icon-candidates.md](06-icon-candidates.md) · [六套对比图](../design/phase-06/icons/icon-candidates-comparison-6.png) · [界面语境图](../design/phase-06/icons/icon-in-context.png) | **保留 A–F 六套、不再新增候选**；F「双屏一线 / Screen Link」仍是当前推荐并用于 16 屏，**暂不替换正式应用图标/资源**（阶段 11 定稿）；`icons/` 本轮未改。 |
| **负向对照（不是交付图）** | [negative-control/README.md](../design/phase-06/ui/negative-control/README.md) | 保存 `d1db9cb` 中有 `display:block` 缺陷的总览板原样副本（Windows 2880×4517、Android 1840×2369；SHA-256 固定）作为缺陷现场；**不替换、不展示为交付图**。`verify.py --negative-control` 用**同一套板图检查**运行：Windows **16/34 FAIL**、Android **40/66 FAIL**，检出 `cell-vs-single`、`win-sidebar-bottom`、`footer-at-bottom`、`footer-border`、`nav-action-in-footer`、`footer-bg-at-bottom`；negative control PASS。 |

- **源文件规则（R3 最终口径；详见架构 §6.5/§6.6、UI §8.5、transfer-contract 第 29 行）**：
  - **邀请时**：记录每文件属性+身份（解析路径/URI、size、mtime、稳定身份；不预读全文 hash、不做快照/版本库/持续监控）。
  - **接受后、正式传输前**：逐文件 revalidate（整批预检）；任一文件不存在/身份变化/大小或 mtime 变化 → **整批 0 字节失败**、旧邀请立即失效不可再接受、接收端不保存/不残留、无旧重试、不自动重发/新建邀请；发送端提示「源文件已变更或不存在，请重新选择文件并发送新邀请」，接收端「源文件已变更或不存在，未保存」。**“整批 0 字节失败”只适用于正式传输前的预检。**
  - **正式传输中**：**每个文件实际开始读取前再次 revalidate**（不是只预检一次）；后续文件在读取前/读取中属性/身份变化、URI 失效/授权丢失或读错 → 停止发送该文件与**剩余未发送文件**；**已 saved 文件保留、不追溯/不回滚/不重传**；已完整发送并校验/已进入保存阶段不追溯；未保存不得显示已保存；结果可为部分失败（有已保存项）或失败且无文件（无已保存项）；**不得称整批 0 字节**。
  - **完整性**：长度/SHA-256 = 传输完整性，仅证明本次实际收发/落盘字节一致；**不能检测源内容替换、不做源指纹兜底**；完整性失败与源版本失败、读取失败分开定义错误码/文案/重试。
  - **盲区**：原地覆盖且 size/mtime/稳定身份不变的内容替换，首版**可能完全检测不到**（不承诺检测、不作为验收失败；可能按新内容发送/接收）；更强保证（快照/预读 hash/watch）只能未来版本，不在首版/本轮。
  - **重试**：仅失败项；重试前复验源指纹；已变化→该文件旧「重试」不可用，只能重新选择文件/发送新邀请；预检失败整批无旧重试；已保存不重传。
  - **测试清单**：新增「多文件正式传输期间后续源文件变化」（文件1已保存；文件2读取前/读取中修改/替换/删除 → 文件1保留 saved、文件2失败、剩余未发送不落盘、部分失败、文件2旧重试不可用、已保存不重传；不称整批 0 字节），并注明属性/身份不变的原位内容变化可能漏检、不承诺检测/不作验收失败。

## 2. R3 修订对照

**A. 05-R3（安装目录归属判断；仅安装器/测试）**
- **问题**：归属预检 `Get-ChildItem -Recurse -File` 只数文件，会把“无 marker、仅含空子目录/隐藏目录”的非 LanClip 目录误判为空目录并允许替换。
- **修正**：直接子项检查 `Get-ChildItem -LiteralPath $installFull -Force -ErrorAction Stop`（去掉 `-File` 与 `-Recurse`；含隐藏文件/隐藏目录）；无合法 marker 时只有 `Count -eq 0`（不存在任何子项）才允许替换；枚举失败直接拒绝（保留测试钩子）。有合法 marker 的旧安装升级/回滚逻辑不变。
- **T16 负向测试**：T16a 仅空子目录、T16b 仅隐藏文件、T16c 仅隐藏空子目录 → 全部拒绝（输出 `not a LanClip install` 且 `contains 1 direct child item`）；递归结构快照（路径/类型/属性/文件 SHA-256）前后一致；空/隐藏子项及 Hidden 属性保留；无 `LanClip.exe`/staging/rollback/failed/backups 残留。
- 结果：安装套件 **97/97（T0–T16）**，原有安装迁移/回滚/空目录/非交互测试全部回归通过；详见 [`windows-tray-phase05r3.md`](../windows-tray-phase05r3.md)。

**B. 06-R3（设计）**
1. **总览板布局 bug**：根因 `assets/frames.css` 第 753 行 `display:block` 覆盖 flex；改为 `display:flex`（保留 `border-radius:0`，不改视觉风格/尺寸/颜色/字体/图标）；`build.py` 重建 `ui-prototype.html`/`capture.html`/`overview.html`，三份 HTML 逐字内联完整 `frames.css`，CSS 与 HTML 均无 `display:block;border-radius:0` 覆盖（verify 以 `css.strip() in html` 校验同源）。
2. **重导与核对**：重导两张总览板（**2880×4539 / 1840×2389**；页脚距底 38/34px 完整）；16 张单屏未改（单屏本来正确）。逐张 `read_image` 目检最终板图与关键单屏：Windows 侧栏到底（每格侧栏底部暗色占比 0.966–0.987；缺陷板 0.000）；Android 最后深色内容 y=828–829（缺陷板 y=523–717）、底栏上边线 772/776/777、y800–839 有导航/按钮、y843–851 无文字、y850 为 footer 米白底（缺陷板为纸色）→ 底栏/操作栏贴底。全部 16 页单屏布局检查通过（含 R2 的 Android 固定底栏/安全区）。
3. **verify.py 扩展（实际检查板图，不再只看单屏/尺寸/CSS 字符串）**：正常模式 **390 PASS / 0 FAIL**（纯静态只读）。新增 100 项板图检查（Windows 34 / Android 66）：板图实际定位/裁切每格（标题栏/模板锚点；网格/顺序 ±2px）；**每格与对应单屏 1:1 画面按 16×16 块均值+极值+超阈块容差比较**（修复板 mean 0.10–0.40 / 0.15–1.07，缺陷板 2.94–16.74 / 2.14–21.50）；关键像素要求（Windows 侧栏底部暗色占比 ≥0.80；Android 最后深色行 825–840、footer 边线 771–778、y800–839 有导航/按钮 ≥10 行、y843–851 无文字、底边 footer 米白）；板图尺寸/页脚未裁切/哈希（fixture 固定、交付板不等于 fixture）；HTML 内嵌 CSS 同源/无 display:block。**负向验证**：`verify.py --negative-control` 对保存的 buggy 板运行**同一套 `board_checks()`** → Windows **16/34 FAIL**（`cell-vs-single`,`win-sidebar-bottom`）、Android **40/66 FAIL**（`cell-vs-single`,`footer-at-bottom`,`footer-border`,`nav-action-in-footer`,`footer-bg-at-bottom`）；`NEGATIVE CONTROL: PASS`（exit 0）。正常模式必须仍全 PASS。
4. **源文件承诺修正**：见 §1 规则；`06-architecture.md` 重写 §6.5/§6.6/§6.7/§6.8/§7/§8/§9，删除“hash 兜底/以读取字节 SHA-256 作为源版本依据/传输中检测 hash 不符=源变了”等不准确承诺；`transfer-contract.md` 第 29 行最小澄清“哈希仅用于内容完整性，不证明源版本”；UI v1.3 §8.5/§10/overview/frames notes 同步（W6/A6 PNG 仍网络中断示例，未新增屏幕）；verify 断言旧表述不存在、新口径存在。
5. **范围**：不新增图标候选（A–F 仍恰好 6 套；F 仍推荐、不替换正式图标）；不改已审查的模块化架构/双宿主/`HostSupervisor`/托盘实现；不升版本；不生成/部署 EXE/APK/安装包；未开始 07。

## 3. 需要你审阅/确认的事项（与 R2 相同，R3 更新项已标注）

| # | 决策 | 推荐/默认（R3） | 备注 |
|---|---|---|---|
| 1 | **架构原则、双宿主/TLS（已通过，保持）** | 模块化单体；`LegacyClipboardHost` HTTP 8765（仅 v1 剪贴板）与 `SecureTransferHost` HTTPS 8766（自签 P-256 + SPKI pin）两个独立宿主/故障隔离；旧设备保留剪贴板配对，首次启用文件需重扫一次二维码；旧 v1 token 不能访问文件路由、不降级；07 只做外壳/导航/共享服务/剪贴板抽取 + 文件占位 | 本轮不改；07 待你批准 |
| 2 | **TTL / 离线 / 单电脑 / 离线历史 / 角标** | TTL 两方向自邀请创建时间起算 10 分钟（不因预检/重试延长；接受后 10 分钟内开始；空闲 30s）；PC→手机离线可发等待；手机→PC 电脑离线不能发起、无队列；Android 仅一台电脑；不新增持久离线正文历史；文件角标只计 incoming pending invitations（W1/W4/A1=1，其余 13 屏无） | R2 口径保留 |
| 3 | **保存位置 / 预计需预留空间 / 确认** | Windows 默认 `Downloads\LanClip`；Android 首次 SAF 选目录记住；每批接收前确认；Android 目标卷 `ΣS+Smax+64 MiB`、应用私有 `Smax+64 MiB`；A4 显示预计需预留约 77 MB（应用私有约 71.3 MB 见文档）、A5 约 77 MB；W4/W5 约 90 MB；SAF 空间读不到 best-effort、写失败/满盘不伪成功；Windows `.part` 同目录改名不双份 | R2 口径保留 |
| 4 | **导航、目标选择、Android 固定布局** | Windows 侧栏；Android 底栏固定在屏幕底部、发送/接收/拒绝操作栏固定在底部安全区、中间独立滚动；A3/A4 隐藏底栏+固定操作栏；仍 16 屏（W7/A7 三态对照、W8/A8 占位）；总览板与单屏一致（R3 修复） | R2 口径保留 + R3 总览修复 |
| 5 | **图标（A–F，冻结不再新增）** | A–F 六套保留、**不再新增候选**；**F「双屏一线 / Screen Link」为当前推荐**（16 屏已用），**暂不替换正式应用图标/资源**；阶段 11 定稿才生成/替换 `.ico`/mipmap/adaptive；A 保留初轮对照；B 文件传输语汇；C 更多工具；D 最直白备选；E 双向流备选 | 待你确认最终选择（推荐 F）；本轮 icons 未改 |
| 6 | **产品名** | 保持 **LanClip**；备选名仅脑暴未采用；不改包名/URI/路径 | 更名需单独立项，本阶段不建议 |
| 7 | **首版限额/超时默认值**（08 定稿） | 单文件 4 GiB；批 20 文件 / 8 GiB；每设备同时 1 批 1 文件；邀请 TTL 自创建 10 min；接受后 10 min 内开始；空闲 30s；余量 64 MiB | 可调整 |
| 8 | **源文件在邀请后变更/替换/删除（R3 修正）** | **推荐 A（当前稿）**：属性+身份检查（best-effort，不保证所有内容变化）；正式传输前整批预检（任一坏 → 整批 0 字节失败、旧邀请失效、无旧重试/不自动新建）；正式传输中每文件开始读取前再次 revalidate；后续文件变化 → 保留已 saved、停止该文件与剩余未发送、部分失败或失败且无文件（不称整批 0 字节）；SHA-256 仅完整性、不兜底源版本；原地覆盖且属性/身份不变可能漏检（不承诺/不作验收失败）；多文件后续变化进后续测试清单。备选 B（不采用）：仅坏文件失败、其余继续，需重写批次/预检语义 | 请确认此边界与推荐 A；更强保证（快照/预读 hash/watch）留未来版本，不在首版/本轮 |

## 4. 本轮做了什么 / 没做什么

**做了**：
- **05-R3（`9066175`，独立提交）**：安装目录归属改为直接子项检查（含空目录/隐藏项；去 `-File`/`-Recurse`；枚举失败拒绝）；T16a/b/c 负向测试 + 结构快照；安装 **97/97**（T0–T16），原有安装迁移测试回归。
- **06-R3（本提交，仅设计）**：总览板 `display:flex` 修复 + 三份 HTML 同步 + 两板重导（2880×4539 / 1840×2389）+ 16 屏核对；`verify.py` 实际板图布局/逐格比对/像素要求 **390 PASS**；`--negative-control` 同一套检查对 `d1db9cb` 缺陷板 **Windows 16/34 FAIL、Android 40/66 FAIL**（negative control PASS）；negative-control fixtures/README 入库并明确非交付；架构 §6.5 等 + transfer-contract 第 29 行 + UI v1.3 源文件语义修正；评审稿/checklist/README/HANDOFF/CHANGELOG 同步。
**没做（刻意）**：未改已通过审查的模块化架构/双宿主/`HostSupervisor`/托盘实现；未改应用源码/`android/app/src`/`locale/`/`dist/`/安装/数据；未升版本（仍 0.1.4）、未生成/部署新 EXE/APK/安装包；未新增图标候选；未开始 07；旧 EXE/APK 仍是旧界面、不是新设计交付物；未修改正式图标资源；Android 真机安全区/主屏未验证（静态设计+像素检查）；源文件版本检查/完整性/多文件后续变化均为设计规则与测试门，未实现代码；原地覆盖且属性/身份不变的首版盲区已明确记录，不承诺检测。

## 5. 审阅后怎么推进

- 请回复确认：可写「1–4、6–7 按建议；5 选 F；8 按推荐 A（接受 best-effort 与原地覆盖盲区）」，或逐项修改。确认后才进入 **Phase 07**：Windows/Android 外壳+导航+共享服务+剪贴板模块抽取 + 文件占位（传输关闭，不创建 8766/文件路由/凭据）；回归旧剪贴板/托盘/关闭框/自启动/安装回滚/新旧互通；独立提交、推送、测试证据；随后按 08–12 逐步实现。
- 如要修改源文件检测承诺/能力边界：先在设计/协议稿修订再确认；若要求更强保证（快照/预读 hash/文件系统 watch），需明确增加范围/成本，不在首版默认范围。
- 当前生产仍是 **0.1.3 旧界面**、旧图标；0.1.4 隔离验证构建仍是旧界面；**没有任何 EXE/APK 包含 16 屏新设计**；05-R/05-R2/05-R3 的修复也未部署；最新构建只是测试用、不要当新界面交付。
