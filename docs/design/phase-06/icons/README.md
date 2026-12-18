# LanClip · Phase 06 图标候选素材

> **设计评审稿，不是生产资源。** 当前结论是推荐 **A「双屏牵桥 / Linked Screens」** 作为应用主图标；B 的语汇留给文件传输图标，C 的语汇留给「更多工具」入口。
> 完整中文论证、取舍、产品名说明与评审问题见 [`docs/roadmap/06-icon-candidates.md`](../../../roadmap/06-icon-candidates.md)。
> 本次只新增本目录与那份评审文档；**没有**改动生产图标 / 资源、应用名、包名、签名、配对 URI、安装或数据路径、`dist/` 或任何源码；没有 commit / push。

## 先看这两个

- [`icon-candidates-comparison.png`](icon-candidates-comparison.png) — **主评审图，1800×1440**。三行 A / B / C：概念与取舍、浅底 / 深底 224 px 大图、Windows 任务栏 16 / 24 / 32 px 实际尺寸（浅色 + 深色任务栏，1:1）、单色托盘 16 / 24 / 32、Android 圆形与圆角方形预览、推荐徽标与色板。
- [`icon-candidates-comparison.html`](icon-candidates-comparison.html) — 同一张评审图的可查看源，离线双击即可打开（图片均为相对路径）。
- [`icon-pixel-proof.png`](icon-pixel-proof.png) — 附加的像素放大检查图（1540×860）：从主评审图直接裁下任务栏图标带，给出 1:1 切片与 ×3 最近邻放大。**仅作检查，不替代主评审图**；实际尺寸以主评审图为准。

## 文件地图

```
docs/design/phase-06/icons/
├─ README.md                              本文件
├─ icon-candidates-comparison.png         主评审图 1800×1440（RGB；验收见下）
├─ icon-candidates-comparison.html        评审图源（HTML/CSS，离线可开）
├─ icon-pixel-proof.png                   附加像素放大检查图（非实际尺寸；直接裁自评审图）
├─ icon-a-linked.svg                      候选 A 母稿 · 512 viewBox · 墨底纸标（默认）
├─ icon-a-linked-light.svg                候选 A 反白稿 · 纸底墨标
├─ icon-b-flow.svg                        候选 B 母稿
├─ icon-b-flow-light.svg                  候选 B 反白稿
├─ icon-c-modules.svg                     候选 C 母稿
├─ icon-c-modules-light.svg               候选 C 反白稿
├─ small/
│  ├─ a-linked-{16,24,32}.svg             小尺寸光学校正稿（不是母稿缩图）
│  ├─ b-flow-{16,24,32}.svg
│  └─ c-modules-{16,24,32}.svg
├─ tray/
│  ├─ a-linked-{16,24,32}.svg             单色托盘稿（笔画用 currentColor，透明底）
│  ├─ b-flow-{16,24,32}.svg
│  └─ c-modules-{16,24,32}.svg
├─ android/
│  ├─ a-linked-{background,foreground,monochrome,adaptive-72}.svg
│  ├─ b-flow-{background,foreground,monochrome,adaptive-72}.svg
│  └─ c-modules-{background,foreground,monochrome,adaptive-72}.svg
├─ png/                                   45 张导出 PNG（命名见下）
└─ build/
   ├─ render_exports.py                   从 SVG 重出 45 张 PNG（Edge headless，1:1）
   ├─ render_sheet.py                     重出 icon-candidates-comparison.png
   ├─ make_pixel_proof.py                 重出 icon-pixel-proof.png（放大检查图）
   └─ verify.py                           只读自检：SVG / PNG / 评审图 / 1:1 实像素匹配
```

**SVG 共 36 个：** 6 张 512 母稿 + 9 张小尺寸稿 + 9 张托盘稿 + 12 张 Android 层/预览。全部手写 SVG 几何（`rect` / `circle` / `path`），无嵌入位图、无渐变、无滤镜、无文字、无脚本、无外链。

