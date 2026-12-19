# negative-control/ · display:block 缺陷现场（负向对照，不是交付图）

> **这两张 PNG 不是交付物。** 它们是 Phase 06-R2 提交 `d1db9cb` 中带布局缺陷的总览板原图，仅用于证明 `verify.py` 的布局检查确实能发现该缺陷。**不要替换 `../windows-board.png` / `../android-board.png`，也不要把它们贴进交付展示。** 正常交付图是上一级目录的 `windows-board.png`（2880×4539）与 `android-board.png`（1840×2389）。

## 缺陷现场（06-R3 修复前）

| 文件 | 来源 | SHA-256 | 尺寸 |
|---|---|---|---|
| `windows-board-display-block.png` | `d1db9cb:docs/design/phase-06/ui/windows-board.png`（06-R2 交付版本，修复前） | `ff3f54ad6c8cb6ce67704d6fcc982db0d60c72bbae6976fa44daa0932954cf6d` | 2880×4517 |
| `android-board-display-block.png` | `d1db9cb:docs/design/phase-06/ui/android-board.png`（06-R2 交付版本，修复前） | `1381b25f8380d92f2bd88c5c80ee507c90529be96f6b2238be2e9ba3e11a3747` | 1840×2369 |

- **根因**：`docs/design/phase-06/ui/assets/frames.css` 第 753 行（06-R2 版）：
  ```css
  .b-frame-wrap>.win-frame,.b-frame-wrap>.and-frame{display:block;border-radius:0}
  ```
  `display:block` 覆盖了 `.win-frame` / `.and-frame` 原有的 `display:flex; flex-direction:column`。于是：
  - **Windows 总览板**：`.win-body{flex:1}` 失效，侧栏只到内容高度，窗口底部剩下大片纸白（单屏里侧栏延伸到底）→ 卡面与单屏不一致；
  - **Android 总览板**：`.and-scroll{flex:1}` 失效、`.and-footer` 不贴底；短内容帧的底栏/操作栏悬在半空，下面是大段空白（单屏里底栏/操作栏贴底、手势条在屏幕最下 14px）。
  - 单屏截图（`windows-states/*.png` / `android-states/*.png`）不经过 `.b-frame-wrap` 规则，所以单屏是对的；**只有总览板错了**。06-R2 的 `verify.py` 只静态检查尺寸/CSS 字符串/单屏像素，没有检查总览板实际画面，因此 255 项全过也没发现——这是本轮新增真实板图检查 + 负向对照的原因。
- **修复**：同一规则改为 `display:flex;border-radius:0`（保留 `border-radius:0`，其余视觉样式/尺寸/颜色/字体/图标均不动）；`build.py` 重建 `ui-prototype.html` / `capture.html` / `overview.html`（三份 HTML 逐字内联 `frames.css`，不再含 `display:block` 覆盖）；仅重导两张总览板（`windows-board.png` 2880×4539、`android-board.png` 1840×2389；R3 页眉/副标加长使板高 +22/+20，自动裁切保留 38/34px 底留白）。16 张单屏 PNG 未重导（画面无改动）。
- 缺陷现场与修复后板图**哈希不同**；`verify.py` 正常模式会断言 fixture 的 SHA-256 等于上表（即确实来自 `d1db9cb`），且当前交付板哈希不等于 fixture。

## 负向验证怎么跑

```powershell
cd C:\Users\zpw\Desktop\myApps\lanclip\docs\design\phase-06\ui

# 1) 正常模式：对修复后的交付板运行同一套真实板图检查；全部 PASS
python verify.py

# 2) 负向控制：对这两张 display:block 缺陷板运行同一套布局检查；
#    必须检出缺陷（至少一项 FAIL），脚本报告 NEGATIVE CONTROL: PASS 并以 0 退出
python verify.py --negative-control
```

`verify.py` 两种模式用的是**同一个 `board_checks()` 函数**（同一套定位、裁切、容差比较、像素区域断言）：

- 在总览板上按像素锚点定位 8+8 格画面并裁切（Windows：标题栏深色带；Android：每格 appbar 带模板搜索；1:1，无 CSS 缩放）；
- 每格与对应单屏 PNG 做 **16×16 块均值容差比较**（总览板帧位于分数像素 y、文字抗锯齿与单屏略有差异，故用块均值；阈值：Windows mean≤1.00 / max≤70 / 超 8 的块≤110；Android mean≤1.60 / max≤130 / 超 8 的块≤120）；
- Windows：每格侧栏在画面底部（y 820–853）的暗色占比 ≥ 0.80；
- Android：最后深色内容行 y 在 825–840、底栏上边线 y 在 771–778、y 800–839 有导航/按钮文字（≥10 行）、y 843–851（手势/安全区）无文字、底边 (x30,y848) 为米白底（min≥245）、底栏顶线位置；以及板底页脚存在且未被裁切（距底 38/34px）。

### 负向控制实测结果（2026-12-19）

`python verify.py --negative-control` → **exit 0**；输出：

```
NEGATIVE-CHECK win: 16/34 checks FAILED; defect indicators ['cell-vs-single', 'win-sidebar-bottom'] detected=True -> OK
NEGATIVE-CHECK android: 40/66 checks FAILED; defect indicators ['cell-vs-single', 'footer-at-bottom', 'footer-border', 'nav-action-in-footer', 'footer-bg-at-bottom'] detected=True -> OK
NEGATIVE CONTROL: PASS — display:block buggy boards are detected by the same layout checks; normal mode must pass on fixed boards.
```

- Windows（16/34 失败）：8 格全部 `cell-vs-single` 失败（mean 2.94–16.74、max 101–230、超 8 的块 184–1683；阈值 mean≤1.00 / max≤70 / 超 8 块≤110）且 8 格 `win-sidebar-bottom` 全部 0.000（阈值 ≥0.80）。
- Android（40/66 失败）：8 格全部 `cell-vs-single` 失败（mean 2.14–21.50，超 8 的块 176–734；阈值 mean≤1.60）；`footer-at-bottom`（最后深色行 523–717，阈值 825–840）、`footer-border`（未检出 771–778 的底栏顶线）、`nav-action-in-footer`（y 800–839 无文字）、`footer-bg-at-bottom`（底边为纸色 246,242,234，阈值 min≥245）全部 8 格失败。
- 负向控制中仍会 PASS 的项（正常）：`cells-located`（8/8 仍能定位）、`frame-in-bounds`、`grid-order`、`gesture-strip-clear`、`board-footer`——说明失败来自**画面/布局内容**而不是定位失败；这也证明定位逻辑对缺陷板同样有效。
- 正常模式（修复后）：板图 100/100 项 PASS（Windows 34 项、Android 66 项），完整 `verify.py` 结果见 `docs/roadmap/06-ui-prototypes.md` §12.3。

> 说明：缺陷板的板高/帧 y 与修复板不同（Windows 4517 vs 4539；Android 2369 vs 2389），`board_checks()` 每张板独立定位（标题栏/ appbar 锚点 + 网格 pitch），没有复用固定坐标。负向 fixture 仅本 README 与文档引用；`overview.html` 只链接本 README，不把它当交付图展示。