**PNG 共 45 张（`png/`）：**

| 命名 | 数量 | 说明 |
|---|---|---|
| `{a-linked,b-flow,c-modules}-{16,24,32,48,64,256,512}.png` | 21 | 默认墨底纸标。16 / 24 / 32 来自 `small/` 光学校正稿；48 / 64 / 256 / 512 从 512 母稿直接按目标尺寸矢量渲染。RGBA，圆角外透明。 |
| `{a-linked,b-flow,c-modules}-light-{256,512}.png` | 6 | 纸底墨标反白版。用于深色展示 / 浅色主题备选。RGBA。 |
| `tray-{a-linked,b-flow,c-modules}-{ink,paper}-{16,24,32}.png` | 18 | 单色托盘稿，透明底：`ink`（#13282D）给浅色托盘；`paper`（#F7F2E9）给深色托盘。 |

## 调色板与对比度

| 名称 | 色值 | 用在哪里 | 对墨 #13282D | 对纸 #F7F2E9 |
|---|---|---|---|---|
| 墨 Ink（默认底） | `#13282D` | 母稿底、纸底上的标记、Android 背景 | — | 13.76 : 1 |
| 深墨 Deep ink | `#10272C` | 评审页文字、推荐条、UI 深色；反白稿可替代 #13282D | — | 13.96 : 1 |
| 暖纸 Paper | `#F7F2E9` | 墨底标记；反白底（色板注明可用 `#F6F2EA`） | 13.76 : 1 | — |
| 朱砂 Vermilion | `#E4573B` | 主强调：A 桥、B 一流、C（反白）枢纽 | 4.18 : 1 | 3.29 : 1 |
| 青绿 Teal | `#1B7F78` | 纸底上的模块（C 反白） | 3.18 : 1 | 4.33 : 1 |
| 提亮青绿 Teal lift | `#2AA198` | **仅墨底**上的模块（C 默认）；暗底专属 | 4.86 : 1 | 2.83 : 1 |
| 黄油 Butter | `#F0C36A` | **仅墨底**上的模块（C 默认）与评审页小面积提示 | 9.29 : 1 | 1.48 : 1（因此不上纸底） |

对比度为 WCAG 相对亮度比，针对大面积扁平填色计算；图标不是正文。朱砂 / 青绿在两种底上都 ≥ 3:1（图形对象门槛）；黄油在暖纸上只有 1.48:1，所以 C 的反白版把黄油模块换为青绿 / 深墨，并把枢纽改为朱砂。**默认 = 墨底纸标；反白 = 纸底墨标**（用于深色展示、启动页、浅色 Android 主题备选）。

## 母稿几何（512 单位；全部可在 SVG 注释里读到）

- **A · 双屏牵桥 / Linked Screens** — 圆角底 512×512 `rx=116`。竖屏手机剪影 `136×264 rx=48`，左上 `(104,126)`；横屏平板剪影 `136×190 rx=48`，左上 `(276,200)`；两块底边同在 `y=390`。朱砂拱桥 `M 172 158 C 172 56 344 56 344 228`，`stroke-width=54`，圆头，落点分别嵌入两块顶部中心。桥是一个连续的三次贝塞尔拱，没有第二段桥或箭头。
- **B · 对流结 / Counterflow** — 朱砂水流 `M 128 148 Q 242 148 350 256 Q 242 364 128 364`，暖纸水流 `M 384 148 Q 270 148 162 256 Q 270 364 384 364`；均 `stroke-width=56`、圆头、无填充。纸流后画，在中心压过朱砂流，形成「编结」的上下关系。没有箭头、没有圆形刷新箭头、没有文字。
- **C · 三叶集 / Trio Hub** — 暖纸枢纽圆 `(256,276) r=58` + 三根短臂（到 `(256,146)`、`(142,344)`、`(370,344)`，`stroke-width=56`，圆头）；三枚等大模块 `124×124 rx=42`：朱砂 `(194,84)`、黄油 `(78,286)`、提亮青绿 `(310,286)`。反白版：枢纽 / 臂改朱砂，模块改深墨（上）、青绿 `#1B7F78`（左下）、深墨（右下），黄油耗尽。
- **小尺寸光学校正稿**（`small/`，各自在 16 / 24 / 32 网格上重新对齐，不是机械缩放）：
  - A：16 px 两块 `4×9` / `4×7`、间距 2 px、桥 2.2 px；24 / 32 单独重排（桥 2.65 / 3.4 px）。
  - B：**16 px 将交错改为上下对置的两道短流**（避免在 16 px 糊成 X；仍是同一对反向圆头水流），24 / 32 回到交织结（与母稿同构）。
  - C：16 px 模块 4 px、枢纽 1.8 px；24 / 32 加粗到 2.7 / 3.6–3.7 px；模块边落在整数像素上。
  - 48 / 64 / 256 / 512 直接从 512 母稿渲染；已目检 48 / 64 不糊。
- **托盘单色稿**（`tray/`）：同一几何去掉底、统一 `currentColor`，桥 / 双流 / 三叶与各自模块自然并成一个剪影；16 / 24 / 32 各自光学校正，透明底。

## Android 自适应（`android/`）

规范层：**108×108 dp**，背景层纯墨 `#13282D` 全出血；前景层只放标记，按**最小外接圆（MEC）** 居中而不是 bbox 居中，缩放到 MEC 半径 **32 dp**（66 dp 安全区半径 33 dp，留 1 dp 余量；可见窗口 72 dp 半径 36 dp）。预览文件 `*-adaptive-72.svg` 是 108 dp 层的中央 72 dp 可见窗口合成（墨底 + 前景），评审页再套 116 px 的圆形 / 圆角方形（`border-radius:31px`）遮罩。

| 候选 | MEC 圆心（512 坐标） | MEC 半径 | 缩放系数 | 前景 bbox（108 dp 层） |
|---|---|---|---|---|
| A 双屏牵桥 | (258.0, 248.95) | 189.26 | 0.16908 | 52.1 × 55.6 dp，x 28.0–80.0，y 22.2–77.8 |
| B 对流结 | (256.0, 256.0) | 195.73 | 0.16349 | 50.8 × 44.5 dp，x 28.5–79.3，y 31.8–76.2 |
| C 三叶集 | (256.0, 284.23) | 201.76 | 0.15860 | 56.3 × 51.7 dp，x 25.8–82.1，y 22.2–73.9 |

- `*-background.svg`：108 dp 墨底。`*-foreground.svg`：彩色前景（与母稿同坐标，套 `translate(...) scale(...)`）。`*-monochrome.svg`：同样变换的单色白层，给 Android 13+ 主题图标取色，也对应单色托盘的思路。`*-adaptive-72.svg`：72 dp 评审预览（不是投放资源）。
- 三层是**评审用源**，尚未接入 `android/` 工程；正式接入在阶段 11 按选定方案完成（mipmap / adaptive XML / monochrome / legacy 尺寸、真机验证）。

## 重新生成与自检

环境：Windows、Python 3（Pillow + numpy）、Microsoft Edge 默认安装路径 `C:\Program Files (x86)\Microsoft\Edge\Application\msedge.exe`。Edge 用 `%TEMP%` 下的一次性 profile，**不碰用户浏览器配置、不结束任何浏览器进程**；除本目录外不写文件。全部渲染 `--force-device-scale-factor=1`。

```powershell
cd C:\Users\zpw\Desktop\myApps\lanclip
python docs\design\phase-06\icons\build\render_exports.py   # 45 张 PNG
python docs\design\phase-06\icons\build\render_sheet.py     # icon-candidates-comparison.png，1800×1440
python docs\design\phase-06\icons\build\make_pixel_proof.py # 可选：icon-pixel-proof.png（放大检查）
python docs\design\phase-06\icons\build\verify.py           # 只读自检；0 = 全过
```

**最近一次自检（`build/verify.py`，退出码 0）：**

- **SVG**：36 个文件全部通过 XML 解析；131 个矢量形状；0 个 `image` / `text` / `filter` / 渐变 / `script` / 外链；`fill` / `stroke` 只用色板色或 `currentColor`；各目录 viewBox 符合规范（16 / 24 / 32 / 72 / 108 / 512）。
- **PNG 导出**：45 张齐全；尺寸与文件名的数字精确一致；RGBA；alpha 0..255（16 px 的圆角小于 1 px，极角像素最低 1–2/255，属预期）；没有经过 Pillow 缩放或重采样。
- **评审图**：`icon-candidates-comparison.png` 为 1800×1440 RGB；HTML 中 40 个本地资源引用全部存在。
- **实像素 1:1 证明**：在最终评审图里自动定位出 6 条任务栏图标带，再把每张 16 / 24 / 32 PNG 按 alpha 合成到对应任务栏底色后做模板匹配：**18 / 18 命中**（3 候选 × 3 尺寸 × 浅 / 深），最大单通道平均误差 **0.043**（容差 1.0；余量来自 1 LSB 的合成取整）。即评审图里的 16 / 24 / 32 px 就是导出 PNG 的原始像素，不是缩放后的效果图。
- **目检**：主评审图 1800×1440 原尺寸查看；逐行裁切 1:1 检查 16 / 24 / 32、托盘与 Android 预览；另用最近邻放大检查 16 px 边缘。16 px 下：A 读作「两块 + 一桥」；B 读作两笔反向短流；C 读作三色模块 + 中间枢纽。24 / 32 px 三套都清晰。

## 范围、限制与阶段 11 交接

- **本次范围（阶段 06 设计评审）**：只交付候选、评审图、可编辑源与本文档；不改生产资源、不改应用名 / 包名 / 签名 / 配对 URI / 安装与数据路径、不改 `dist/`、不 commit / push（按本次任务要求）。
- **未验证 / 限制**：
  - 任务栏是评审页中的 CSS 情景模拟（含开始按钮、搜索框、占位应用、时钟），**不是**在真实 Explorer 任务栏上替换图标后的截图；真实任务栏高度 / 主题 / 125%–150% DPI 下的重采样未测。
  - Android 圆形 / 圆角方形是 HTML 遮罩下的自适应层合成预览，**未在真机 / 启动器**上验证（阶段 06 不接工程）。单色主题层同理。
  - 未生成 Windows `.ico`、未生成 Android mipmap 资源（阶段 11 在选定方案后产出）。
  - 评审页依赖本机字体 `Noto Serif SC` / `Noto Sans SC` / `Segoe UI`（已写 fallback，但不同机器上字形宽度可能略有差别）；PNG 评审图已固化，不受影响。
  - 三套图形的「读法」是设计判断（A 是否像手柄 / 耳机、B 是否像同步 / 刷新、C 是否像工具集）待用户评审确认；未做色盲模拟。
- **阶段 11 建议工作**（拿到选定方案后）：由 512 母稿生成 Windows 多尺寸 ICO（16 / 20 / 24 / 32 / 40 / 48 / 64 / 128 / 256，按需）+ 单色托盘 ICO；由 `android/*` 生成前景 / 背景 / 单色 / 旧式图标与 adaptive XML；中英文说明与截图同步；在真实安装环境核对任务栏、开始菜单、托盘、Android 圆形 / 圆角方形 / 主题图标后再替换旧资源。切换前保留旧 `docs/lanclip-logo.png` 与现有生产图标；回滚 = 恢复旧资源文件，不改包名、签名、配对 URI、安装 / 数据路径。
